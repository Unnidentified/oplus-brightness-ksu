#!/system/bin/sh
# Oplus Brightness Unlock
#
# Derived from the brightness-enhance feature of Hydrostellaire
# (Sanlu IV, by AB & Ray), stripped of everything else.
#
# How it works: instead of shipping display config files copied from
# other phones/firmwares (the original approach, and a bootloop risk
# when they do not match your panel or ROM), this installer patches
# numeric caps in copies of your own device's files:
#
#   display_brightness_config*.xml
#     <brightness_table max="...">          -> last level in the table
#     <manual_brightness_limit>             -> panel top nit (if present)
#     <window_max_brightness_limit_nit>     -> panel top nit (if present)
#   display_brightness_app_list.xml
#     <global_brightness_limit nit="...">   -> raised above panel top nit
#     <maxLux>                              -> last value in <luxs>
#     <appLevels> auto-brightness curve     -> tail raised so auto
#       reaches panel top nit in bright light (see below)
#     <window_brightness><limitnit>         -> panel top nit
#   multimedia_display_brightness_config.xml
#     <lux_table> auto-brightness curve     -> same tail raise
#   dynamic_brightness_range_config.xml
#     <lux-max> auto-mode slider ceiling    -> raised to panel top nit
#       (<lux> and <lux-min> untouched)
#   display_apollo_list*.xml
#     <Levels range="..." region_max="..."> -> clamped to the table itself
#
# Auto brightness: raising the caps alone is not enough, because the
# stock lux-to-nit curve never asks for the unlocked range. On a
# OnePlus 15 it asks for about 1050 nits at 100000 lux (direct sun)
# and only reaches 1600 at 160000 lux, while the panel table top is
# 1800. So the curve tail above 20000 lux is reshaped, in log-lux
# space, to reach panel top nit at 120000 lux. Points at or below
# 20000 lux (indoors, shade, overcast) are unchanged, values are
# never lowered, and the curve never exceeds panel top nit unless
# stock already did. Thermal throttling still applies on top of this.
#
# Nothing else is touched: no per-app lists, no comfortable-brightness
# or single-pulse sections, no minimum
# brightness changes, no daemons, no thermal/perf/audio/camera tweaks,
# and it never deletes or modifies other modules.
#
# Safety rules:
#   - values are only ever raised to, or clamped back to, what the
#     device's own table actually contains
#   - a patched file must keep the same line count and the same first
#     and last lines as the original, or it is discarded
#   - if no supported file is found, or nothing needs changing, the
#     install aborts cleanly instead of installing a no-op
#   - post-fs-data.sh only bind-mounts the patched copies and always
#     exits 0, so a failed mount can never block boot

# Test hooks only; defaults are the real device values.
SYSROOT=${OPLUS_BRIGHTNESS_SYSROOT:-}
MOUNTINFO=${OPLUS_BRIGHTNESS_MOUNTINFO:-/proc/self/mountinfo}

OVERLAY_DIR="$MODPATH/overlay"
MANIFEST="$MODPATH/overlay.list"
CANDIDATES="$MODPATH/.candidates"
INSTALL_LOG="$MODPATH/install.log"
BUILD_ID_FILE="$MODPATH/build.id"

patched=0
preserved=0
skipped=0
found=0
top_nit=0

# Detail goes to install.log in the module folder. The installer
# screen only gets a short summary, because installer fonts are
# proportional and long paths wrap badly on a phone.
print_msg() {
    [ -n "$MODPATH" ] || return 0
    echo "$1" >> "$INSTALL_LOG" 2>/dev/null
    return 0
}

warn_msg() {
    ui_print "! $1"
    print_msg "WARNING: $1"
}

# is_number <value>
is_number() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

# attr_value <file> <sed-pattern-with-one-capture>
# Uses | as the delimiter because patterns contain </tag> slashes.
attr_value() {
    sed -n "s|$2|\\1|p" "$1" 2>/dev/null | head -n 1
}

# last_row_field <file> <tag> <field-number>
# Prints the given comma-separated field of the last <tag> row,
# as an integer (any fractional part is dropped).
last_row_field() {
    awk -F, -v tag="<$2>" -v field="$3" '
        index($0, tag) { value = $field }
        END {
            gsub(/[^0-9.]/, "", value)
            if (value != "") printf "%d", value
        }' "$1" 2>/dev/null
}

