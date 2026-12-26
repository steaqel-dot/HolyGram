"""Build only an offline test, without Telegram, provisioning profiles or secrets."""
import base64
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import subprocess
import sys
import tempfile
import time
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from holygram_keychain_simulator import run

ID = "org.steaqel.HolyGram.GroupCheck"
NAME = "HolygramCheck"
CORE = "submodules/PasscodeCore/Sources/HolygramStandaloneKeychain.swift"
SOURCES = [CORE, HERE / "SigningProbe.swift"]
TEMP = Path(os.environ["RUNNER_TEMP"])


def host(work):
    # Supply a signed, non-executed fixture to the diagnostic metadata reader.
    binary = work / "unit"
    run("xcrun", "swiftc", "-warnings-as-errors", *SOURCES, HERE / "ProbeTests.swift", "-o", binary)
    fixture = work / "fixture"
    fixture.write_bytes(binary.read_bytes())
    fixture.chmod(0o755)
    ent = work / "fixture.plist"
    ent.write_bytes(plistlib.dumps({"application-identifier": "SIMTEAM123." + ID,
                                  "keychain-access-groups": ["SIMTEAM123.shared"]}))
    run("codesign", "--force", "--sign", "-", "--entitlements", ent, fixture)
    print(run(binary, fixture), flush=True)


def build(work, simulator):
    sdk = "iphonesimulator" if simulator else "iphoneos"
    target = "arm64-apple-ios17.0" + ("-simulator" if simulator else "")
    sdk_path = run("xcrun", "--sdk", sdk, "--show-sdk-path")
    app = work / ("Sim" if simulator else "Payload") / (NAME + ".app")
    app.mkdir(parents=True)
    binary = app / NAME
    platform = "iPhoneSimulator" if simulator else "iPhoneOS"
    scene = {"UISceneConfigurationName": "Check", "UISceneDelegateClassName": "CheckScene"}
    info = {
        "CFBundleIdentifier": ID, "CFBundleName": NAME, "CFBundleDisplayName": "Holygram Check 2",
        "CFBundleExecutable": NAME, "CFBundlePackageType": "APPL", "CFBundleVersion": "2",
        "CFBundleDevelopmentRegion": "ru", "CFBundleShortVersionString": "2.0",
        "CFBundleInfoDictionaryVersion": "6.0", "LSRequiresIPhoneOS": True, "UIDeviceFamily": [1],
        "MinimumOSVersion": "17.0", "CFBundleSupportedPlatforms": [platform], "UILaunchScreen": {},
        "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
        "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False, "UISceneConfigurations": {
            "UIWindowSceneSessionRoleApplication": [scene]}},
    }
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    run("plutil", "-lint", app / "Info.plist")
    options = []
    if simulator:
        # Only the simulator gets a dummy identity. No App Group.
        ent = work / "simulator.plist"
        ent.write_bytes(plistlib.dumps({"application-identifier": "SIMTEAM123." + ID,
                                      "keychain-access-groups": ["SIMTEAM123." + ID]}))
        for arg in ("-sectcreate", "__TEXT", "__entitlements", ent):
            options.extend(["-Xlinker", arg])
    run("xcrun", "--sdk", sdk, "swiftc", "-target", target, "-sdk", sdk_path,
        "-Osize", *SOURCES, HERE / "Phone.swift", "-framework", "UIKit", "-framework", "Security",
        *options, "-o", binary)
    run("xcrun", "lipo", binary, "-verify_arch", "arm64")
    expected = "IOSSIMULATOR" if simulator else "IOS"
    assert re.search(r"platform\s+" + expected + r"\s*$", run("xcrun", "vtool", "-show-build", binary), re.M)
    if simulator:
        run("codesign", "--force", "--sign", "-", app)
    else:
        assert b"SIMTEAM123" not in binary.read_bytes()
        assert "Telegram" not in run("xcrun", "otool", "-L", binary)
        assert "__entitlements" not in run("xcrun", "otool", "-l", binary)
    return app


