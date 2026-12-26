"""Run the standalone storage code twice in an isolated iOS Simulator before Bazel."""

import json
from pathlib import Path
import plistlib
import subprocess
import tempfile

BUNDLE = "org.steaqel.HolyGram.Standalone"
CORE = Path("submodules/PasscodeCore/Sources")
HEADER = Path("submodules/BuildConfig/PublicHeaders")


def run(*args, timeout=90):
    return subprocess.check_output(list(map(str, args)), text=True, timeout=timeout).strip()


def inputs(work):
    # Compile the actual storage classes without pulling the rest of Telegram into this test.
    errors = (CORE / "PasscodeCrypto.swift").read_text().split("@available(macOS", 1)[0]
    source = (CORE / "Passcode.swift").read_text().split("public enum PasscodeKind:", 1)[0]
    assert "final class PasscodeKeychain:" in source and "public enum PasscodeError:" in errors
    storage = work / "PasscodeStorage.swift"
    storage.write_text(errors[errors.index("public enum PasscodeError:"):] + "\n" +
                       source.replace("import SwiftSignalKit", ""))
    return [CORE / "HolygramStandaloneKeychain.swift", storage,
            "submodules/TelegramUI/Sources/HolygramLaunchPolicy.swift",
            "tests/HolygramKeychainSmoke.swift"]


def build(work, files, sdk, app=None):
    target = "arm64-apple-ios17.0" + ("-simulator" if app else "")
    sdk_path = run("xcrun", "--sdk", sdk, "--show-sdk-path")
    swift = ["xcrun", "swiftc", "-target", target, "-sdk", sdk_path,
             "-import-objc-header", HEADER / "BuildConfig/BuildConfig.h", *files]
    if not app:
        run(*swift, "-typecheck")
        return
    obj = work / "BuildConfig.o"
    run("xcrun", "clang", "-target", target, "-isysroot", sdk_path, "-fobjc-arc",
        "-fmodules", "-I", HEADER, "-include", "Security/Security.h",
        "-DAPP_CONFIG_API_ID=0", '-DAPP_CONFIG_API_HASH=""', '-DAPP_SPECIFIC_URL_SCHEME="holygram"',
        "-DAPP_CONFIG_IS_INTERNAL_BUILD=0", "-DAPP_CONFIG_IS_APPSTORE_BUILD=0",
        "-DAPP_CONFIG_APPSTORE_ID=0", "-DAPP_CONFIG_IS_ICLOUD_ENABLED=0", "-DAPP_CONFIG_IS_SIRI_ENABLED=0",
        "-c", "submodules/BuildConfig/Sources/BuildConfig.m", "-o", obj)
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": "Smoke", "CFBundleName": "Smoke", "CFBundleIdentifier": BUNDLE,
        "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
        "CFBundleSupportedPlatforms": ["iPhoneSimulator"], "MinimumOSVersion": "17.0",
        "UIDeviceFamily": [1], "LSRequiresIPhoneOS": True,
    }))
    # Simulator-only identity, never copied to the IPA. No shared app group.
    entitlement = work / "sim.plist"
    entitlement.write_bytes(plistlib.dumps({"application-identifier": "SIMTEAM123." + BUNDLE}))
    run(*swift, obj, "-framework", "Security", "-framework", "UIKit",
        "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__entitlements",
        "-Xlinker", entitlement, "-o", app / "Smoke")
    run("codesign", "--force", "--sign", "-", app)


def main(work):
    files = inputs(work)
    build(work, files, "iphoneos")
    print("Device SDK storage typecheck passed.", flush=True)
    devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
    options = [(runtime, device["deviceTypeIdentifier"]) for runtime, rows in devices.items()
               if ".iOS-" in runtime for device in rows if ".iPhone-" in device.get("deviceTypeIdentifier", "")]
    if not options:
        print("::warning::No installed iPhone simulator runtime. Device SDK check only.")
        return
    runtime, model = max(options)
    app = work / "Smoke.app"
    build(work, files, "iphonesimulator", app)
    udid = run("xcrun", "simctl", "create", "Holygram-CI", model, runtime)
    try:
        run("xcrun", "simctl", "bootstatus", udid, "-b", timeout=180)
        run("xcrun", "simctl", "install", udid, app)
        for mode in ("--first", "--reopen"):
            output = run("xcrun", "simctl", "launch", "--console", udid, BUNDLE, mode, timeout=45)
            if "HG_SMOKE_OK" not in output:
                raise RuntimeError("Simulator storage check failed " + mode)
            print("Verified iOS Simulator storage", runtime, mode, flush=True)
    finally:
        run("xcrun", "simctl", "delete", udid)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
