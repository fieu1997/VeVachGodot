#!/usr/bin/env python3
"""Build a signed Godot 4.7.2 debug APK for VeVachGodot 4.0 strictly inside APP_DIR."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile

APP_DIR = Path(__file__).resolve().parent
VERSION = "4.7.2"
CACHE_CANDIDATES = [
    Path.home() / ".cache" / "srcg1-build" / VERSION,
    Path.home() / ".cache" / "srcg2-build" / VERSION,
    Path.home() / ".cache" / "animgodot-build" / VERSION,
]
PREFIX = Path(os.environ.get("PREFIX", "/data/data/com.termux/files/usr"))
KEYSTORE_CANDIDATES = [
    Path("/storage/emulated/0/Documents/srcG1/android/build/.android/debug.keystore"),
    Path("/storage/emulated/0/Documents/SrcG2/android/build/.android/debug.keystore"),
    APP_DIR / "android" / "build" / ".android" / "debug.keystore",
]
DOWNLOAD_OUT = Path("/storage/emulated/0/Download/VeVachGodot_4.0.apk")


def pick_existing(candidates):
    for c in candidates:
        if c.exists():
            return c
    return candidates[0]


def run(command, env):
    subprocess.run([str(arg) for arg in command], cwd=APP_DIR, env=env, check=True)


def main():
    cache_dir = pick_existing([c for c in CACHE_CANDIDATES if (c / "godot").is_file()] or CACHE_CANDIDATES)
    runtime = cache_dir / "godot"
    glibc = cache_dir / "glibc" / "lib" / "aarch64-linux-gnu"
    loader = glibc / "ld-linux-aarch64.so.1"
    java_sdk = PREFIX / "lib" / "jvm" / "java-21-openjdk"
    keystore = pick_existing([k for k in KEYSTORE_CANDIDATES if k.is_file()] or KEYSTORE_CANDIDATES)
    template = cache_dir / "share" / "godot" / "export_templates" / (VERSION + ".stable") / "android_debug.apk"
    for required in (runtime, loader, keystore, java_sdk / "bin" / "java", template):
        if not required.is_file():
            raise SystemExit(f"Missing build dependency: {required}")

    env = os.environ.copy()
    env.pop("LD_PRELOAD", None)
    for key, folder in (("XDG_CONFIG_HOME", "config"),
                        ("XDG_DATA_HOME", "share"), ("XDG_CACHE_HOME", "cache")):
        env[key] = str(cache_dir / folder)
        Path(env[key]).mkdir(parents=True, exist_ok=True)
    env["JAVA_HOME"] = str(java_sdk)
    godot_cmd = [loader, "--library-path", glibc, runtime]
    proot_bin = shutil.which("proot")
    tmp_dir = PREFIX / "tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    godot = [proot_bin, "-b", f"{tmp_dir}:/tmp"] + godot_cmd if proot_bin else godot_cmd

    sdk = cache_dir / "sdk"
    settings = cache_dir / "config" / "godot" / "editor_settings-4.7.tres"
    settings.parent.mkdir(parents=True, exist_ok=True)
    values = {
        "export/android/java_sdk_path": str(java_sdk),
        "export/android/android_sdk_path": str(sdk),
        "export/android/debug_keystore": str(keystore),
        "export/android/debug_keystore_user": "androiddebugkey",
        "export/android/debug_keystore_pass": "android",
    }
    settings_content = ('[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                        + "".join(f"{key}={json.dumps(value)}\n" for key, value in values.items()))
    settings.write_text(settings_content)

    # Prepare raw .bytes for alpha picking/export on Android, then import & export APK
    run(godot + ["--headless", "--path", APP_DIR, "--script", "tools/prepare_android_assets.gd"], env)
    run(godot + ["--headless", "--path", APP_DIR, "--editor", "--import"], env)

    output = APP_DIR / "VeVachGodot.apk"
    pending = APP_DIR / "VeVachGodot.build.apk"
    try:
        run(godot + ["--headless", "--path", APP_DIR, "--export-debug", "Android APK", pending], env)
        run(["apksigner", "verify", "--verbose", "--print-certs", pending], env)
        run(["zipalign", "-c", "-P", "16", "4", pending], env)
        with zipfile.ZipFile(pending) as archive:
            names = archive.namelist()
            if len(names) != len(set(names)) or archive.testzip() is not None:
                raise RuntimeError("APK has duplicate or corrupt entries")
            if "assets/project.binary" not in names or "assets/assets.sparsepck" not in names:
                raise RuntimeError("APK lacks freshly exported Godot resources")
        pending.replace(output)
        try:
            os.utime(output, None)
        except OSError:
            pass
        print(f"APK: {output} ({output.stat().st_size / 1048576:.1f} MiB)")
        if DOWNLOAD_OUT.parent.is_dir():
            try:
                shutil.copyfile(output, DOWNLOAD_OUT)
                print(f"Copied APK -> {DOWNLOAD_OUT}")
            except OSError as exc:
                print(f"Note: could not copy to Download ({exc}); use {output}")
    finally:
        pending.unlink(missing_ok=True)
        Path(str(pending) + ".idsig").unlink(missing_ok=True)
        shutil.rmtree(APP_DIR / "android_raw", ignore_errors=True)


if __name__ == "__main__":
    main()
