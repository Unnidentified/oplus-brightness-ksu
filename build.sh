#!/bin/sh
# Package module/ into dist/oplus-brightness-unlock-v<version>.zip
# with the module files at the zip root, as KernelSU, APatch and
# Magisk expect. The repo README ships inside the zip.
set -eu

cd "$(dirname "$0")"

version=$(sed -n 's/^version=//p' module/module.prop)
if [ -z "$version" ]; then
    echo "error: no version in module/module.prop" >&2
    exit 1
fi

zip_name="oplus-brightness-unlock-v$version.zip"
mkdir -p dist
rm -f "dist/$zip_name"

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT INT TERM

cp -r module/. "$staging/"
cp README.md LICENSE "$staging/"
chmod 755 "$staging/customize.sh" "$staging/post-fs-data.sh" \
    "$staging/action.sh" "$staging/META-INF/com/google/android/update-binary"
chmod 644 "$staging/module.prop" "$staging/system.prop" \
    "$staging/README.md" "$staging/LICENSE" \
    "$staging/META-INF/com/google/android/updater-script"

(cd "$staging" && zip -r -X "$OLDPWD/dist/$zip_name" \
    module.prop customize.sh post-fs-data.sh action.sh system.prop \
    README.md LICENSE META-INF >/dev/null)

echo "dist/$zip_name"
