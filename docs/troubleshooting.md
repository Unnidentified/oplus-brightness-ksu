# Troubleshooting

Start by tapping the module's **Action** button in KernelSU, APatch or Magisk. It is read-only and prints any ROM mismatch warning, `overlay.list`, `brightness.log`, live bind mounts from `mountinfo`, live display state, and `install.log`.

Module files live under `/data/adb/modules/obu/` on the device.

## Installer messages

### `no Oplus display config found, nothing installed`

- You may have flashed from recovery instead of the KernelSU, APatch or Magisk app, where `my_product` or `vendor` may not be mounted. Install from the app and retry.
- Or your ROM does not ship `display_brightness_*.xml` files (non-Oplus ROMs and other brands are unsupported).

### `every cap is already at its maximum, nothing installed`

- Either the stock firmware already has the targeted caps and curve at their table limits, or a previous version's bind mounts were active without matching `overlay/` in `/proc/self/mountinfo`.
- Check `install.log` to see which files were inspected and whether each line says `already unlocked, leaving stock file alone`.

### `Hydrostellaire is still installed, disable it first`

- `/data/adb/modules/ab_optimizer` is active without a `disable` or `remove` marker. Both modules patch the same display config files. Disable or remove Hydrostellaire, reboot, then reinstall `obu`.

### `patched copy of <file> failed validation, skipping it`

- One of the safety checks failed (empty file, changed line count, changed first line, or changed last line). That file was discarded and the stock file stays untouched.
- Please open a bug report with your device model, ROM version, root method, and `install.log` (do not paste proprietary firmware files unless needed, describe the failing tag/line shape).

## Runtime and mount issues

### `Live bind mounts` says `none found`

- You have not rebooted since installing, or a mount failed in `post-fs-data.sh`.
- Check `Last boot mount log` in the Action output (`brightness.log`).

### `skip /... (stock file missing, ROM changed?)`

- After an OTA/ROM update, a file path moved or disappeared. `post-fs-data.sh` skips it safely so boot is not affected. Reinstall the module to scan and patch the new ROM's layout.

### `FAILED to mount /..., stock file stays in place`

- Usually an SELinux context or root manager bind-mount restriction. Verify `brightness.log` and confirm you are running a current version of KernelSU, APatch or Magisk.

### Auto brightness does not reach max outdoors

- Fixed in `v1.9` by patching `dynamic_brightness_range_config.xml` (`OplusFeatureDynamicBrightnessRange`), confirmed working on a base OnePlus 15 (`CPH2747`).
- Verify in `install.log` that `dynamic_brightness_range lux-max: raised...` and either `appLevels auto curve: tail raised...` or `lux_table auto curve: tail raised...` ran.
- Keep in mind that points at or below `20000` lux are intentionally untouched, and thermal throttling still dims the panel under load or heat.

### Old `oplus_max_brightness` folder still shows up

- The installer creates `/data/adb/modules/oplus_max_brightness/remove` and deletes `/data/adb/modules_update/oplus_max_brightness`. Reboot once to let your root manager finalize removal.

## Development issues

### `tests/test_install.py` fails on macOS

- `tests/test_install.py` automatically wraps BSD `sed -i` with a temporary shim inside its scratch directory, so it should pass directly on macOS and Linux. Do not alter `module/customize.sh` with BSD-only flags.
