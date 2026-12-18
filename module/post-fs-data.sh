#!/system/bin/sh
# Bind-mount the display config copies patched at install time.
# Deliberately boring: no sleeps, no daemons, no settings changes,
# and it always exits 0 so it can never block or loop boot.

MODDIR=${0%/*}
MANIFEST="$MODDIR/overlay.list"
LOG="$MODDIR/brightness.log"

[ -f "$MANIFEST" ] || exit 0

{
    echo "post-fs-data: $(date 2>/dev/null)"
    while IFS= read -r rel; do
        case "$rel" in
            ''|'#'*) continue ;;
        esac
        src="$MODDIR/overlay/$rel"
        dst="/$rel"
        if [ ! -f "$src" ]; then
            echo "skip $dst (patched copy missing)"
            continue
        fi
        if [ ! -f "$dst" ]; then
            echo "skip $dst (stock file missing, ROM changed?)"
            continue
        fi
        # Keep the SELinux context of the stock file on our copy.
        chcon --reference="$dst" "$src" 2>/dev/null
        if mount --bind "$src" "$dst" 2>/dev/null; then
            echo "mounted $dst"
        else
            echo "FAILED to mount $dst, stock file stays in place"
        fi
    done < "$MANIFEST"
} > "$LOG" 2>&1

exit 0
