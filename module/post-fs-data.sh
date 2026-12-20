#!/system/bin/sh
# Bind-mount the display config copies patched at install time.
# Deliberately boring: no sleeps, no daemons, no settings changes,
# and it always exits 0 so it can never block or loop boot.

MODDIR=${0%/*}
SYSROOT=${OPLUS_BRIGHTNESS_SYSROOT:-}
MANIFEST="$MODDIR/overlay.list"
LOG="$MODDIR/brightness.log"
BUILD_ID_FILE="$MODDIR/build.id"

[ -f "$MANIFEST" ] || exit 0

{
    echo "post-fs-data: $(date 2>/dev/null)"
    if [ -f "$BUILD_ID_FILE" ]; then
        _recorded=$(head -n 1 "$BUILD_ID_FILE" 2>/dev/null | tr -d '\r')
        _current=$(getprop ro.build.display.id 2>/dev/null | tr -d '\r')
        if [ -n "$_recorded" ] && [ -n "$_current" ] && [ "$_recorded" != "$_current" ]; then
            echo "ROM build changed ($_recorded -> $_current), skipping mounts; reinstall the module"
            exit 0
        fi
    fi
    while IFS= read -r rel; do
        case "$rel" in
            ''|'#'*) continue ;;
        esac
        src="$MODDIR/overlay/$rel"
        dst="$SYSROOT/$rel"
        if [ ! -f "$src" ]; then
            echo "skip /$rel (patched copy missing)"
            continue
        fi
        if [ ! -f "$dst" ]; then
            echo "skip /$rel (stock file missing, ROM changed?)"
            continue
        fi
        # Keep the SELinux context of the stock file on our copy.
        chcon --reference="$dst" "$src" 2>/dev/null
        if mount --bind "$src" "$dst" 2>/dev/null; then
            echo "mounted /$rel"
        else
            echo "FAILED to mount /$rel, stock file stays in place"
        fi
    done < "$MANIFEST"
} > "$LOG" 2>&1

exit 0
