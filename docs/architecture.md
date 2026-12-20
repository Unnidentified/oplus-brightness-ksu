# Architecture

This module unlocks max brightness by patching numeric caps in copies of the target device's own XML display configs at install time and bind-mounting those copies over the stock files at boot.

## Why patch instead of shipping configs

The original Hydrostellaire brightness feature ships display config files copied from other phones and firmwares for 20 codenames. When a copied file does not match the device's panel or ROM version, it is a bootloop risk.

Patching the device's own files keeps every panel-specific table, tag and line layout intact, works on devices outside those 20 codenames, and avoids shipping firmware files from other phones.

## Component overview

| File | Runs when | Role |
|---|---|---|
| `module/module.prop` | Metadata | Module id (`obu`), name, version, versionCode, author, description |
| `module/customize.sh` | Install time (root) | Finds configs, patches copies, validates them, writes `overlay.list`, `build.id` and `install.log` |
| `module/post-fs-data.sh` | Boot (root) | Skips mounts if `build.id` differs from current ROM, otherwise bind-mounts `overlay.list`, logs to `brightness.log`, always exits `0` |
| `module/action.sh` | Action button (read-only) | Warns on ROM mismatch, prints patched files, boot mount log, live mounts from `mountinfo`, live display state, and `install.log` |
| `module/system.prop` | Boot | Sets the two display brightness properties kept from Hydrostellaire |

There are no daemons, no bundled binaries, and no runtime network requests. `module.prop` includes `updateJson` pointing at `update.json` on `main` so root managers can check for new releases.

## Install-time flow (`customize.sh`)

### 1. Migration and conflict checks

- Shortened id migration: if `/data/adb/modules/oplus_max_brightness` exists, it touches `remove` inside it so both ids do not bind-mount the same files after reboot. If `/data/adb/modules_update/oplus_max_brightness` exists, it removes the staged directory.
- Conflict warning: if `/data/adb/modules/ab_optimizer` (Hydrostellaire) exists without `disable` or `remove`, the installer warns that both modules patch the same display files. It does not delete or disable the other module.

### 2. Config discovery

Searches these directories in order, skipping symlinked duplicates via `realpath`:

- `my_product/vendor/etc`
- `my_product/etc`
- `odm/etc`
- `vendor/etc`
- `product/etc`
- `system_ext/etc`
- `system/etc`

Matches these filenames:

- `display_brightness_app_list.xml`
- `display_brightness_config*.xml`
- `multimedia_display_brightness_config.xml`
- `dynamic_brightness_range_config.xml`
- `display_apollo_list*.xml`

If no files match, the installer prints a warning, removes its temp overlay, and aborts without installing.

If a device-specific `display_brightness_config*.xml` file is present (anything other than `system_ext/etc/display_brightness_config_default.xml` or `system_ext/etc/display_brightness_config_common.xml`), the generic fallback `system_ext/etc/display_brightness_config_default.xml` is skipped.

### 3. Determining panel top nit

Before patching, the installer scans all `display_brightness_config*.xml` candidates for the last comma-separated field 3 of `<level>` rows and takes the highest value as `top_nit`.

If no panel table file provides a positive `top_nit`, it falls back to the last value in `<appLevels>` (`display_brightness_app_list.xml`) or the last nit value in `<lux>` rows (`multimedia_display_brightness_config.xml`).

### 4. File patches

| File | Field | Change |
|---|---|---|
| `display_brightness_config*.xml` | `<brightness_table max="...">` | Raised to the last `<level>` index, or clamped down to it if stock exceeded the table |
| `display_brightness_config*.xml` | `<manual_brightness_limit>` | Raised to `ceil_to_100(file_top_nit)`, if present |
| `display_brightness_config*.xml` | `<window_max_brightness_limit_nit>` | Raised to `ceil_to_100(file_top_nit)`, if present |
| `display_brightness_app_list.xml` | `<global_brightness_limit nit="...">` | Raised to `ceil_to_100(top_nit * 3 / 2)`, clamped to `[2000, 4000]` (defaults to `2600` if `top_nit` is 0) |
| `display_brightness_app_list.xml` | `<maxLux>` | Raised to the last value in `<luxs>` |
| `display_brightness_app_list.xml` | `<appLevels>` | Auto curve tail raised above 20000 lux |
| `display_brightness_app_list.xml` | `<limitnit>` | Raised to `top_nit`, if present |
| `multimedia_display_brightness_config.xml` | `<lux_table>` (`<lux>lux,nit</lux>`) | Auto curve tail raised above 20000 lux |
| `dynamic_brightness_range_config.xml` | `<lux-max>` | Raised to `top_nit` so `OplusFeatureDynamicBrightnessRange` does not cap auto-mode max brightness below the panel table; `<lux>` and `<lux-min>` are untouched |
| `display_apollo_list*.xml` | `<Levels range="...">` | Raised to the last `<Level>` index, or clamped down to it if stock exceeded the table |
| `display_apollo_list*.xml` | `<Levels region_max="...">` | Raised to the last `<Level>` field 2, or clamped down to it if stock exceeded the table |

