#!/system/bin/sh
# KernelSU/Magisk action button: show what is patched and whether
# the bind mounts are live. Read-only.

MODDIR=${0%/*}

echo "Patched files (from install):"
if [ -f "$MODDIR/overlay.list" ]; then
    sed 's|^|  /|' "$MODDIR/overlay.list"
else
    echo "  none, reinstall the module"
fi

echo ""
echo "Last boot mount log:"
if [ -f "$MODDIR/brightness.log" ]; then
    sed 's|^|  |' "$MODDIR/brightness.log"
else
    echo "  no log yet, reboot first"
fi

echo ""
echo "Live bind mounts:"
_live=$(mount 2>/dev/null | grep -F "$MODDIR/overlay/")
if [ -n "$_live" ]; then
    echo "$_live" | sed 's|^|  |'
else
    echo "  none found (not rebooted yet, or mounts failed, see log)"
fi

echo ""
echo "Install log:"
if [ -f "$MODDIR/install.log" ]; then
    sed 's|^|  |' "$MODDIR/install.log"
else
    echo "  none"
fi

exit 0
