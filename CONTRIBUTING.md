# Contributing to Oplus Brightness Unlock

Thank you for helping improve Oplus Brightness Unlock. Please read [docs/handoff.md](docs/handoff.md) before modifying code.

## Requirements

- A POSIX shell and Python 3 for the tests. No Android device is needed to run them.
- A OnePlus, Realme or Oppo phone with KernelSU, APatch or Magisk for hardware testing.

## Building and Checking Locally

```bash
python3 tests/test_install.py
python3 scripts/check-style.py
sh build.sh
unzip -l dist/oplus-brightness-unlock-v*.zip
```

## Pull Requests and Commit Style

- Branch from `main` using `type/short-description` where `type` is one of `feat`, `fix`, `docs`, `chore`, `ci`, `refactor`.
- Keep one concern per branch and PR.
- Format commit messages and PR titles as `type: description` (lowercase, no scope, no trailing period, no `(#123)` suffix). GitHub appends the PR number on squash merge.
- Keep PR titles short, roughly 45 characters or fewer before ` (#N)`, so GitHub does not clip the PR number.
- Keep PR descriptions short and plain, a few lines. No section headers.
- Do not use em dashes, en dashes, or emoji in commit messages, docs, comments, or UI strings (CI rejects them).
- For visual changes, include before and after screenshots in the PR description.
- For changes touching the installer or the bind mounts, state what device, ROM and root method you tested on, or state clearly what was not hardware-tested.

## Hard Constraints

- Never ship display config files copied from another device or firmware. Patch the target device's own files at install time.
- Never raise a value past what the device's own table contains, and never lower a curve point.
- Never delete, disable or modify other modules, and never uninstall apps.
- `post-fs-data.sh` must always exit 0. A failed mount leaves the stock file in place.
- No daemons, no thermal, performance, audio, camera or refresh rate tweaks. This module only unlocks brightness.
- Install must abort cleanly, installing nothing, when no supported display config is found.
