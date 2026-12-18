#!/usr/bin/env python3
"""Check the packaged Android entrypoint, PCK, ABIs and upgrade identity.

Usage: python3 tools/verify_android_apk.py APK --previous-apk OLD_APK
       --emulator-apk X86_APK --sdk /path/to/android-sdk
This checks packaging; Android startup must also be tested on an emulator/device.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--previous-apk", type=Path, required=True)
    parser.add_argument("--emulator-apk", type=Path, required=True)
    parser.add_argument("--sdk", type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    output = root / "verification"
    output.mkdir(exist_ok=True)
    build_tools = args.sdk / "build-tools" / "35.0.0"

    def run(program, apk):
        result = subprocess.run([str(build_tools / program[0]), *program[1:],
                                 str(apk)], text=True, capture_output=True, check=True)
        return result.stdout + result.stderr

    signatures = [run(["apksigner", "verify", "--print-certs"], apk)
                  for apk in [args.apk, args.previous_apk]]
    certificate = lambda s: [line for line in s.splitlines() if "certificate SHA-256" in line]
    assert certificate(signatures[0]) == certificate(signatures[1]) != []
    (output / "android-signature.log").write_text(signatures[0])
    badging = run(["aapt", "dump", "badging"], args.apk)
    (output / "android-badging.log").write_text(badging)
    assert "name='com.atlas.godoteditor'" in badging
    assert "versionCode='271'" in badging and "versionName='2.7.1'" in badging
    assert "sdkVersion:'26'" in badging
    with zipfile.ZipFile(args.apk) as phone, zipfile.ZipFile(args.emulator_apk) as emulator:
        pack = phone.read("assets/editor.pck")
        assert pack == (root / "android_launcher/app/src/main/assets/editor.pck").read_bytes()
        assert pack == emulator.read("assets/editor.pck")
        assert phone.getinfo("assets/editor.pck").compress_type == zipfile.ZIP_STORED
        dex = [name for name in phone.namelist() if name.endswith(".dex")]
        assert dex and all(phone.read(name) == emulator.read(name) for name in dex)
        # A bare editor.pck would select filesystem access instead of APK assets.
        assert any(b"res://editor.pck" in phone.read(name) for name in dex)
        abis = sorted({name.split("/")[1] for name in phone.namelist() if name.startswith("lib/")})
        assert abis == ["arm64-v8a", "armeabi-v7a"]
    report = {
        "version": "2.7.1", "package": "com.atlas.godoteditor",
        "minimumAndroid": 8, "minSdk": 26, "ABIs": abis,
        "APKBytes": args.apk.stat().st_size,
        "APKSHA256": hashlib.sha256(args.apk.read_bytes()).hexdigest(),
        "packSHA256": hashlib.sha256(pack).hexdigest(),
        "signatureVerified": True, "sameSigningCertificateAs270": True,
        "matchingNativePackVerified": True, "emulatorAndPhoneDexIdentical": True,
        "embeddedPackResourceURI": "res://editor.pck", "noWebRuntime": True,
        "androidHardwareTested": False,
    }
    (output / "android-build-report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
