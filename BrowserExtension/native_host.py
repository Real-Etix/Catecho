#!/usr/bin/env python3
"""One-shot browser-to-Catecho native messaging host. stdout is protocol only."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import stat
import select
import time
import struct
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit
import uuid
import unicodedata

MAX_MESSAGE_BYTES = 256 * 1024
MAX_TEXT_BYTES = 80_000
MAX_PENDING = 20
MAX_TRANSLATION_BYTES = 128 * 1024
MAX_TRANSLATION_TEXT_BYTES = 12_000


class NativeEOF(ValueError):
    pass


def read_exact(stream, size, deadline=None):
    parts = bytearray()
    while len(parts) < size:
        if deadline is not None:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([stream], [], [], remaining)[0]:
                raise ValueError("Browser session timed out.")
        chunk = stream.read(size - len(parts))
        if not chunk:
            raise NativeEOF("Incomplete browser message.")
        parts.extend(chunk)
    return bytes(parts)


def _read_frame(stream, maximum=MAX_MESSAGE_BYTES, deadline=None):
    size = struct.unpack("<I", read_exact(stream, 4, deadline))[0]
    if not 0 < size <= maximum:
        raise ValueError("Browser message exceeds 256 KiB. Select a smaller passage.")
    try:
        return json.loads(read_exact(stream, size, deadline).decode("utf-8")), size
    except (UnicodeError, json.JSONDecodeError) as exc:
        raise ValueError("Invalid browser message.") from exc


def read_message(stream, maximum=MAX_MESSAGE_BYTES, deadline=None):
    return _read_frame(stream, maximum, deadline)[0]


def write_message(stream, value):
    data = json.dumps(value, ensure_ascii=False).encode("utf-8")
    stream.write(struct.pack("<I", len(data)))
    stream.write(data)
    stream.flush()


def validate_capture(value):
    if not isinstance(value, dict) or "type" in value or type(value.get("schemaVersion")) is not int or value["schemaVersion"] != 1:
        raise ValueError("Unsupported capture schema.")
    if value.get("kind") not in ("selection", "page", "screen", "clipboard"):
        raise ValueError("Unsupported capture kind.")
    title, text = value.get("title"), value.get("text")
    if not isinstance(title, str) or not isinstance(text, str) or not text.strip():
        raise ValueError("No readable text. Select a passage and try again.")
    if len(text.encode("utf-8")) > MAX_TEXT_BYTES:
        raise ValueError("Text exceeds 80,000 UTF-8 bytes. Select a smaller passage.")
    source = value.get("sourceURL")
    if source is not None:
        if not isinstance(source, str) or any(c.isspace() for c in source):
            raise ValueError("Invalid source URL.")
        try:
            parsed = urlsplit(source)
            if parsed.scheme not in ("http", "https") or not parsed.hostname or parsed.username is not None or parsed.password is not None:
                raise ValueError("Invalid source URL.")
        except ValueError as exc:
            raise ValueError("Invalid source URL.") from exc
    clean = {key: value[key] for key in ("schemaVersion", "kind", "title", "text")}
    if source is not None:
        clean["sourceURL"] = source
    if len(json.dumps(clean, ensure_ascii=False).encode("utf-8")) > MAX_MESSAGE_BYTES:
        raise ValueError("Capture metadata is too large.")
    return clean


def validate_translation_request(value):
    if (not isinstance(value, dict) or value.get("type") != "translation-request"
            or type(value.get("schemaVersion")) is not int or value["schemaVersion"] != 1):
        raise ValueError("Unsupported translation request schema.")
    if len(json.dumps(value, ensure_ascii=False).encode("utf-8")) > MAX_TRANSLATION_BYTES:
        raise ValueError("Translation request exceeds 128 KiB. Select a smaller passage.")
    selection = value.get("selection")
    if not isinstance(selection, dict) or selection.get("kind") not in ("selection", "clipboard"):
        raise ValueError("Unsupported translation selection kind.")
    title, text = selection.get("title"), selection.get("text")
    if not isinstance(title, str) or not isinstance(text, str) or not text.strip() or "\0" in text or "\0" in title:
        raise ValueError("Select nonblank text without NUL characters.")
    if len(text.encode("utf-8")) > MAX_TRANSLATION_TEXT_BYTES:
        raise ValueError("The selection exceeds 12,000 UTF-8 bytes. Select a smaller passage.")
    if len(title.encode("utf-8")) > 512:
        raise ValueError("Translation title exceeds 512 UTF-8 bytes.")
    source = selection.get("sourceURL")
    if source is not None:
        if (not isinstance(source, str) or len(source.encode("utf-8")) > 4096
                or any(c.isspace() or unicodedata.category(c) in ("Cc", "Cf") for c in source)):
            raise ValueError("Invalid translation source URL.")
        try:
            parsed = urlsplit(source)
            if (parsed.scheme.lower() not in ("http", "https") or not parsed.hostname or "\\" in parsed.netloc
                    or parsed.username is not None or parsed.password is not None):
                raise ValueError("Invalid translation source URL.")
        except ValueError as exc:
            raise ValueError("Invalid translation source URL.") from exc
    clean = {"kind": selection["kind"], "title": title, "text": text.replace("\r\n", "\n").replace("\r", "\n")}
    if source is not None:
        clean["sourceURL"] = source
    return {"type": "translation-request", "schemaVersion": 1, "selection": clean}


def enqueue_capture(value, inbox):
    value = validate_capture(value)
    return _enqueue(value, inbox)


def _enqueue(value, inbox, prefix=""):
    inbox = Path(inbox)
    if inbox.is_symlink():
        raise ValueError("The Catecho inbox must be a private directory.")
    inbox.mkdir(parents=True, exist_ok=True, mode=0o700)
    info = inbox.stat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
        raise ValueError("The Catecho inbox is not owned by the current user.")
    inbox.chmod(0o700)
    # Keep this inode in place: unlinking a flock file could split contenders
    # across distinct locks. Refuse symlinks before changing modes or locking.
    lock_fd = os.open(inbox / ".queue.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        lock_info = os.fstat(lock_fd)
        if not stat.S_ISREG(lock_info.st_mode) or lock_info.st_uid != os.getuid() or lock_info.st_nlink != 1:
            raise ValueError("The Catecho queue lock must be a private regular file.")
        os.fchmod(lock_fd, 0o600)
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        if sum(1 for _ in inbox.glob("*.json")) >= MAX_PENDING:
            raise ValueError("Catecho's reading queue is full. Open Catecho and finish or cancel queued items.")
        data = json.dumps(value, ensure_ascii=False).encode("utf-8")
        fd, temporary = tempfile.mkstemp(prefix=".capture-", dir=inbox)
        destination = inbox / (prefix + str(uuid.uuid4()) + ".json")
        try:
            with os.fdopen(fd, "wb") as handle:
                os.fchmod(handle.fileno(), 0o600)
                handle.write(data)
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(temporary, destination)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return destination
    finally:
        os.close(lock_fd)


def handle_message(value, inbox, app, launcher):
    translating = isinstance(value, dict) and value.get("type") == "translation-request"
    destination = (_enqueue(validate_translation_request(value), inbox, "translation-")
                   if translating else enqueue_capture(value, inbox))
    try:
        launcher(["/usr/bin/open", "-a", str(app)])
    except Exception:
        destination.unlink(missing_ok=True)
        raise
    message = ("Sent to Catecho. Open its translation panel for translation and explanation." if translating
               else "Sent to Catecho. Open its reader panel for the summary.")
    return {"ok": True, "message": message}


def serve(source, output, jobs, inbox, app, launcher, clock=time.time, deadline=None):
    # A first video frame can carry a transcript-sized payload, but text captures
    # keep the old limit and one-shot behavior. Bound framing before allocation.
    from video_jobs import VideoJobSession, MAX_MESSAGE_BYTES as VIDEO_LIMIT
    try:
        value, frame_size = _read_frame(source, VIDEO_LIMIT, deadline)
        if isinstance(value, dict) and value.get("type") == "video-job":
            session = VideoJobSession(jobs, clock=clock)
            try:
                while True:
                    write_message(output, session.handle(value))
                    try:
                        value = read_message(source, VIDEO_LIMIT, deadline)
                    except NativeEOF:
                        break
                    except (ValueError, RecursionError):
                        write_message(output, {"ok": False, "operation": None, "error": "chrome_failed"})
                        break
            finally:
                session.close()
            return
        if frame_size > MAX_MESSAGE_BYTES:
            raise ValueError("Capture metadata is too large.")
        if isinstance(value, dict) and value.get("type") == "translation-request" and frame_size > MAX_TRANSLATION_BYTES:
            raise ValueError("Translation metadata is too large.")
        result = handle_message(value, inbox, app, launcher)
    except ValueError:
        result = {"ok": False, "error": "Invalid or oversized browser capture. Select a smaller passage and check setup."}
    except Exception:
        result = {"ok": False, "error": "Could not send this capture to Catecho. Check native-host setup and the app path."}
    write_message(output, result)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    # Chrome appends its origin; the installed native-host manifest restricts it.
    options, _ = parser.parse_known_args()
    app = Path(options.app)
    if not app.is_dir() or app.suffix != ".app":
        write_message(sys.stdout.buffer, {"ok": False, "error": "Catecho app was moved. Run the native-host installer again with its new path."})
        return
    support = Path.home() / "Library/Application Support/CatechoReader"
    serve(sys.stdin.buffer.raw, sys.stdout.buffer, support / "BrowserJobs", support / "inbox", app,
          lambda args: subprocess.run(args, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10),
          deadline=time.monotonic() + 185)


if __name__ == "__main__":
    main()
