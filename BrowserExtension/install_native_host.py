#!/usr/bin/env python3
"""Explicit per-user Chrome registration. Never run automatically at app startup."""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import stat
import tempfile
import sys


def private_directory(path):
    if path.is_symlink():
        raise ValueError("Installation directory must not be a symlink.")
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not stat.S_ISDIR(path.stat().st_mode) or path.stat().st_uid != os.getuid():
        raise ValueError("Installation directory must be owned by you.")
    path.chmod(0o700)


def install(extension_id, app, manifest_directory, support_directory):
    if not re.fullmatch(r"[a-p]{32}", extension_id):
        raise ValueError("Copy the 32-letter extension ID from chrome://extensions.")
    app = Path(app).expanduser().resolve()
    if app.suffix != ".app" or not (app / "Contents/MacOS/LittleRadio").is_file():
        raise ValueError("--app must point to the built Catecho.app bundle.")
    manifest_directory, support_directory = Path(manifest_directory), Path(support_directory)
    for directory in (support_directory, manifest_directory):
        private_directory(directory)
    host = support_directory / "native_host.py"
    jobs = support_directory / "video_jobs.py"
    config = support_directory / "browser.json"
    launcher = support_directory / "catecho-reader-host"
    manifest_path = manifest_directory / "com.catecho.reader.json"
    for file in (host, jobs, config, launcher, manifest_path):
        try:
            info = file.lstat()
        except FileNotFoundError:
            continue
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
            raise ValueError("Installation files must be owned, single-link regular files.")
    def publish(path, data, mode=0o600):
        fd, temporary = tempfile.mkstemp(prefix=".install-", dir=path.parent)
        try:
            with os.fdopen(fd, "wb") as handle:
                os.fchmod(handle.fileno(), mode)
                handle.write(data); handle.flush(); os.fsync(handle.fileno())
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary): os.unlink(temporary)
    publish(host, Path(__file__).with_name("native_host.py").read_bytes())
    publish(jobs, Path(__file__).with_name("video_jobs.py").read_bytes())
    publish(config, (json.dumps({"schemaVersion": 1, "extensionID": extension_id}) + "\n").encode())
    publish(launcher, ("#!/bin/sh\nexec " + " ".join(shlex.quote(part) for part in (sys.executable, str(host), "--app", str(app))) + ' "$@"\n').encode(), 0o700)
    publish(manifest_path, (json.dumps({"name": "com.catecho.reader", "description": "Catecho reader capture", "path": str(launcher),
                                         "type": "stdio", "allowed_origins": ["chrome-extension://" + extension_id + "/"]}, indent=2) + "\n").encode())
    return manifest_path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--extension-id", required=True)
    parser.add_argument("--app", required=True, help="Absolute path to the Catecho.app built with reader support")
    args = parser.parse_args()
    try:
        home = Path.home()
        result = install(args.extension_id, args.app, home / "Library/Application Support/Google/Chrome/NativeMessagingHosts",
                         home / "Library/Application Support/CatechoReader/native-host")
        print("Registered Read with Catecho for the specified Chrome extension.")
        print(result)
        print("Reload the extension in Chrome and choose Summarize this page.")
    except (ValueError, OSError) as error:
        parser.exit(1, str(error) + "\n")


if __name__ == "__main__":
    main()