def pack(work):
    app = build(work, False)
    # An ad hoc template, not an installable identity. A signer must replace
    # the dummy prefix under the user's profile. Never request wildcard groups.
    key = "keychain-access-groups"
    requested = {key: ["0000000000." + ID]}
    ent = work / "template.plist"
    ent.write_bytes(plistlib.dumps(requested))
    run("codesign", "--force", "--sign", "-", "--entitlements", ent, app)
    run("codesign", "--verify", "--strict", app)
    actual = work / "embedded.plist"
    run("codesign", "-d", "--entitlements", actual, "--xml", app)
    assert plistlib.loads(actual.read_bytes()) == requested
    assert not (app / "embedded.mobileprovision").exists()
    # Verify how a signer remapping the prefix will name this app's group.
    assert ["SIMTEAM123." + group[11:] for group in requested[key]] == ["SIMTEAM123." + ID]
    output = TEMP / "Holygram-Check-2.ipa"
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as ipa:
        for item in sorted(app.rglob("*")):
            if item.is_file():
                ipa.write(item, item.relative_to(work))
    with zipfile.ZipFile(output) as ipa:
        parent = "Payload/" + NAME + ".app/"
        assert set(ipa.namelist()) == {parent + "Info.plist", parent + NAME, parent + "_CodeSignature/CodeResources"}
        assert ipa.testzip() is None and 0 < output.stat().st_size < 2_000_000
        assert ipa.getinfo(parent + NAME).external_attr >> 16 & 0o111
        assert ipa.read(parent + NAME) == (app / NAME).read_bytes()
        assert plistlib.loads(ipa.read(parent + "Info.plist"))["CFBundleIdentifier"] == ID
    print("Verified standalone iPhone diagnostic, bytes:", output.stat().st_size, flush=True)


def sim(*args, **kw):
    return run("xcrun", "simctl", *args, **kw)


def exercise(work):
    app = build(work, True)
    devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
    options = [(runtime, d["deviceTypeIdentifier"]) for runtime, rows in devices.items()
               if ".iOS-" in runtime and int(runtime.split(".iOS-")[1].split("-")[0]) >= 17
               for d in rows if ".iPhone-" in d.get("deviceTypeIdentifier", "")]
    runtime, model = min(options, key=lambda pair: ("iPhone-SE" not in pair[1], pair[0], pair[1]))
    print("Signing check simulator", runtime, model, flush=True)
    udid = sim("create", "Check-CI", model, runtime)
    video = work / "result.mp4"
    rec = None
    try:
        sim("bootstatus", udid, "-b", timeout=480)
        sim("install", udid, app, timeout=300)
        result = Path(sim("get_app_container", udid, ID, "data")) / "Documents/result"
        for n in (1, 2):
            result.unlink(missing_ok=True)
            if n == 2:
                rec = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec=h264", str(video)])
                time.sleep(3)
            for attempt in range(3):
                try:
                    sim("launch", udid, ID, timeout=120)
                    break
                except subprocess.CalledProcessError:
                    if attempt == 2 or result.is_file():
                        raise
                    time.sleep(6)
            deadline = time.monotonic() + 60
            while not result.is_file() and time.monotonic() < deadline:
                time.sleep(0.5)
            code = result.read_text() if result.is_file() else "missing"
            print("Signing check launch", n, code, flush=True)
            if not re.fullmatch("OK-E[A-Z]{2}", code):
                raise RuntimeError("Private Keychain self-check failed")
            # Sample the actual display on both launches even on headless
            # runners where the video codec is not available.
            time.sleep(4)
            png, jpg = work / "screen.png", work / "frame.jpg"
            png.unlink(missing_ok=True)
            sim("io", udid, "screenshot", png)
            run("sips", "-Z", "680", "-s", "format", "jpeg", "-s", "formatOptions", "76", png, "--out", jpg)
            print("CI_STILL_" + str(n), base64.b64encode(jpg.read_bytes()).decode("ascii"), flush=True)
            if n == 1:
                sim("terminate", udid, ID)
                time.sleep(2)
        if rec.poll() is None:
            rec.send_signal(signal.SIGINT)
            try:
                rec.wait(timeout=25)
            except subprocess.TimeoutExpired:
                rec.kill()
                rec.wait()
        if video.is_file() and video.stat().st_size:
            try:
                print(run("xcrun", "swift", HERE / "Frames.swift", video), flush=True)
            except subprocess.SubprocessError:
                print("::warning::Video unavailable. Review both captured display frames.")
    finally:
        if rec is not None and rec.poll() is None:
            rec.terminate()
        try:
            sim("shutdown", udid, timeout=45)
            sim("delete", udid, timeout=45)
        except subprocess.SubprocessError:
            print("::warning::Temporary simulator cleanup deferred to hosted VM teardown.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        {"host": host, "simulator": exercise, "device": pack}[sys.argv[1]](Path(temp))