# ceil_to_100 <value>
ceil_to_100() {
    echo $(( ( ($1 + 99) / 100 ) * 100 ))
}

# raise_attr <file> <line-pattern> <attr> <old> <new> <label>
# Replaces attr="old" with attr="new" on lines matching the pattern.
# Only raises; reports what it did. Returns 0 if it changed the file.
raise_attr() {
    _file=$1 _pattern=$2 _attr=$3 _old=$4 _new=$5 _label=$6
    is_number "$_old" || return 1
    is_number "$_new" || return 1
    [ "$_new" -gt "$_old" ] || return 1
    sed -i "/$_pattern/ s/$_attr[[:space:]]*=[[:space:]]*\"$_old\"/$_attr=\"$_new\"/" "$_file" || return 1
    print_msg "    $_label: $_old -> $_new"
    return 0
}

# clamp_attr <file> <line-pattern> <attr> <old> <limit> <label>
# Like raise_attr, but for a stock value that points past the end of
# its own table (the original shipped one such file). Pulling it back
# to the last real level cannot reduce brightness and avoids any
# out-of-bounds lookup in the display stack.
clamp_attr() {
    _file=$1 _pattern=$2 _attr=$3 _old=$4 _limit=$5 _label=$6
    is_number "$_old" || return 1
    is_number "$_limit" || return 1
    [ "$_old" -gt "$_limit" ] || return 1
    sed -i "/$_pattern/ s/$_attr[[:space:]]*=[[:space:]]*\"$_old\"/$_attr=\"$_limit\"/" "$_file" || return 1
    print_msg "    $_label: $_old -> $_limit (clamped to table)"
    return 0
}

# raise_element <file> <tag> <old> <new> <label>
# Same as raise_attr, for <tag>old</tag> text content.
raise_element() {
    _file=$1 _tag=$2 _old=$3 _new=$4 _label=$5
    is_number "$_old" || return 1
    is_number "$_new" || return 1
    [ "$_new" -gt "$_old" ] || return 1
    sed -i "s|<$_tag>$_old</$_tag>|<$_tag>$_new</$_tag>|" "$_file" || return 1
    print_msg "    $_label: $_old -> $_new"
    return 0
}

# Auto-curve tail raise, shared shape for both curve files:
# unchanged at or below 20000 lux, then log-lux interpolation from
# the stock level at 20000 lux up to panel top nit at 120000 lux.
# Never lowers a point, never exceeds top nit unless stock did.

# raise_app_levels <file>
# Rewrites the <appLevels> line using the preceding <luxs> line.
# Returns 0 only if it changed the file.
raise_app_levels() {
    [ "$top_nit" -gt 0 ] || return 1
    awk -v top="$top_nit" '
        function trim(s) { gsub(/[ \t\r]/, "", s); return s }
        /<luxs>/ {
            line = $0
            sub(/.*<luxs>/, "", line)
            sub(/<\/luxs>.*/, "", line)
            n = split(line, lux, ",")
            for (i = 1; i <= n; i++) lux[i] = trim(lux[i])
        }
        /<appLevels>/ {
            line = $0
            prefix = line; sub(/<appLevels>.*/, "<appLevels>", prefix)
            suffix = line; sub(/.*<\/appLevels>/, "</appLevels>", suffix)
            body = line
            sub(/.*<appLevels>/, "", body)
            sub(/<\/appLevels>.*/, "", body)
            m = split(body, level, ",")
            if (n > 0 && m == n) {
                knee = trim(level[1]) + 0
                for (i = 1; i <= n; i++)
                    if (lux[i] + 0 <= 20000) knee = trim(level[i]) + 0
                out = ""
                for (i = 1; i <= n; i++) {
                    old = trim(level[i]) + 0
                    new = old
                    if (lux[i] + 0 > 20000 && top > knee) {
                        t = (log(lux[i] + 0) - log(20000)) / (log(120000) - log(20000))
                        if (t > 1) t = 1
                        if (t < 0) t = 0
                        curve = knee + (top - knee) * t
                        if (curve > new) new = curve
                        if (new > top && old <= top) new = top
                    }
                    if (new > old + 0.5) {
                        token = sprintf("%d", new + 0.5)
                        changed = 1
                    } else {
                        token = trim(level[i])
                    }
                    out = out (i > 1 ? "," : "") token
                }
                print prefix out suffix
                next
            }
        }
        { print }
        END { exit(changed ? 0 : 1) }
    ' "$1" > "$1.curve" || { rm -f "$1.curve"; return 1; }
    mv "$1.curve" "$1" || return 1
    print_msg "    appLevels auto curve: tail raised to $top_nit nits at 120000 lux"
    return 0
}

