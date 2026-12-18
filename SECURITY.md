# Security Policy

## Supported Versions

Security fixes are released on the latest `1.x` version on `main`.

| Version | Supported |
|---|---|
| `1.x` | Yes |
| `< 1.0` | No |

## Privilege Model and Trust Boundaries

This is a root module. `customize.sh` runs as root at install time and reads display config files from the vendor partitions, then writes patched copies into the module folder. `post-fs-data.sh` runs as root at boot and bind-mounts those copies over the stock files. `action.sh` is read-only.

Because of this privilege boundary, security-sensitive areas include:

- Path handling in the installer, especially anything derived from file names found on the device
- The bind mount list in `overlay.list` and how `post-fs-data.sh` consumes it
- Anything that could write outside the module folder, delete files, or affect other modules

The module has no network access, no update URL, and no bundled binaries.

## Reporting a Vulnerability

Please do not open a public GitHub issue for security vulnerabilities or unsafe root execution paths.

Instead, report vulnerabilities privately through [GitHub Security Advisories](https://github.com/Unnidentified/oplus-brightness-unlock/security/advisories/new) on this repository. Include:

- A description of the issue and affected component or file
- Steps or a minimal proof of concept to reproduce
- Your device model, ROM version and root method

You should expect an initial response acknowledging receipt, followed by investigation and a coordinated fix in a new release.
