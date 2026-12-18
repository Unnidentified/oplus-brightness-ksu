# Handoff

Current-state maintainer runbook. Read this before working on the repo.

## What this is

KernelSU, APatch and Magisk module that unlocks manual and auto max brightness on OnePlus, Realme and Oppo phones. Derived from the brightness-enhance feature of Hydrostellaire (Sanlu IV, by AB & Ray), stripped of everything else. Authors are Bannatar and AB & Ray only. No agent attribution anywhere in the repo, commits, or PRs.

## Current state

- Version 1.8, versionCode 9, module id `obu`, shortened from `oplus_max_brightness` in v1.8 so the installer's Installing to line is shorter. The installer marks the old id for removal and drops a staged old copy, so only one copy remains after reboot. v1.2 was the rename and repo release. v1.3 shortened the install output to a summary with detail in `install.log`, after the block-letter banner turned out mangled in the proportional installer font, and fixed in-place upgrades losing earlier patches: when the previous version's patched copies are bind-mounted, the installer reads them instead of stock, so already-unlocked files are now kept in the new overlay. v1.4 tried a small ASCII sun, which was not what he wanted. v1.5 brings back the OPLUS block letters, drawn in fullwidth characters so every cell has the same advance width and the letters stay aligned in proportional installer fonts. v1.6 pads every printed line by two spaces so the text column lines up with the installer's own "- " lines. v1.7 cut the printed output to the banner plus two lines, which was reverted in v1.8 back to the v1.6 output.
- Manual unlock confirmed working on a base OnePlus 15. Auto did not reach the extra range in v1.0 because the stock lux-to-nit curve never asks for it, so v1.1 reshapes the curve tail above 20000 lux to reach panel top nit at 120000 lux. Auto behavior still needs hardware confirmation.
- The installer is simulated in tests against synthetic fixtures. Before that, it was also simulated against stock files for all 20 codenames in the original module. Those stock files are not in this repo.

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