# raise_lux_table <file>
# Rewrites <lux>lux,nit</lux> rows in multimedia_display_brightness_config.xml.
# Allows optional attributes on <lux> and whitespace around numbers.
# Returns 0 only if it changed the file.
raise_lux_table() {
    [ "$top_nit" -gt 0 ] || return 1
    _knee=$(awk '
        function trim(s) { gsub(/[ \t\r]/, "", s); return s }
        /<lux([[:space:]][^>]*)?>[[:space:]]*[0-9]/ && /<\/lux>/ {
            body = $0
            sub(/.*<lux([[:space:]][^>]*)?>/, "", body)
            sub(/<\/lux>.*/, "", body)
            split(body, a, ",")
            if (trim(a[1]) + 0 <= 20000) knee = trim(a[2]) + 0
        }
        END { if (knee != "") printf "%d", knee }
    ' "$1" 2>/dev/null)
    is_number "$_knee" || return 1
    awk -v top="$top_nit" -v knee="$_knee" '
        function trim(s) { gsub(/[ \t\r]/, "", s); return s }
        /<lux([[:space:]][^>]*)?>[[:space:]]*[0-9]/ && /<\/lux>/ {
            line = $0
            tag_pos = match(line, /<lux([[:space:]][^>]*)?>/)
            open_end = tag_pos + RLENGTH
            prefix = substr(line, 1, open_end - 1)
            rest = substr(line, open_end)
            close_pos = index(rest, "</lux>")
            body = substr(rest, 1, close_pos - 1)
            suffix = substr(rest, close_pos)
            split(body, a, ",")
            lux_tok = trim(a[1])
            nit_tok = trim(a[2])
            if (lux_tok ~ /^[0-9]+(\.[0-9]+)?$/ && nit_tok ~ /^[0-9]+(\.[0-9]+)?$/) {
                lux = lux_tok + 0
                old = nit_tok + 0
                new = old
                if (lux > 20000 && top > knee) {
                    t = (log(lux) - log(20000)) / (log(120000) - log(20000))
                    if (t > 1) t = 1
                    if (t < 0) t = 0
                    curve = knee + (top - knee) * t
                    if (curve > new) new = curve
                    if (new > top && old <= top) new = top
                }
                if (new > old + 0.5) {
                    print prefix a[1] "," sprintf("%d", new + 0.5) suffix
                    changed = 1
                    next
                }
            }
        }
        { print }
        END { exit(changed ? 0 : 1) }
    ' "$1" > "$1.curve" || { rm -f "$1.curve"; return 1; }
    mv "$1.curve" "$1" || return 1
    print_msg "    lux_table auto curve: tail raised to $top_nit nits at 120000 lux"
    return 0
}

# raise_lux_max <file>
# Raises every <lux-max> entry below panel top_nit up to top_nit in
# dynamic_brightness_range_config.xml, leaving <lux> and <lux-min>
# untouched so minimum brightness never changes. Handles single-line
# and multi-line tags while keeping exact whitespace and line layout.
raise_lux_max() {
    [ "$top_nit" -gt 0 ] || return 1
    awk -v top="$top_nit" '
        function raise_nums(seg,    out, pos, len, tok) {
            out = ""
            while (match(seg, /[0-9]+(\.[0-9]+)?/)) {
                pos = RSTART
                len = RLENGTH
                tok = substr(seg, pos, len)
                out = out substr(seg, 1, pos - 1)
                if (tok + 0 < top) {
                    out = out sprintf("%d", top)
                    changed = 1
                } else {
                    out = out tok
                }
                seg = substr(seg, pos + len)
            }
            return out seg
        }
        {
            line = $0
            if (!in_lux_max && index(line, "<lux-max>")) {
                open_pos = index(line, "<lux-max>") + 9
                prefix = substr(line, 1, open_pos - 1)
                rest = substr(line, open_pos)
                close_pos = index(rest, "</lux-max>")
                if (close_pos > 0) {
                    body = substr(rest, 1, close_pos - 1)
                    suffix = substr(rest, close_pos)
                    print prefix raise_nums(body) suffix
                } else {
                    print prefix raise_nums(rest)
                    in_lux_max = 1
                }
                next
            }
            if (in_lux_max) {
                close_pos = index(line, "</lux-max>")
                if (close_pos > 0) {
                    body = substr(line, 1, close_pos - 1)
                    suffix = substr(line, close_pos)
                    print raise_nums(body) suffix
                    in_lux_max = 0
                } else {
                    print raise_nums(line)
                }
                next
            }
            print line
        }
        END { exit(changed ? 0 : 1) }
    ' "$1" > "$1.range" || { rm -f "$1.range"; return 1; }
    mv "$1.range" "$1" || return 1
    print_msg "    dynamic_brightness_range lux-max: raised to $top_nit nits"
    return 0
}

# copy_metadata <original> <copy>
# Match permissions, owner and SELinux context of the original file,
# so the display service can read the bind-mounted copy exactly like
# it reads the stock one. Best effort: failures here are not fatal.
copy_metadata() {
    _perm=$(stat -c %a "$1" 2>/dev/null)
    _uid=$(stat -c %u "$1" 2>/dev/null)
    _gid=$(stat -c %g "$1" 2>/dev/null)
    _ctx=$(ls -Zd "$1" 2>/dev/null | awk '{print $1}')
    [ -n "$_perm" ] && chmod "$_perm" "$2" 2>/dev/null
    if [ -n "$_uid" ] && [ -n "$_gid" ]; then
        chown "$_uid:$_gid" "$2" 2>/dev/null
    fi
    if [ -n "$_ctx" ] && [ "$_ctx" != "?" ]; then
        chcon "$_ctx" "$2" 2>/dev/null
    fi
    return 0
}

# is_bind_mounted_overlay <relative-path>
# True when the file at /<relative-path> is currently a bind mount
# of a previous version's patched copy. That happens when upgrading
# in place: the installer reads the patched copy, not stock, so an
# already-unlocked file must be kept in the new overlay or its
# unlock would be lost on the next reboot.
is_bind_mounted_overlay() {
    [ -f "$MOUNTINFO" ] || return 1
    grep -F " /$1 " "$MOUNTINFO" 2>/dev/null | grep -qF "overlay/$1"
}

# patch_file <absolute-path> <relative-path>
patch_file() {
    _src=$1
    _rel=$2
    _name=${_rel##*/}
    _dst="$OVERLAY_DIR/$_rel"
    _tmp="$_dst.tmp"

    mkdir -p "${_dst%/*}" || return 1
    cp "$_src" "$_tmp" || return 1

    print_msg "  $_rel"
    _changed=0

    case "$_name" in
        display_brightness_config*.xml)
            _last_index=$(last_row_field "$_tmp" level 1)
            _file_top_nit=$(last_row_field "$_tmp" level 3)
            _old_max=$(attr_value "$_tmp" '.*<brightness_table[^>]*max[[:space:]]*=[[:space:]]*"\([0-9]*\)".*')
            if raise_attr "$_tmp" '<brightness_table' max "$_old_max" "$_last_index" 'brightness_table max'; then
                _changed=1
            elif clamp_attr "$_tmp" '<brightness_table' max "$_old_max" "$_last_index" 'brightness_table max'; then
                _changed=1
            fi
            if is_number "$_file_top_nit" && [ "$_file_top_nit" -gt 0 ]; then
                _nit_target=$(ceil_to_100 "$_file_top_nit")
                _old_manual=$(attr_value "$_tmp" '.*<manual_brightness_limit>\([0-9]*\)</manual_brightness_limit>.*')
                if raise_element "$_tmp" manual_brightness_limit "$_old_manual" "$_nit_target" 'manual_brightness_limit'; then
                    _changed=1
                fi
                _old_window=$(attr_value "$_tmp" '.*<window_max_brightness_limit_nit>\([0-9]*\)</window_max_brightness_limit_nit>.*')
                if raise_element "$_tmp" window_max_brightness_limit_nit "$_old_window" "$_nit_target" 'window_max_brightness_limit_nit'; then
                    _changed=1
                fi
            fi
            ;;
        display_brightness_app_list.xml)
            # The global cap just has to sit comfortably above what the
            # panel can actually do; the table still limits real output.
            # The original used 2000-2800 depending on device.
            if [ "$top_nit" -gt 0 ]; then
                _global_target=$(ceil_to_100 $(( top_nit * 3 / 2 )))
                [ "$_global_target" -lt 2000 ] && _global_target=2000
                [ "$_global_target" -gt 4000 ] && _global_target=4000
            else
                _global_target=2600
            fi
            _old_global=$(attr_value "$_tmp" '.*<global_brightness_limit[^>]*nit[[:space:]]*=[[:space:]]*"\([0-9]*\)".*')
            if raise_attr "$_tmp" '<global_brightness_limit' nit "$_old_global" "$_global_target" 'global_brightness_limit nit'; then
                _changed=1
            fi
            _luxs=$(attr_value "$_tmp" '.*<luxs>\([0-9.,[:space:]]*\)</luxs>.*' | tr -d ' \t\r\n')
            _last_lux=${_luxs##*,}
            _last_lux=${_last_lux%%.*}
            _old_maxlux=$(attr_value "$_tmp" '.*<maxLux>\([0-9]*\)</maxLux>.*')
            if raise_element "$_tmp" maxLux "$_old_maxlux" "$_last_lux" 'maxLux'; then
                _changed=1
            fi
            if raise_app_levels "$_tmp"; then
                _changed=1
            fi
            if [ "$top_nit" -gt 0 ]; then
                _old_limitnit=$(attr_value "$_tmp" '.*<limitnit>\([0-9]*\)</limitnit>.*')
                if raise_element "$_tmp" limitnit "$_old_limitnit" "$top_nit" 'window_brightness limitnit'; then
                    _changed=1
                fi
            fi
            ;;
        multimedia_display_brightness_config.xml)
            if raise_lux_table "$_tmp"; then
                _changed=1
            fi
            ;;
        dynamic_brightness_range_config.xml)
            if raise_lux_max "$_tmp"; then
                _changed=1
            fi
            ;;
        display_apollo_list*.xml)
            _last_index=$(last_row_field "$_tmp" Level 1)
            _region_top=$(last_row_field "$_tmp" Level 2)
            _old_range=$(attr_value "$_tmp" '.*<Levels[^>]*[[:space:]]range[[:space:]]*=[[:space:]]*"\([0-9]*\)".*')
            if raise_attr "$_tmp" '<Levels' range "$_old_range" "$_last_index" 'apollo Levels range'; then
                _changed=1
            elif clamp_attr "$_tmp" '<Levels' range "$_old_range" "$_last_index" 'apollo Levels range'; then
                _changed=1
            fi
            _old_region=$(attr_value "$_tmp" '.*<Levels[^>]*region_max[[:space:]]*=[[:space:]]*"\([0-9]*\)".*')
            if raise_attr "$_tmp" '<Levels' region_max "$_old_region" "$_region_top" 'apollo Levels region_max'; then
                _changed=1
            elif clamp_attr "$_tmp" '<Levels' region_max "$_old_region" "$_region_top" 'apollo Levels region_max'; then
                _changed=1
            fi
            ;;
    esac

    if [ "$_changed" -eq 0 ]; then
        if is_bind_mounted_overlay "$_rel"; then
            print_msg "    already unlocked, keeping previous patched copy"
            preserved=$((preserved + 1))
        else
            print_msg "    already unlocked, leaving stock file alone"
            skipped=$((skipped + 1))
            rm -f "$_tmp"
            return 0
        fi
    fi

    # Validate before keeping anything: same line count, same first and
    # last lines, non-empty. Our edits only swap digits, so anything
    # else means something went wrong and the file is discarded.
    # NR counts a final line without a trailing newline too, unlike wc -l.
    _lines_src=$(awk 'END { print NR }' "$_src")
    _lines_tmp=$(awk 'END { print NR }' "$_tmp")
    if [ ! -s "$_tmp" ] || [ "$_lines_src" != "$_lines_tmp" ] \
        || [ "$(head -n 1 "$_src")" != "$(head -n 1 "$_tmp")" ] \
        || [ "$(tail -n 1 "$_src")" != "$(tail -n 1 "$_tmp")" ]; then
        warn_msg "patched copy of $_name failed validation, skipping it"
        rm -f "$_tmp"
        return 0
    fi

    mv "$_tmp" "$_dst" || return 1
    copy_metadata "$_src" "$_dst"
    echo "$_rel" >> "$MANIFEST"
    patched=$((patched + 1))
    return 0
}

