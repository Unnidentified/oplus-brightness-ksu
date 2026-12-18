# <img src="assets/icon.svg" width="85" height="85" align="absmiddle" alt="Oplus Brightness Unlock icon" /> Oplus Brightness Unlock

[![Build](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/build.yml/badge.svg)](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/build.yml)
[![CI](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/ci.yml/badge.svg)](https://github.com/Unnidentified/oplus-brightness-unlock/actions/workflows/ci.yml)

Manual and auto max brightness unlock for OnePlus, Realme and Oppo phones. KernelSU, APatch and Magisk module.

Patches copies of your own device's display config at install time, raises caps to what your panel table already contains, and reshapes the auto curve tail above 20000 lux. Nothing else is touched.

Grab the latest zip from [Releases](https://github.com/Unnidentified/oplus-brightness-unlock/releases/latest), install it from your root app (not recovery), and reboot.

## Docs

| Guide | What it covers |
|---|---|
| [Install](docs/install.md) | Requirements, installing, upgrading, building, uninstalling |
| [Architecture](docs/architecture.md) | Patched files, auto curve math, safety checks, boot mounts |
| [Limitations](docs/limitations.md) | Device support, hardware test status, what is untouched |
| [Troubleshooting](docs/troubleshooting.md) | Action output, logs, common install and mount issues |
| [Releasing](docs/releasing.md) | Versioning, checks, PR style, publishing releases |
| [Handoff](docs/handoff.md) | Maintainer runbook and repo rules |

## Build

```bash
sh build.sh
```

Output lands in `dist/oplus-brightness-unlock-v<version>.zip`. You can also fork the repo and run the `Build` workflow from the Actions tab.

## License

Released under the [MIT License](LICENSE).

## Credits

Derived from the brightness-enhance feature of Hydrostellaire (Sanlu IV) by AB & Ray.
