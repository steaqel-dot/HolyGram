"""Exercise the full app on an empty runner-only simulator. No account or signing keys."""

import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import time

BUNDLE = "org.steaqel.HolyGram.Standalone"


def run(*args, timeout=180):
    return subprocess.check_output(list(map(str, args)), text=True, timeout=timeout).strip()


def sim(*args, **kwargs):
    return run("xcrun", "simctl", *args, **kwargs)


def new_device():
    devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
    phones = [(runtime, d["deviceTypeIdentifier"]) for runtime, rows in devices.items()
              if ".iOS-27-" in runtime for d in rows if ".iPhone-" in d.get("deviceTypeIdentifier", "")]
    if not phones:
        raise RuntimeError("Missing iOS 27 simulator runtime")
    runtime, model = max(phones, key=lambda p: (p[0], "17e" in p[1], "Pro" not in p[1]))
    print("Fresh device:", runtime, model, flush=True)
    return sim("create", "Holygram-Integration", model, runtime)


def verify(device, phase, work, reader):
    for attempt in range(3):
        try:
            sim("launch", device, BUNDLE, "-AppleLanguages", "(en)", "-AppleLocale", "en_US")
            break
        except subprocess.CalledProcessError:
            if attempt == 2:
                raise
            time.sleep(10)
    capture = work / "screen.png"
    deadline = time.monotonic() + 240
    hits = 0
    while time.monotonic() < deadline:
        time.sleep(6)
        capture.unlink(missing_ok=True)
        sim("io", device, "screenshot", capture)
        result = run(reader, capture)
        if re.fullmatch(r"HG-[A-Z-]+", result):
            raise RuntimeError(phase + " displayed " + result)
        if result not in ("welcome", "login"):
            hits = 0
            continue
        hits += 1
        if hits == 2:
            print("Confirmed", phase, result, "on two consecutive screenshots", flush=True)
            return
    raise RuntimeError(phase + " did not display the welcome or phone-number screen")


def smoke(app, reader, work):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != BUNDLE or info.get("HolygramStandalone") is not True:
        raise ValueError("Unexpected simulator bundle")
    binary = app / info["CFBundleExecutable"]
    if "IOSSIMULATOR" not in run("xcrun", "vtool", "-show-build", binary):
        raise ValueError("Expected simulator platform")
    device = new_device()
    try:
        sim("bootstatus", device, "-b", timeout=540)
        print("Installing full simulator application", flush=True)
        sim("install", device, app, timeout=480)
        verify(device, "first launch", work, reader)
        sim("terminate", device, BUNDLE)
        time.sleep(2)
        verify(device, "relaunch", work, reader)
    finally:
        try:
            sim("shutdown", device, timeout=60)
            sim("delete", device, timeout=60)
        except subprocess.SubprocessError:
            print("::warning::Temporary simulator cleanup deferred to VM teardown.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        smoke(Path(sys.argv[1]), Path(sys.argv[2]), Path(directory))
