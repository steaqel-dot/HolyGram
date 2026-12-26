"""Observe the full app on a fresh CI simulator. No user credentials or account."""
import base64
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import time

BUNDLE = "org.steaqel.HolyGram.Standalone"


def run(*args, timeout=180, stderr=None):
    return subprocess.check_output(list(map(str, args)), text=True, timeout=timeout, stderr=stderr).strip()


def sim(*args, **kwargs):
    return run("xcrun", "simctl", *args, **kwargs)


def choose(devices):
    phones = []
    for runtime, rows in devices.items():
        # A device-specific iPhone Duo runtime sorts after the regular one.
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-([0-9]+)(?:-([0-9]+))?", runtime)
        if not match:
            continue
        for row in rows:
            model = row.get("deviceTypeIdentifier", "")
            if (not row.get("isAvailable", True) or ".iPhone-" not in model
                    or "Duo" in model or "Fold" in model):
                continue
            score = (int(match[1]), int(match[2] or 0), model.endswith(".iPhone-15-Pro-Max"),
                     model.endswith(".iPhone-17e"), "Pro" not in model, "Max" not in model)
            phones.append((score, runtime, model))
    if not phones:
        raise RuntimeError("No regular iPhone simulator on iOS 27")
    _, runtime, model = max(phones)
    return runtime, model


def screenshot(device, capture):
    capture.unlink(missing_ok=True)
    try:
        sim("io", device, "screenshot", capture, stderr=subprocess.PIPE)
    except subprocess.CalledProcessError as error:
        # Never guess the display ID. Read the advertised primary display and
        # only handle this specific ambiguity; propagate other errors.
        log = error.stderr or ""
        match = re.search(r"--display=(\d+)\s+[^\n]*?\(primary\)", log)
        if "Cannot choose between" not in log or not match:
            print(log[-400:], flush=True)
            raise
        capture.unlink(missing_ok=True)
        sim("io", device, "screenshot", "--display=" + match[1], capture)
    with capture.open("rb") as image:
        if image.read(8) != b"\x89PNG\r\n\x1a\n" or capture.stat().st_size < 100:
            raise RuntimeError("Invalid simulator screenshot")


def observe(phase, capture):
    # Only the empty disposable welcome-screen test runs here.
    if not capture.is_file():
        return
    jpg = capture.with_suffix(".jpg")
    try:
        run("sips", "-Z", "700", "-s", "format", "jpeg", "-s", "formatOptions", "74", capture, "--out", jpg)
        print("HG_SIM_" + phase.replace(" ", "_"), base64.b64encode(jpg.read_bytes()).decode("ascii"), flush=True)
    except (OSError, subprocess.SubprocessError):
        print("::warning::Could not encode the optional preview.", flush=True)


def verify(device, phase, work, reader):
    for attempt in range(3):
        try:
            sim("launch", device, BUNDLE, "-AppleLanguages", "(en)", "-AppleLocale", "en_US")
            print("Simulator accepted", phase, flush=True)
            break
        except subprocess.CalledProcessError:
            if attempt == 2:
                raise
            time.sleep(10)
    capture = work / "screen.png"
    deadline = time.monotonic() + 240
    hits = 0
    try:
        while time.monotonic() < deadline:
            time.sleep(6)
            screenshot(device, capture)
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
    finally:
        observe(phase, capture)


def preflight(reader, selection, work):
    devices = json.loads(sim("list", "devices", "available", "-j"))["devices"]
    runtime, model = choose(devices)
    print("Checking simulator before compilation:", runtime, model, flush=True)
    device = sim("create", "Holygram-Integration", model, runtime)
    sim("bootstatus", device, "-b", timeout=540)
    image = work / "preflight.png"
    screenshot(device, image)
    run(reader, image)
    sim("shutdown", device, timeout=120)
    selection.write_text(device)
    print("Verified capture and Vision on the selected device. App not installed yet.", flush=True)


def smoke(app, reader, selection, work):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != BUNDLE or info.get("HolygramStandalone") is not True:
        raise ValueError("Unexpected simulator bundle")
    binary = app / info["CFBundleExecutable"]
    if "IOSSIMULATOR" not in run("xcrun", "vtool", "-show-build", binary):
        raise ValueError("Expected simulator platform")
    device = selection.read_text().strip()
    if not re.fullmatch(r"[0-9A-Fa-f-]{36}", device):
        raise ValueError("Missing preflight device")
    try:
        sim("bootstatus", device, "-b", timeout=540)
        screenshot(device, work / "awake.png")
        print("Installing full simulator application", flush=True)
        sim("install", device, app, timeout=600)
        verify(device, "first launch", work, reader)
        sim("terminate", device, BUNDLE)
        time.sleep(2)
        verify(device, "relaunch", work, reader)
    finally:
        try:
            sim("shutdown", device, timeout=90)
            sim("delete", device, timeout=60)
        except subprocess.SubprocessError:
            print("::warning::Temporary simulator cleanup deferred to VM teardown.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        reader = Path(sys.argv[2])
        selection = reader.parent / "checked-simulator-id"
        if sys.argv[1] == "--preflight":
            preflight(reader, selection, Path(directory))
        else:
            smoke(Path(sys.argv[1]), reader, selection, Path(directory))
