"""Check the device SDK or run the standalone storage code twice on a fresh CI simulator."""

import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time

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


def build(work, files, sdk, app=None, bundle=BUNDLE):
    target = "arm64-apple-ios17.0" + ("-simulator" if app else "")
    sdk_path = run("xcrun", "--sdk", sdk, "--show-sdk-path")
    swift = ["xcrun", "--sdk", sdk, "swiftc", "-target", target, "-sdk", sdk_path,
             "-import-objc-header", HEADER / "BuildConfig/BuildConfig.h", *files]
    if not app:
        run(*swift, "-typecheck")
        return
    obj = work / "BuildConfig.o"
    run("xcrun", "--sdk", sdk, "clang", "-target", target, "-isysroot", sdk_path, "-fobjc-arc",
        "-fmodules", "-I", HEADER, "-include", "Security/Security.h",
        "-DAPP_CONFIG_API_ID=0", '-DAPP_CONFIG_API_HASH=""', '-DAPP_SPECIFIC_URL_SCHEME="holygram"',
        "-DAPP_CONFIG_IS_INTERNAL_BUILD=0", "-DAPP_CONFIG_IS_APPSTORE_BUILD=0",
        "-DAPP_CONFIG_APPSTORE_ID=0", "-DAPP_CONFIG_IS_ICLOUD_ENABLED=0", "-DAPP_CONFIG_IS_SIRI_ENABLED=0",
        "-c", "submodules/BuildConfig/Sources/BuildConfig.m", "-o", obj)
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": "Smoke", "CFBundleName": "Smoke", "CFBundleIdentifier": bundle,
        "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
        "CFBundleInfoDictionaryVersion": "6.0", "CFBundleDevelopmentRegion": "en",
        "UIApplicationSceneManifest": {
            "UIApplicationSupportsMultipleScenes": False,
            "UISceneConfigurations": {"UIWindowSceneSessionRoleApplication": [
                {"UISceneConfigurationName": "Default", "UISceneDelegateClassName": "HolygramSmokeScene"}
            ]}
        },
        "UILaunchScreen": {}, "CFBundleSupportedPlatforms": ["iPhoneSimulator"], "MinimumOSVersion": "17.0",
        "UIDeviceFamily": [1], "LSRequiresIPhoneOS": True,
    }))
    # Simulator-only identity, never copied to the IPA. No shared app group.
    entitlement = work / "sim.plist"
    rights = {"application-identifier": "SIMTEAM123." + bundle}
    if bundle != BUNDLE:
        # A separate first group must never absorb the passcode or wallet key.
        rights["keychain-access-groups"] = ["SIMTEAM123.synthetic-shared"]
    entitlement.write_bytes(plistlib.dumps(rights))
    run(*swift, obj, "-framework", "Security", "-framework", "UIKit",
        "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__entitlements",
        "-Xlinker", entitlement, "-o", app / "Smoke")
    if "IOSSIMULATOR" not in run("xcrun", "vtool", "-show-build", app / "Smoke"):
        raise RuntimeError("Expected Simulator executable")
    # Preserve the original simulator control signing path. Only the second
    # identity needs an XML signature slot in addition to the Simulator section.
    flags = [] if bundle == BUNDLE else ["--entitlements", entitlement]
    run("codesign", "--force", "--sign", "-", *flags, app)
    run("codesign", "--verify", "--strict", app)


def main(work):
    run("xcrun", "swiftc", "-frontend", "-parse", "submodules/TelegramUI/Sources/AppDelegate.swift")
    files = inputs(work)
    if sys.argv[1:] == ["--device"]:
        build(work, files, "iphoneos")
        print("Device SDK storage typecheck passed.", flush=True)
        return
    devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
    options = [(runtime, device["deviceTypeIdentifier"]) for runtime, rows in devices.items()
               if ".iOS-18-" in runtime
               for device in rows if ".iPhone-" in device.get("deviceTypeIdentifier", "")]
    if not options:
        raise RuntimeError("No usable iPhone Simulator runtime")
    # Keep the simulated OS and device fixed for this CI branch.
    runtime, model = min(options, key=lambda pair: ("iPhone-SE" not in pair[1], pair[0], "Pro" in pair[1], pair[1]))
    print("Storage check:", runtime, model, flush=True)
    cases = [(BUNDLE, []), ("dev.example.owned.Holygram", ["--personal"])]
    for index, (bundle, _) in enumerate(cases):
        build(work, files, "iphonesimulator", work / f"Smoke{index}.app", bundle)
    udid = run("xcrun", "simctl", "create", "Holygram-CI", model, runtime)
    try:
        run("xcrun", "simctl", "bootstatus", udid, "-b", timeout=480)
        print("Booted. Installing storage test app.", flush=True)
        for index, (bundle, args) in enumerate(cases):
            print("Testing standalone identity", bundle, flush=True)
            app = work / f"Smoke{index}.app"
            run("xcrun", "simctl", "install", udid, app, timeout=300)
            result = Path(run("xcrun", "simctl", "get_app_container", udid, bundle, "data")) / "Documents/result"
            for mode, expected in (("--first", "created"), ("--reopen", "reopened")):
                result.unlink(missing_ok=True)
                if mode == "--reopen":
                    run("xcrun", "simctl", "terminate", udid, bundle)
                print("Launching", mode, flush=True)
                for attempt in range(3):
                    try:
                        run("xcrun", "simctl", "launch", udid, bundle, mode, *args, timeout=120)
                        break
                    except subprocess.CalledProcessError:
                        if result.is_file():
                            break
                        if attempt == 2:
                            raise
                        time.sleep(8)
                deadline = time.monotonic() + 75
                while True:
                    stage = result.read_text() if result.is_file() else "no result"
                    if stage == expected:
                        break
                    if stage.startswith("failure") or time.monotonic() > deadline:
                        raise RuntimeError("Simulator storage check failed " + mode + " at " + stage)
                    time.sleep(0.5)
                print("Verified iOS Simulator storage", runtime, mode, flush=True)
            run("xcrun", "simctl", "terminate", udid, bundle)
    finally:
        try:
            run("xcrun", "simctl", "shutdown", udid, timeout=45)
            run("xcrun", "simctl", "delete", udid, timeout=45)
        except subprocess.SubprocessError:
            print("::warning::Temporary simulator cleanup deferred to hosted VM teardown.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