_version=$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null)
[ -z "$_version" ] && _version='?'

# Block letters in fullwidth characters: every cell, filled or
# blank, has the same advance width in any font, so the letters
# stay aligned even in proportional installer fonts like
# KernelSU-Next, where plain ASCII banners collapse into mush.
ui_print ''
ui_print '  ＃＃＃　＃＃＃　＃　　　＃　＃　＃＃＃'
ui_print '  ＃　＃　＃　＃　＃　　　＃　＃　＃'
ui_print '  ＃　＃　＃＃＃　＃　　　＃　＃　　　＃'
ui_print '  ＃＃＃　＃　　　＃＃＃　＃＃＃　＃＃＃'
ui_print ''
ui_print "  Brightness Unlock v$_version"
ui_print '  manual + auto max brightness'
ui_print ''

if [ -z "$MODPATH" ]; then
    ui_print "! MODPATH is not set, cannot install"
    abort
fi

_model=$(getprop ro.product.vendor.model 2>/dev/null)
[ -z "$_model" ] && _model=$(getprop ro.product.model 2>/dev/null)
_market=$(getprop ro.vendor.oplus.market.name 2>/dev/null)
_build_id=$(getprop ro.build.display.id 2>/dev/null)

: > "$INSTALL_LOG" 2>/dev/null
print_msg "Oplus Brightness Unlock v$_version"
print_msg "Device: ${_market:-unknown} (${_model:-unknown})"
[ -n "$_build_id" ] && print_msg "Build: $_build_id"

