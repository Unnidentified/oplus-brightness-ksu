#!/usr/bin/env python3
"""Simulate the module installer against synthetic display config.

Covers the OnePlus 15 like fixture, idempotence (patched files as
stock must not change again), and the unsupported device abort.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODULE = os.path.join(ROOT, "module")
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "oneplus-15-like")

RUNNER = r"""
ui_print() { echo "$1"; }
abort() { echo "ABORTED"; exit 42; }
getprop() { case "$1" in
  ro.product.vendor.model) echo "TEST110" ;;
  ro.vendor.oplus.market.name) echo "Test Phone" ;;
  *) echo "" ;;
esac; }
set_perm() { chmod "$4" "$1" 2>/dev/null; }
MODPATH="$1"
export MODPATH
. "$2"
"""

failures = []


def expect(cond, label):
    if not cond:
        failures.append(label)
        print("FAIL:", label)


def run_install(sysroot, modpath, mountinfo=None, modules_dir=None):
    shutil.rmtree(modpath, ignore_errors=True)
    os.makedirs(modpath)
    for name in os.listdir(MODULE):
        src = os.path.join(MODULE, name)
        if os.path.isfile(src):
            shutil.copy(src, modpath)
    env = dict(os.environ, OPLUS_BRIGHTNESS_SYSROOT=sysroot)
    if mountinfo:
        env["OPLUS_BRIGHTNESS_MOUNTINFO"] = mountinfo
    if modules_dir:
        env["OPLUS_BRIGHTNESS_MODULES_DIR"] = modules_dir
    shell = shutil.which("dash") or "sh"
    return subprocess.run(
        [shell, "-c", RUNNER, "runner", modpath,
         os.path.join(modpath, "customize.sh")],
        capture_output=True, text=True, env=env)


def curve_points(path):
    r = ET.parse(path).getroot()
    lux_el = r.find("backlightStat/luxs")
    app_el = r.find("backlightStat/appLevels")
    if lux_el is not None and app_el is not None:
        lux = [float(x) for x in lux_el.text.split(",")]
        app = [float(x) for x in app_el.text.split(",")]
        return list(zip(lux, app))
    rows = []
    for e in r.findall("lux_table/lux"):
        a, b = e.text.split(",", 1)
        rows.append((float(a), float(b)))
    return rows


def check_curve(label, orig_path, new_path):
    orig = curve_points(orig_path)
    new = curve_points(new_path)
    expect(len(orig) == len(new), f"{label} curve length")
    for (ol, ov), (nl, nv) in zip(orig, new):
        expect(ol == nl, f"{label} curve lux changed")
        expect(nv >= ov - 0.01, f"{label} curve lowered at {ol}")
        if ol <= 20000:
            expect(abs(nv - ov) < 0.01, f"{label} indoor curve changed at {ol}")
    vals = [v for _, v in new]
    expect(vals == sorted(vals), f"{label} curve not monotonic")
    expect(any(l >= 120000 and v >= 1800 for l, v in new),
           f"{label} does not reach 1800 by 120000 lux")


work = tempfile.mkdtemp(prefix="oplus-brightness-test-")
try:
    etc_rel = "my_product/vendor/etc"
    modpath = os.path.join(work, "modpath")
    p = run_install(FIXTURE, modpath)
    print(p.stdout)
    expect(p.returncode == 0, f"installer exit {p.returncode}: {p.stderr}")

    overlay = os.path.join(modpath, "overlay", etc_rel)
    patched = sorted(os.listdir(overlay)) if os.path.isdir(overlay) else []
    expect(len(patched) == 5, f"expected 5 patched files, got {patched}")

    for name in patched:
        orig_path = os.path.join(FIXTURE, etc_rel, name)
        new_path = os.path.join(overlay, name)
        ET.parse(new_path)
        orig_lines = open(orig_path).read().splitlines()
        new_lines = open(new_path).read().splitlines()
        expect(len(orig_lines) == len(new_lines), f"{name} line count")
        expect(orig_lines[0] == new_lines[0], f"{name} first line")
        expect(orig_lines[-1] == new_lines[-1], f"{name} last line")

    config = open(os.path.join(overlay, "display_brightness_config_P_3.xml")).read()
    expect('max="4674"' in config, "brightness_table max not raised to last level")
    expect("<manual_brightness_limit>1800</manual_brightness_limit>" in config,
           "manual limit not raised")

    app_list_path = os.path.join(overlay, "display_brightness_app_list.xml")
    app_list = open(app_list_path).read()
    expect('nit="2700"' in app_list, "global limit not raised")
    expect("<maxLux>160000</maxLux>" in app_list, "maxLux not raised")
    expect("<limitnit>1800</limitnit>" in app_list, "limitnit not raised")
    check_curve("appLevels", os.path.join(FIXTURE, etc_rel,
                "display_brightness_app_list.xml"), app_list_path)
    check_curve("lux_table", os.path.join(FIXTURE, etc_rel,
                "multimedia_display_brightness_config.xml"),
                os.path.join(overlay, "multimedia_display_brightness_config.xml"))

    dyn_orig = ET.parse(os.path.join(FIXTURE, etc_rel,
                        "dynamic_brightness_range_config.xml")).getroot()
    dyn_new = ET.parse(os.path.join(overlay,
                       "dynamic_brightness_range_config.xml")).getroot()
    expect(dyn_orig.find("lux_config/lux").text == dyn_new.find("lux_config/lux").text,
           "dynamic_brightness_range lux changed")
    expect(dyn_orig.find("lux_config/lux-min").text == dyn_new.find("lux_config/lux-min").text,
           "dynamic_brightness_range lux-min changed")
    dyn_max = [float(x) for x in dyn_new.find("lux_config/lux-max").text.split(",")]
    expect(all(v >= 1800 for v in dyn_max),
           f"dynamic_brightness_range lux-max not raised to 1800: {dyn_max}")

    apollo = open(os.path.join(overlay, "display_apollo_list_P_3.xml")).read()
    expect('range="4674"' in apollo, "apollo range not raised")
    expect('region_max="4094"' in apollo, "apollo region_max not raised")

    # Idempotence: patched files as stock change nothing further.
    sysroot2 = os.path.join(work, "sysroot2")
    etc2 = os.path.join(sysroot2, etc_rel)
    os.makedirs(etc2)
    for name in os.listdir(os.path.join(FIXTURE, etc_rel)):
        src = os.path.join(overlay, name) if name in patched else \
            os.path.join(FIXTURE, etc_rel, name)
        shutil.copy(src, os.path.join(etc2, name))
    p2 = run_install(sysroot2, os.path.join(work, "modpath2"))
    expect(p2.returncode == 42, f"idempotent re-run should abort, got {p2.returncode}")

    # Upgrade in place: previous patched copies are bind-mounted over
    # stock, so the installer reads them instead of stock. Already
    # unlocked files must be kept in the new overlay, or their unlock
    # would be lost on reboot.
    mountinfo = os.path.join(work, "mountinfo")
    with open(mountinfo, "w") as f:
        for i, name in enumerate(patched):
            rel = f"{etc_rel}/{name}"
            f.write(f"{100 + i} 1 0:1 /modules/obu/overlay/{rel} "
                    f"/{rel} rw - tmpfs tmpfs rw\n")
    modpath_up = os.path.join(work, "modpath-upgrade")
    p_up = run_install(sysroot2, modpath_up, mountinfo=mountinfo)
    print(p_up.stdout)
    expect(p_up.returncode == 0, f"upgrade re-run exit {p_up.returncode}")
    overlay_up = os.path.join(modpath_up, "overlay", etc_rel)
    kept = sorted(os.listdir(overlay_up)) if os.path.isdir(overlay_up) else []
    expect(kept == patched, f"upgrade should keep all patched files, got {kept}")
    expect("kept" in p_up.stdout,
           "upgrade summary should mention kept files")
    expect(len(p_up.stdout.splitlines()) <= 13,
           f"install output should stay short, got {len(p_up.stdout.splitlines())} lines")
    expect("\uff03\uff03\uff03" in p_up.stdout, "install output should keep the block letters")

    # Old module id migration: active copy marked for removal,
    # staged copy dropped, so only obu remains after reboot.
    modules_dir = os.path.join(work, "adb")
    os.makedirs(os.path.join(modules_dir, "modules", "oplus_max_brightness"))
    os.makedirs(os.path.join(modules_dir, "modules_update", "oplus_max_brightness"))
    p_mig = run_install(FIXTURE, os.path.join(work, "modpath-migration"),
                        modules_dir=modules_dir)
    expect(p_mig.returncode == 0, f"migration install exit {p_mig.returncode}")
    expect(os.path.exists(os.path.join(
        modules_dir, "modules", "oplus_max_brightness", "remove")),
        "old active module should be marked for removal")
    expect(not os.path.exists(os.path.join(
        modules_dir, "modules_update", "oplus_max_brightness")),
        "old staged module should be dropped")

    # Unsupported device: empty sysroot aborts, installs nothing.
    empty = os.path.join(work, "empty")
    os.makedirs(empty)
    modpath3 = os.path.join(work, "modpath3")
    p3 = run_install(empty, modpath3)
    expect(p3.returncode == 42, f"unsupported should abort, got {p3.returncode}")
    expect(not os.path.exists(os.path.join(modpath3, "overlay")),
           "unsupported leaves an overlay behind")
finally:
    shutil.rmtree(work, ignore_errors=True)

if failures:
    print(f"{len(failures)} FAILURES")
    sys.exit(1)
print("all tests passed")
