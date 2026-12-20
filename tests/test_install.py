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
  ro.build.display.id) echo "${TEST_BUILD_ID:-TEST_BUILD_1}" ;;
  *) echo "" ;;
esac; }
set_perm() { chmod "$4" "$1" 2>/dev/null; }
MODPATH="$1"
export MODPATH
. "$2"
"""

failures = []
extra_bin = None


def expect(cond, label):
    if not cond:
        failures.append(label)
        print("FAIL:", label)


def setup_sed_shim(work_dir):
    probe = subprocess.run(["sed", "--version"], capture_output=True, text=True)
    if probe.returncode == 0:
        return None
    bin_dir = os.path.join(work_dir, "bin")
    os.makedirs(bin_dir, exist_ok=True)
    shim = os.path.join(bin_dir, "sed")
    with open(shim, "w") as f:
        f.write(
            "#!/bin/sh\n"
            "real=/usr/bin/sed\n"
            "if [ \"$1\" = \"-i\" ]; then\n"
            "  shift\n"
            "  exec \"$real\" -i '' \"$@\"\n"
            "fi\n"
            "exec \"$real\" \"$@\"\n"
        )
    os.chmod(shim, 0o755)
    return bin_dir


def base_env(extra=None):
    env = dict(os.environ)
    if extra_bin:
        env["PATH"] = extra_bin + os.pathsep + env.get("PATH", "")
    if extra:
        env.update(extra)
    return env


def run_install(sysroot, modpath, mountinfo=None, modules_dir=None, build_id=None):
    shutil.rmtree(modpath, ignore_errors=True)
    os.makedirs(modpath)
    for name in os.listdir(MODULE):
        src = os.path.join(MODULE, name)
        if os.path.isfile(src):
            shutil.copy(src, modpath)
    extra = {"OPLUS_BRIGHTNESS_SYSROOT": sysroot}
    if mountinfo:
        extra["OPLUS_BRIGHTNESS_MOUNTINFO"] = mountinfo
    if modules_dir:
        extra["OPLUS_BRIGHTNESS_MODULES_DIR"] = modules_dir
    if build_id is not None:
        extra["TEST_BUILD_ID"] = build_id
    shell = shutil.which("dash") or "sh"
    return subprocess.run(
        [shell, "-c", RUNNER, "runner", modpath,
         os.path.join(modpath, "customize.sh")],
        capture_output=True, text=True, env=base_env(extra))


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
    extra_bin = setup_sed_shim(work)
    etc_rel = "my_product/vendor/etc"
    modpath = os.path.join(work, "modpath")
    p = run_install(FIXTURE, modpath)
    print(p.stdout)
    expect(p.returncode == 0, f"installer exit {p.returncode}: {p.stderr}")
    build_id_path = os.path.join(modpath, "build.id")
    expect(os.path.exists(build_id_path) and open(build_id_path).read().strip() == "TEST_BUILD_1",
           "build.id should be recorded at install time")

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

    # Fallback system_ext default.xml is skipped when a panel config exists.
    sysroot_fb = os.path.join(work, "sysroot-fallback")
    shutil.copytree(FIXTURE, sysroot_fb)
    os.makedirs(os.path.join(sysroot_fb, "system_ext", "etc"))
    with open(os.path.join(sysroot_fb, "system_ext", "etc",
                           "display_brightness_config_default.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            "<root>\n"
            '  <brightness_table max="2000" min="2">\n'
            "    <level>2,2,2.0,1.0</level>\n"
            "    <level>4095,4095,800.0,1.0</level>\n"
            "  </brightness_table>\n"
            "</root>\n"
        )
    modpath_fb = os.path.join(work, "modpath-fallback")
    p_fb = run_install(sysroot_fb, modpath_fb)
    expect(p_fb.returncode == 0, f"fallback test exit {p_fb.returncode}: {p_fb.stderr}")
    expect(not os.path.exists(os.path.join(
        modpath_fb, "overlay", "system_ext", "etc",
        "display_brightness_config_default.xml")),
        "fallback default.xml should be skipped when panel config exists")

    # Edge-case XML formatting: spaces/decimals in luxs/appLevels,
    # attributes/spaces on <lux>, and multi-line <lux-max>.
    sysroot_edge = os.path.join(work, "sysroot-edge")
    edge_etc = os.path.join(sysroot_edge, etc_rel)
    os.makedirs(edge_etc)
    shutil.copy(
        os.path.join(FIXTURE, etc_rel, "display_brightness_config_P_3.xml"),
        os.path.join(edge_etc, "display_brightness_config_P_3.xml"),
    )
    with open(os.path.join(edge_etc, "display_brightness_app_list.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            "<root>\n"
            "  <backlightStat>\n"
            "    <luxs>0, 1000, 20000, 60000.0, 120000</luxs>\n"
            "    <appLevels>2.5, 150, 650, 900.5, 1050</appLevels>\n"
            "    <maxLux>60000</maxLux>\n"
            "  </backlightStat>\n"
            '  <global_brightness_limit nit="1000"/>\n'
            "</root>\n"
        )
    with open(os.path.join(edge_etc, "multimedia_display_brightness_config.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            "<root>\n"
            "  <lux_table>\n"
            '    <lux type="a"> 0, 2.5</lux>\n'
            '    <lux type="a"> 20000, 650.0</lux>\n'
            '    <lux type="a"> 120000, 1050.5</lux>\n'
            "  </lux_table>\n"
            "</root>\n"
        )
    with open(os.path.join(edge_etc, "dynamic_brightness_range_config.xml"), "w") as f:
        f.write(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            "<root>\n"
            "  <lux_config>\n"
            "    <lux>0,20000,120000</lux>\n"
            "    <lux-min>1.0,50.0,80.0</lux-min>\n"
            "    <lux-max>200, 800.5,\n"
            "      1100, 1800</lux-max>\n"
            "  </lux_config>\n"
            "</root>\n"
        )
    modpath_edge = os.path.join(work, "modpath-edge")
    p_edge = run_install(sysroot_edge, modpath_edge)
    expect(p_edge.returncode == 0, f"edge test exit {p_edge.returncode}: {p_edge.stderr}")
    edge_ov = os.path.join(modpath_edge, "overlay", etc_rel)
    edge_app = open(os.path.join(edge_ov, "display_brightness_app_list.xml")).read()
    expect("<maxLux>120000</maxLux>" in edge_app, "edge maxLux with spaces/decimals")
    expect("1800</appLevels>" in edge_app, "edge appLevels tail raised to 1800")
    edge_mm = open(os.path.join(edge_ov, "multimedia_display_brightness_config.xml")).read()
    expect('<lux type="a"> 120000,1800</lux>' in edge_mm, "edge <lux attr> tail raised")
    edge_dyn = open(os.path.join(edge_ov, "dynamic_brightness_range_config.xml")).read()
    expect("1800, 1800," in edge_dyn and "1800, 1800</lux-max>" in edge_dyn,
           f"edge multi-line lux-max raised: {edge_dyn}")
    expect("<lux-min>1.0,50.0,80.0</lux-min>" in edge_dyn, "edge lux-min untouched")

    # post-fs-data.sh: OTA build ID mismatch skips mounts and exits 0.
    mock_bin = os.path.join(work, "mockbin")
    os.makedirs(mock_bin)
    with open(os.path.join(mock_bin, "getprop"), "w") as f:
        f.write('#!/bin/sh\necho "${MOCK_BUILD_ID:-}"\n')
    with open(os.path.join(mock_bin, "mount"), "w") as f:
        f.write('#!/bin/sh\necho "MOUNT_CALLED $*" >> "${MOCK_MOUNT_LOG}"\nexit 0\n')
    with open(os.path.join(mock_bin, "chcon"), "w") as f:
        f.write('#!/bin/sh\nexit 0\n')
    for tool in ("getprop", "mount", "chcon"):
        os.chmod(os.path.join(mock_bin, tool), 0o755)
    mock_mount_log = os.path.join(work, "mount.log")
    pfd_mod = os.path.join(work, "obu")
    shutil.copytree(modpath, pfd_mod)
    shell = shutil.which("dash") or "sh"
    pfd_env = base_env({
        "PATH": mock_bin + os.pathsep + (extra_bin + os.pathsep if extra_bin else "") + os.environ.get("PATH", ""),
        "OPLUS_BRIGHTNESS_SYSROOT": FIXTURE,
        "MOCK_BUILD_ID": "OTA_BUILD_2",
        "MOCK_MOUNT_LOG": mock_mount_log,
    })
    p_pfd = subprocess.run([shell, os.path.join(pfd_mod, "post-fs-data.sh")],
                           capture_output=True, text=True, env=pfd_env)
    expect(p_pfd.returncode == 0, f"post-fs-data mismatch exit {p_pfd.returncode}")
    expect(not os.path.exists(mock_mount_log), "post-fs-data should skip mount on OTA mismatch")
    b_log = open(os.path.join(pfd_mod, "brightness.log")).read()
    expect("ROM build changed" in b_log, f"brightness.log should note ROM change: {b_log}")

    # post-fs-data.sh: matching build ID mounts entries and exits 0.
    pfd_env["MOCK_BUILD_ID"] = "TEST_BUILD_1"
    p_pfd2 = subprocess.run([shell, os.path.join(pfd_mod, "post-fs-data.sh")],
                            capture_output=True, text=True, env=pfd_env)
    expect(p_pfd2.returncode == 0, f"post-fs-data match exit {p_pfd2.returncode}")
    expect(os.path.exists(mock_mount_log), "post-fs-data should mount on matching build ID")
    b_log2 = open(os.path.join(pfd_mod, "brightness.log")).read()
    expect("mounted /my_product/vendor/etc/display_brightness_app_list.xml" in b_log2,
           f"brightness.log should list mounted files: {b_log2}")

    # action.sh: reads mountinfo (KernelSU style) and warns on OTA mismatch.
    act_mountinfo = os.path.join(work, "act-mountinfo")
    with open(act_mountinfo, "w") as f:
        f.write(
            "2000 76 254:89 /adb/modules/obu/overlay/my_product/vendor/etc/display_brightness_app_list.xml "
            "/my_product/vendor/etc/display_brightness_app_list.xml rw - f2fs /dev/block/dm-89 rw\n"
        )
    act_env = base_env({
        "PATH": mock_bin + os.pathsep + (extra_bin + os.pathsep if extra_bin else "") + os.environ.get("PATH", ""),
        "OPLUS_BRIGHTNESS_MOUNTINFO": act_mountinfo,
        "MOCK_BUILD_ID": "OTA_BUILD_2",
    })
    p_act = subprocess.run([shell, os.path.join(pfd_mod, "action.sh")],
                           capture_output=True, text=True, env=act_env)
    expect(p_act.returncode == 0, f"action.sh exit {p_act.returncode}")
    expect("WARNING: ROM changed" in p_act.stdout, "action.sh should warn on OTA mismatch")
    expect("/adb/modules/obu/overlay/my_product/vendor/etc/display_brightness_app_list.xml -> "
           "/my_product/vendor/etc/display_brightness_app_list.xml" in p_act.stdout,
           f"action.sh should show live mount from mountinfo: {p_act.stdout}")

    # action.sh: empty mountinfo prints none found.
    empty_mi = os.path.join(work, "empty-mountinfo")
    open(empty_mi, "w").close()
    act_env["OPLUS_BRIGHTNESS_MOUNTINFO"] = empty_mi
    act_env["MOCK_BUILD_ID"] = "TEST_BUILD_1"
    p_act2 = subprocess.run([shell, os.path.join(pfd_mod, "action.sh")],
                            capture_output=True, text=True, env=act_env)
    expect(p_act2.returncode == 0, f"action.sh empty exit {p_act2.returncode}")
    expect("none found" in p_act2.stdout, "action.sh should report none found when unmounted")
    expect("WARNING: ROM changed" not in p_act2.stdout, "action.sh should not warn when build matches")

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
