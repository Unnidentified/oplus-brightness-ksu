# Install Guide

## Requirements

- OnePlus, Realme or Oppo phone whose ROM ships `display_brightness_*.xml`.
- KernelSU, APatch or Magisk.
- Hydrostellaire (`ab_optimizer`) disabled or removed first, since both modules patch the same display files.

Other Android brands manage brightness caps in framework overlays and HALs without these XML files. On those devices, the installer aborts without installing anything.

## Install

1. Download `oplus-brightness-unlock-v<version>.zip` from [Releases](https://github.com/Unnidentified/oplus-brightness-unlock/releases/latest).
2. Open your KernelSU, APatch or Magisk app and install the zip. Do not flash from recovery, because vendor partitions such as `my_product` may not be mounted there.
3. Check the short summary printed by the installer. It should report how many files were patched (or kept on upgrade) and `>> done, reboot to apply`.
4. Reboot.

## Verify

Open the module's **Action** button in KernelSU, APatch or Magisk. `action.sh` prints:

1. `Patched files (from install)` from `overlay.list`.
2. `Last boot mount log` from `brightness.log`.
3. `Live bind mounts` matching this module's `overlay/` path.
4. `Install log` with every numeric change made at install time.

## Upgrade in place

Install the new zip over the existing module and reboot. The installer detects previously bind-mounted patched files via `/proc/self/mountinfo` and keeps them in the new overlay instead of losing the unlock.

When upgrading from the old `oplus_max_brightness` id to `obu`, the installer marks the old active folder for removal and drops any staged copy in `modules_update/`.

## After a ROM update

Reinstall the module and reboot so it re-patches the new ROM's stock display configs. If a previously patched stock file disappears in a ROM update, `post-fs-data.sh` logs it and skips that mount without breaking boot.

## Build from source

### Using GitHub Actions

1. Fork the repository.
2. Open the **Actions** tab and select **Build**.
3. Run the workflow. Tick `release` if you also want it to create a GitHub Release on your fork.
4. Download the zip from the workflow artifact or Releases page.

### Locally

```bash
sh build.sh
```

The zip is written to `dist/oplus-brightness-unlock-v<version>.zip` using the `version` field in `module/module.prop`. It contains `module.prop`, the module scripts, `system.prop`, `README.md`, `LICENSE`, and `META-INF/` at the zip root.

## Uninstall

Disable or remove the module in your root manager and reboot. Stock files are never modified on disk, only bind-mounted over, and no persistent settings or daemons are left behind.
