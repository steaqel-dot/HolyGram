"""Configure a personal iPhone build and protect the IPA before uploading it."""

import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import zipfile


def credentials(api_id, api_hash):
    if not re.fullmatch(r"[1-9][0-9]{0,9}", api_id) or int(api_id) > 2147483647:
        raise ValueError("Check TELEGRAM_API_ID")
    if not re.fullmatch(r"[0-9a-fA-F]{32}", api_hash) or api_hash == "0" * 32:
        raise ValueError("Check TELEGRAM_API_HASH")
    return {"api_id": api_id, "api_hash": api_hash}


def configure(path, api_id, api_hash):
    data = json.loads(path.read_text())
    data.update(credentials(api_id, api_hash))
    path.chmod(0o600)
    path.write_text(json.dumps(data))


def password():
    value = os.environ.pop("HOLYGRAM_ARCHIVE_PASSWORD", "")
    if not re.fullmatch(r"[!-~]{24,128}", value):
        raise ValueError("Use a random 24–128 character ASCII archive password without spaces.")
    return value.encode("ascii") + b"\n"


def protect(ipa, archive, key, *, test=False):
    tool = shutil.which("7zz") or shutil.which("7z")
    if not tool or not ipa.is_file() or archive.exists():
        raise RuntimeError("Check 7-Zip, IPA and output location")
    # Read the password from stdin. Never put it in the command line or artifact name.
    subprocess.run([tool, "a", "-tzip", "-mx=0", "-mem=AES256", "-p", str(archive), ipa.name],
                   cwd=ipa.parent, input=key * 2, check=True, timeout=180,
                   stdout=subprocess.DEVNULL, stderr=None if test else subprocess.DEVNULL)
    with zipfile.ZipFile(archive) as z:
        item, = z.infolist()
        if (item.filename != ipa.name or item.file_size != ipa.stat().st_size
                or not item.flag_bits & 1 or item.compress_type != 99):
            raise RuntimeError("Encrypted IPA validation failed")
    subprocess.run([tool, "t", str(archive)], input=key, check=True, timeout=180,
                   stdout=subprocess.DEVNULL, stderr=None if test else subprocess.DEVNULL)


def self_test():
    with tempfile.TemporaryDirectory() as work:
        temp = Path(work)
        cfg = temp / "iphone.json"
        cfg.write_text('{"bundle_id":"org.steaqel.HolyGram"}')
        value = secrets.token_hex(16)
        configure(cfg, "12345", value)
        if json.loads(cfg.read_text()) != dict(api_hash=value, api_id="12345", bundle_id="org.steaqel.HolyGram"):
            raise RuntimeError("Incorrect build configuration")
        for bad in (("", value), ("0", value), ("12345", ""), ("12345", "0" * 32)):
            try:
                credentials(*bad)
            except ValueError:
                continue
            raise RuntimeError("Invalid credentials accepted")
        ipa = temp / "test.ipa"
        ipa.write_bytes(os.urandom(2048))
        os.environ["HOLYGRAM_ARCHIVE_PASSWORD"] = secrets.token_hex(20)
        protect(ipa, temp / "test.zip", password(), test=True)
    print("Test configuration and encrypted ZIP verified with temporary data.")


if __name__ == "__main__":
    if sys.argv[1:] == ["test"]:
        self_test()
    elif sys.argv[1:] == ["configure"]:
        password()  # Fail before the long build if the delivery password is missing.
        configure(Path(os.environ["RUNNER_TEMP"]) / "iphone.json",
                  os.environ.get("TELEGRAM_API_ID", ""), os.environ.get("TELEGRAM_API_HASH", ""))
    elif sys.argv[1:] == ["protect"]:
        temp = Path(os.environ["RUNNER_TEMP"])
        protect(temp / "HolyGram-unsigned.ipa", temp / "HolyGram-personal.zip", password())
    else:
        raise SystemExit("Expected test, configure or protect")