`clamp_attr` handles stock values that point past the end of their own table, avoiding out-of-bounds lookups without lowering usable brightness.

### 5. Auto curve tail math

Raising caps alone is not enough because stock auto curves stay well below the panel top nit even in direct sunlight (on a OnePlus 15, roughly 1050 nits at 100000 lux versus an 1800 nit table top).

Both `raise_app_levels` and `raise_lux_table` apply the same rule:

1. Find `knee`, the stock brightness level at the highest lux point less than or equal to `20000`.
2. Leave every point at or below `20000` lux completely unchanged (indoors, shade, overcast).
3. For points above `20000` lux, compute:
   ```text
   t = (log(lux) - log(20000)) / (log(120000) - log(20000))
   t = clamp(t, 0, 1)
   curve = knee + (top_nit - knee) * t
   ```
4. Never lower a point (`new = max(old, curve)`).
5. Never push a point past `top_nit` unless stock already exceeded `top_nit`.
6. Write back rounded integers only where `new > old + 0.5`, preserving CR line endings on `<lux>` rows when present.

### 6. In-place upgrades

When upgrading over an active install, the previous module's patched copies are already bind-mounted over the stock paths. Reading those paths sees values that are already unlocked.

`is_bind_mounted_overlay` checks `/proc/self/mountinfo` for a line matching both ` /<rel> ` and `overlay/<rel>`. If a file changed nothing during patching AND is currently bind-mounted from an overlay, the installer keeps the copy in the new overlay instead of dropping it on the next reboot.

### 7. Validation and metadata

Every kept file must pass four checks before it moves into `$MODPATH/overlay/` and is appended to `overlay.list`:

- Non-empty
- Same line count as source (measured via `awk 'END { print NR }'`, so files without a trailing newline count accurately)
- Same first line as source
- Same last line as source

If validation fails, the temp copy is discarded and a warning is printed. Valid copies inherit the stock file's permissions, owner, group, and SELinux context (`chmod`, `chown`, `chcon`, best effort).

If zero files end up patched or kept, the installer deletes `overlay/` and `overlay.list` and aborts cleanly.

### 8. Install output

The installer prints a short summary with fullwidth `OPLUS` block letters so every cell keeps equal advance width in proportional installer fonts such as KernelSU-Next. Every line is padded with two leading spaces to align with the manager's `- ` lines. Per-file value changes are written to `install.log`.

## System properties (`system.prop`)

Only two properties are kept:

- `ro.vendor.display.brightness.boost.mode_switch=true`
- `ro.oplus.display.sell_mode.max_normal_nit=10000`

The original Hydrostellaire property used `2147483647` (`INT_MAX`); `10000` is above current panels and avoids integer overflow risk.

## Boot flow (`post-fs-data.sh`)

At `post-fs-data`, the script reads `overlay.list` line by line and writes `brightness.log`:

1. If `build.id` exists and `ro.build.display.id` is non-empty and differs, logs the ROM change and exits `0` without mounting stale overlays.
2. Skips empty or `#`-prefixed lines.
3. Skips entries where either the patched copy or the stock target file is missing.
4. Copies the stock file's SELinux context onto the patched copy (`chcon --reference`).
5. Runs `mount --bind "$src" "$dst"`.
6. Logs `mounted` or `FAILED to mount` per file.

It always exits `0`, so a mount failure leaves the stock file in place and cannot block boot.

## Test hooks

The scripts honor three environment variables used only by `tests/test_install.py`:

- `OPLUS_BRIGHTNESS_SYSROOT`
- `OPLUS_BRIGHTNESS_MOUNTINFO`
- `OPLUS_BRIGHTNESS_MODULES_DIR`
