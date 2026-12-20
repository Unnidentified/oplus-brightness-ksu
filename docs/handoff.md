# Handoff

Current-state maintainer runbook. Read this before working on the repo.

## What this is

KernelSU, APatch and Magisk module that unlocks manual and auto max brightness on OnePlus, Realme and Oppo phones. Derived from the brightness-enhance feature of Hydrostellaire (Sanlu IV, by AB & Ray), stripped of everything else. Authors are Bannatar and AB & Ray only. No agent attribution anywhere in the repo, commits, or PRs.

## Current state

- Version 1.9, versionCode 10, module id `obu`, shortened from `oplus_max_brightness` in v1.8 so the installer's Installing to line is shorter. The installer marks the old id for removal and drops a staged old copy, so only one copy remains after reboot. v1.9 added `dynamic_brightness_range_config.xml` patching (`<lux-max>` raised to panel top nit, `<lux>` and `<lux-min>` untouched), fixing auto-mode max brightness on OnePlus 15. `main` also includes `action.sh` `/proc/self/mountinfo` live mount detection + display diagnostics, `build.id` OTA drift protection across `customize.sh`/`post-fs-data.sh`/`action.sh`, skipping fallback `system_ext/etc/display_brightness_config_default.xml` when a device panel config exists, hardened XML parsing, and `update.json`/`updateJson` metadata for root managers.
- Manual and auto unlock are both confirmed working on a base OnePlus 15 (`CPH2747`, Android 17).
- `tests/test_install.py` covers `customize.sh`, `post-fs-data.sh`, and `action.sh` against synthetic fixtures (with a built-in BSD `sed` shim for running locally on macOS). Before earlier cleanup, the installer was also simulated against stock files for all 20 codenames in the original module. Those stock files are not in this repo.

## How it works

`module/customize.sh` finds the device's own display config, patches numeric caps in copies, validates them, and writes an `overlay.list` manifest. `module/post-fs-data.sh` bind-mounts the copies at boot, logs to `brightness.log`, and always exits 0. `module/action.sh` prints patched files, the boot log, and live mounts. Full detail is in [architecture.md](architecture.md) and in the header comment of `customize.sh`.

Other docs: [install.md](install.md), [limitations.md](limitations.md), [troubleshooting.md](troubleshooting.md), [releasing.md](releasing.md).

## Rules

- Follow [CONTRIBUTING.md](../CONTRIBUTING.md). Short conventional commits, squash merge, no em dashes, en dashes or emoji anywhere.
- Never ship display config copied from another device. Patch the target device's own files.
- Never raise a value past the device's own table, never lower a curve point, never touch minimum brightness.
- No other tweaks. Brightness only.
- Bump `version` and `versionCode` in `module/module.prop` together for every release. The zip name is derived from the version by `build.sh`.

## Releasing

Run the Build workflow with `release` ticked, or run `sh build.sh` locally and upload `dist/oplus-brightness-unlock-v<version>.zip` to a GitHub Release tagged `v<version>`.