# The module id was shortened from oplus_max_brightness to obu.
# Mark the old id for removal so both do not end up bind-mounting
# the same files after reboot. A staged copy is dropped outright.
MODULES_DIR=${OPLUS_BRIGHTNESS_MODULES_DIR:-/data/adb}
if [ -d "$MODULES_DIR/modules/oplus_max_brightness" ]; then
    touch "$MODULES_DIR/modules/oplus_max_brightness/remove" 2>/dev/null
    print_msg "Old module id oplus_max_brightness marked for removal."
fi
if [ -d "$MODULES_DIR/modules_update/oplus_max_brightness" ]; then
    rm -rf "$MODULES_DIR/modules_update/oplus_max_brightness"
    print_msg "Staged old module id oplus_max_brightness dropped."
fi

if [ -d /data/adb/modules/ab_optimizer ] \
    && [ ! -f /data/adb/modules/ab_optimizer/disable ] \
    && [ ! -f /data/adb/modules/ab_optimizer/remove ]; then
    warn_msg "Hydrostellaire is still installed, disable it first"
    print_msg "Both modules patch the same display files."
fi

rm -rf "$OVERLAY_DIR"
rm -f "$MANIFEST" "$CANDIDATES"
mkdir -p "$OVERLAY_DIR" || abort
: > "$CANDIDATES"

