# Releasing

## Versioning

Update `version` and `versionCode` together in `module/module.prop` and `update.json` for every release:

```text
version=1.9
versionCode=10
```

Commit the bump as:

```text
chore: bump version to 1.9
```

`build.sh` reads `version` from `module/module.prop` and writes `dist/oplus-brightness-unlock-v<version>.zip`.

## Branch and PR conventions

- Branch from `main` using `type/short-description` (for example `fix/auto-curve-tail`).
- Use short conventional titles: `type: description`, lowercase, no scope, no trailing period, no `(#N)` suffix.
- Keep titles roughly 45 characters or fewer so GitHub does not clip the PR number when squash merged (`subject (#N)`).
- Keep PR descriptions short and plain with no section headers. Note what changed, how it was tested, and whether it was hardware-tested.
- Squash merge only, with head branches auto-deleted.
- No em dashes, en dashes, or emoji anywhere in commits, docs, comments, or UI strings (`scripts/check-style.py` enforces this in CI).

## Checks before tagging

Run on Linux (or verify the `CI` workflow is green on `main`):

```bash
sh -n module/customize.sh module/post-fs-data.sh module/action.sh build.sh
python3 scripts/check-style.py
python3 tests/test_install.py
sh build.sh
unzip -l dist/oplus-brightness-unlock-v*.zip
```

Confirm `module.prop` sits at the root of the zip with the expected `id`, `version` and `versionCode`.

## Publishing a release

### Option 1: Build workflow

1. Open **Actions > Build** on GitHub.
2. Click **Run workflow**, tick `release`, and run it on `main`.
3. It runs tests, builds the zip, uploads the workflow artifact, and publishes the GitHub Release tagged `v<version>`.

### Option 2: Tag and upload locally

```bash
git tag -a v1.9 -m "v1.9"
git push origin v1.9
sh build.sh
gh release create v1.9 dist/oplus-brightness-unlock-v1.9.zip \
  --title "v1.9" \
  --notes "Short summary of what changed and hardware test status."
```

## Post-release verification

Download the published asset back and inspect it:

```bash
tmp=$(mktemp -d)
gh release download v1.9 -D "$tmp" --pattern '*.zip'
unzip -l "$tmp/oplus-brightness-unlock-v1.9.zip"
unzip -p "$tmp/oplus-brightness-unlock-v1.9.zip" module.prop
rm -rf "$tmp"
```
