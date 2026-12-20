#!/system/bin/sh
# KernelSU/Magisk action button: show what is patched and whether
# the bind mounts are live. Read-only.

MODDIR=${0%/*}
MODNAME=${MODDIR##*/}
MOUNTINFO=${OPLUS_BRIGHTNESS_MOUNTINFO:-}

if [ -f "$MODDIR/build.id" ] && command -v getprop >/dev/null 2>&1; then
    _recorded=$(head -n 1 "$MODDIR/build.id" 2>/dev/null | tr -d '\r')
    _current=$(getprop ro.build.display.id 2>/dev/null | tr -d '\r')
    if [ -n "$_recorded" ] && [ -n "$_current" ] && [ "$_recorded" != "$_current" ]; then
        echo "WARNING: ROM changed ($_recorded -> $_current), reinstall the module"
        echo ""
    fi
fi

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
_live=""
_find_live() {
    [ -r "$1" ] || return 0
    awk -v pat="/${MODNAME}/overlay/" '
        index($4, pat) && !seen[$4, $5]++ { print "  " $4 " -> " $5 }
    ' "$1" 2>/dev/null
}
if [ -n "$MOUNTINFO" ]; then
    _live=$(_find_live "$MOUNTINFO")
else
    _live=$(_find_live /proc/self/mountinfo)
    if [ -z "$_live" ]; then
        _live=$(_find_live /proc/1/mountinfo)
    fi
fi
if [ -n "$_live" ]; then
    echo "$_live"
else
    echo "  none found (not rebooted yet, or mounts failed, see log)"
fi

if command -v settings >/dev/null 2>&1 || command -v dumpsys >/dev/null 2>&1; then
    echo ""
    echo "Live display state:"
    if command -v settings >/dev/null 2>&1; then
        _bar=$(settings get global dynamic_brightness_bar 2>/dev/null)
        _mode=$(settings get system screen_brightness_mode 2>/dev/null)
        [ -n "$_bar" ] && echo "  dynamic_brightness_bar=$_bar"
        [ -n "$_mode" ] && echo "  screen_brightness_mode=$_mode"
    fi
    if command -v dumpsys >/dev/null 2>&1; then
        _dump=$(dumpsys display 2>/dev/null)
        for _key in mNormalMaxNit= mBrightnessCap: isDynamicBrightnessRangeSwitchOn=; do
            _val=$(printf '%s\n' "$_dump" | grep -F "$_key" | head -n 1 | sed 's/^[[:space:]]*//')
            [ -n "$_val" ] && echo "  $_val"
        done
        _mb=$(printf '%s\n' "$_dump" | awk '/BrightnessModel:/{f=1} f && /mMaxBrightness=/{sub(/^[[:space:]]*/, ""); print; exit}')
        [ -z "$_mb" ] && _mb=$(printf '%s\n' "$_dump" | grep -F "mMaxBrightness=" | tail -n 1 | sed 's/^[[:space:]]*//')
        [ -n "$_mb" ] && echo "  $_mb"
    fi
fi

echo ""
echo "Install log:"
if [ -f "$MODDIR/install.log" ]; then
    sed 's|^|  |' "$MODDIR/install.log"
else
    echo "  none"
fi

exit 0