# Collect candidate files. These live in my_product on current
# OnePlus/Realme/Oppo ROMs; the other partitions are checked so older
# or regional layouts still work. Symlinked duplicates are skipped.
_seen=""
for _dir in my_product/vendor/etc my_product/etc odm/etc vendor/etc \
            product/etc system_ext/etc system/etc; do
    [ -d "$SYSROOT/$_dir" ] || continue
    for _file in "$SYSROOT/$_dir"/display_brightness_app_list.xml \
                 "$SYSROOT/$_dir"/display_brightness_config*.xml \
                 "$SYSROOT/$_dir"/multimedia_display_brightness_config.xml \
                 "$SYSROOT/$_dir"/dynamic_brightness_range_config.xml \
                 "$SYSROOT/$_dir"/display_apollo_list*.xml; do
        [ -f "$_file" ] || continue
        _real=$(realpath "$_file" 2>/dev/null)
        [ -z "$_real" ] && _real=$_file
        case " $_seen " in
            *" $_real "*) continue ;;
        esac
        _seen="$_seen $_real"
        echo "${_file#$SYSROOT/}" >> "$CANDIDATES"
        found=$((found + 1))
    done
done

if [ "$found" -eq 0 ]; then
    warn_msg "no Oplus display config found, nothing installed"
    ui_print "  Install from the KernelSU/Magisk app, not recovery."
    print_msg "Only OnePlus / Realme / Oppo ROMs shipping display_brightness_*.xml are supported."
    rm -rf "$OVERLAY_DIR" "$CANDIDATES"
    abort
fi

# Skip generic fallback display_brightness_config_default.xml when the
# device already ships its own panel config file(s).
_has_panel_config=0
while IFS= read -r _rel; do
    case "$_rel" in
        system_ext/etc/display_brightness_config_default.xml|\
        system_ext/etc/display_brightness_config_common.xml) ;;
        */display_brightness_config*.xml) _has_panel_config=1 ;;
    esac
