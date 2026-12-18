# <img src="assets/icon.svg" width="85" height="85" align="absmiddle" alt="Oplus Brightness Unlock icon" /> Oplus Brightness Unlock

[![Build](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/build.yml/badge.svg)](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/build.yml)
[![CI](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/ci.yml/badge.svg)](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/ci.yml)

Manual and auto max brightness unlock for OnePlus, Realme and Oppo phones. KernelSU, APatch and Magisk module. See [requirements](#requirements) first.

Stock firmware caps manual brightness well below what the panel table describes, and the auto brightness curve never asks for the rest. On a OnePlus 15 the table top is about 1800 nits, the global cap is 1200, and auto asks for about 1050 nits at 100000 lux, which is direct sun.

This module patches copies of your own device's display config at install time, raises the caps to what your own panel table contains, and reshapes the auto curve tail so auto reaches the same maximum in bright light. Nothing else is touched. No sound, camera, thermal, performance or refresh rate tweaks, no daemons, and it never deletes or modifies other modules.

You don't need to build it locally, you can just click on actions > [build](#building), or grab a release from [Releases](https://github.com/Unnidentified/oplus-brightness-unlock/releases/latest) for the module zip.

---

### Table of Contents

- [Building](#building)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [How to install](#how-to-install)
- [How to uninstall](#how-to-uninstall)
- [Project layout](#project-layout)
- [License](#license)
- [Credits](#credits)

## Building

1. Fork the repo.
2. In your forked repo, open the Actions tab and run the Build workflow.
3. Tick `release` to publish a GitHub Release.
4. When the run finishes, grab the zip from the run page or from Releases.

On the other hand, to build it locally (faster), run:

```bash
sh build.sh
```

The zip lands in `dist/` as `oplus-brightness-unlock-v<version>.zip`, with the version read from `module/module.prop`.

---

## How it works

Derived from the brightness-enhance feature of Hydrostellaire (Sanlu IV, by AB & Ray), with everything else removed and the mechanism rebuilt. The original ships display config files copied from other phones and firmwares for 20 codenames, which is a bootloop risk when they do not match your panel or ROM. This installer instead patches numeric caps in copies of your own device's files, wherever they live (`my_product`, `odm`, `vendor`, `product`, `system_ext`, `system`), so it also works on devices the original never supported.

What gets patched:

| File | Change |
|---|---|
| `display_brightness_config*.xml` | `brightness_table max` raised to the last level in the table. `manual_brightness_limit` and `window_max_brightness_limit_nit` raised to panel top nit, where present |
| `display_brightness_app_list.xml` | `global_brightness_limit nit` raised above panel top nit, `maxLux` raised to the last value in `luxs`, `window_brightness limitnit` raised to panel top nit, and the `appLevels` auto curve tail raised |
| `multimedia_display_brightness_config.xml` | `lux_table` auto curve tail raised the same way |
| `display_apollo_list*.xml` | `Levels range` and `region_max` raised, clamped to the table itself |
| `system.prop` | `ro.vendor.display.brightness.boost.mode_switch=true` and `ro.oplus.display.sell_mode.max_normal_nit=10000` |

Auto brightness needs the curve change, not just higher caps. The curve tail above 20000 lux is reshaped in log-lux space to reach panel top nit at 120000 lux. Points at or below 20000 lux (indoors, shade, overcast) are unchanged, values are never lowered, and the curve never exceeds panel top nit unless stock already did.

Safety rules:

- Values are only ever raised to, or clamped back to, what the device's own table actually contains. The original shipped at least one config with `max` past the end of its table.
- Minimum brightness, per-app brightness lists, HDR and game sections, and camera and temperature caps are untouched.
- A patched file must keep the same line count and the same first and last lines as the original, or it is discarded. Patched copies keep the stock file's permissions, owner and SELinux context.
- If no supported display config is found, or everything is already unlocked, install aborts cleanly and installs nothing.
- `post-fs-data.sh` only bind-mounts the patched copies, logs to `brightness.log` in the module folder, and always exits 0, so a failed mount can never block boot and leaves the stock file in place.
- The module action button shows the patched files, the boot log, and whether the bind mounts are live.

---

## Requirements

- OnePlus, Realme or Oppo phone whose ROM ships `display_brightness_*.xml`. Other brands cap brightness in framework overlays and HALs with no equivalent config, and this module will refuse to install there rather than pretend.
- KernelSU, APatch or Magisk.
- Hydrostellaire disabled or removed first. Both modules patch the same display files, and the installer warns if it detects it.

This raises the manual slider ceiling and the auto curve tail to what the panel table already describes, roughly the HBM full-screen figure. It does not change peak or HDR brightness, and thermal throttling still applies, so sustained max will dim as the phone heats up. Expect more heat, battery drain and burn-in risk at sustained maximum.

---

## How to install

Grab `oplus-brightness-unlock-v<version>.zip` from [Releases](https://github.com/Unnidentified/oplus-brightness-unlock/releases/latest), install it from the KernelSU, APatch or Magisk app, and reboot. Install from the app, not recovery, so the vendor partitions are mounted and the installer can find your display config. The installer prints a short summary and logs every value it changed to `install.log` in the module folder, which the module action button also shows. Upgrading in place is fine: files already unlocked by the previous version's bind mounts are kept in the new overlay.

After a ROM update, reinstall the module so it re-patches the new stock files. If a stock file disappears, the mount is skipped and logged, nothing breaks.

---

## How to uninstall

Disable or remove the module and reboot. Nothing is written to any partition, no persistent properties are set, and the stock files were never modified, only bind-mounted over.

---

## Project layout

```text
module/                 the module source: module.prop, customize.sh installer,
                        post-fs-data.sh bind mounts, action.sh status, system.prop
assets/                 README icon
docs/                   handoff runbook for maintainers
tests/                  installer simulation tests and synthetic fixtures
scripts/                style check used by CI
build.sh                packages module/ into dist/oplus-brightness-unlock-v<version>.zip
.github/                workflows, issue templates and PR template
```

---

## License

Released under the [MIT License](LICENSE).

---

## Credits

| Project | Author | Link |
|---|---|---|
| Hydrostellaire | AB & Ray | Original brightness-enhance feature this module is derived from |