done < "$CANDIDATES"
if [ "$_has_panel_config" -eq 1 ] && grep -qxF "system_ext/etc/display_brightness_config_default.xml" "$CANDIDATES"; then
    grep -vxF "system_ext/etc/display_brightness_config_default.xml" "$CANDIDATES" > "$CANDIDATES.new"
    mv "$CANDIDATES.new" "$CANDIDATES"
    found=$((found - 1))
    print_msg "Skipping fallback system_ext/etc/display_brightness_config_default.xml"
fi

# Panel top nit first, so the app-list global cap can be sized from it.
while IFS= read -r _rel; do
    case "${_rel##*/}" in
        display_brightness_config*.xml)
            _nit=$(last_row_field "$SYSROOT/$_rel" level 3)
            if is_number "$_nit" && [ "$_nit" -gt "$top_nit" ]; then
                top_nit=$_nit
            fi
            ;;
    esac
done < "$CANDIDATES"

# Fallback for ROMs where the panel table file has another name or
# location: estimate top nit from the auto curves themselves, so the
# curve tail can still be reshaped to reach their own maximum earlier.
if [ "$top_nit" -eq 0 ]; then
    while IFS= read -r _rel; do
        case "${_rel##*/}" in
            display_brightness_app_list.xml)
                _levels=$(attr_value "$SYSROOT/$_rel" '.*<appLevels>\([0-9.,[:space:]]*\)</appLevels>.*' | tr -d ' \t\r\n')
                _last_level=${_levels##*,}
                _last_level=${_last_level%%.*}
                if is_number "$_last_level" && [ "$_last_level" -gt "$top_nit" ]; then
                    top_nit=$_last_level
                fi
                ;;
            multimedia_display_brightness_config.xml)
                _last_nit=$(awk '
                    function trim(s) { gsub(/[ \t\r]/, "", s); return s }
                    /<lux([[:space:]][^>]*)?>[[:space:]]*[0-9]/ && /<\/lux>/ {
                        body = $0
                        sub(/.*<lux([[:space:]][^>]*)?>/, "", body)
                        sub(/<\/lux>.*/, "", body)
                        split(body, a, ",")
                        nit = trim(a[2]) + 0
                    }
                    END { if (nit != "") printf "%d", nit }
                ' "$SYSROOT/$_rel" 2>/dev/null)
                if is_number "$_last_nit" && [ "$_last_nit" -gt "$top_nit" ]; then
                    top_nit=$_last_nit
                fi
                ;;
        esac
    done < "$CANDIDATES"
    [ "$top_nit" -gt 0 ] && print_msg "Panel table not found, estimating top at about $top_nit nits from the auto curve"
else
    print_msg "Panel table top: about $top_nit nits"
fi

while IFS= read -r _rel; do
    patch_file "$SYSROOT/$_rel" "$_rel"
done < "$CANDIDATES"
rm -f "$CANDIDATES"

if [ "$patched" -eq 0 ]; then
    warn_msg "every cap is already at its maximum, nothing installed"
    rm -rf "$OVERLAY_DIR" "$MANIFEST"
    abort
fi

if [ -n "$_build_id" ]; then
    printf '%s\n' "$_build_id" > "$BUILD_ID_FILE"
    set_perm "$BUILD_ID_FILE" 0 0 0644
fi

set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MANIFEST" 0 0 0644
set_perm "$INSTALL_LOG" 0 0 0644

print_msg "Done: $patched file(s) will be bind-mounted at boot, $preserved kept from the previous version, $skipped already unlocked."
print_msg "Sustained max brightness means more heat, battery drain and burn-in risk; thermal limits still apply."
print_msg "Remove or disable this module and reboot to undo everything."

if [ "$top_nit" -gt 0 ]; then
    ui_print "  ${_market:-Device} (${_model:-unknown}), panel top $top_nit nits"
else
    ui_print "  ${_market:-Device} (${_model:-unknown})"
fi
if [ "$preserved" -gt 0 ]; then
    _summary="$patched files ready, $preserved kept"
else
    _summary="$patched files patched"
fi
[ "$skipped" -gt 0 ] && _summary="$_summary, $skipped already unlocked"
ui_print "  $_summary"
ui_print '  >> done, reboot to apply'
ui_print '  sustained max means heat and battery drain'
