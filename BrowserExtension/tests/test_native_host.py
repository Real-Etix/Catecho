import importlib.util
import io
import json
import os
from pathlib import Path
import struct
import tempfile
import unittest

MODULE = Path(__file__).parents[1] / "native_host.py"
spec = importlib.util.spec_from_file_location("native_host", MODULE)
host = importlib.util.module_from_spec(spec)
spec.loader.exec_module(host)


def capture(**changes):
    return {"schemaVersion": 1, "kind": "page", "title": "Fixture", "text": "A source paragraph.",
            "sourceURL": "https://example.com/article", **changes}


class HostTests(unittest.TestCase):
    def test_round_trip_unicode(self):
        value = capture(text="中文内容。\n\nAnother paragraph.")
        stream = io.BytesIO()
        host.write_message(stream, value)
        stream.seek(0)
        self.assertEqual(host.read_message(stream), value)

    def test_frame_limit_before_payload_read(self):
        stream = io.BytesIO(struct.pack("<I", host.MAX_MESSAGE_BYTES + 1))
        with self.assertRaises(ValueError):
            host.read_message(stream)
        self.assertEqual(stream.tell(), 4)

    def test_truncated_invalid_and_missing_frames(self):
        for frame in [b"", b"\x01\x00", struct.pack("<I", 12) + b"{}", struct.pack("<I", 2) + b"!!"]:
            with self.assertRaises(ValueError):
                host.read_message(io.BytesIO(frame))

    def test_rejects_bad_capture(self):
        for changes in [{"schemaVersion": 2}, {"schemaVersion": True}, {"kind": "command"}, {"text": "  "},
                        {"text": "中" * 26667}, {"sourceURL": "javascript:alert(1)"},
                        {"sourceURL": "https://user:pass@example.com/"}, {"sourceURL": "https://exa mple.com"},
                        {"text": ["bad"]}]:
            with self.subTest(changes=list(changes)):
                with self.assertRaises(ValueError):
                    host.validate_capture(capture(**changes))

    def test_queues_private_json_and_launches_without_shell(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            calls = []
            answer = host.handle_message(capture(), inbox, Path("/Applications/Example App.app"), lambda args: calls.append(args))
            self.assertTrue(answer["ok"])
            files = list(inbox.glob("*.json"))
            self.assertEqual(len(files), 1)
            self.assertEqual(json.loads(files[0].read_text()), capture())
            self.assertEqual(files[0].stat().st_mode & 0o777, 0o600)
            self.assertEqual(inbox.stat().st_mode & 0o777, 0o700)
            self.assertEqual(calls, [["/usr/bin/open", "-a", "/Applications/Example App.app"]])

    def test_failed_launch_removes_pending_capture(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            def fail(_):
                raise OSError("launch failed")
            with self.assertRaises(OSError):
                host.handle_message(capture(), inbox, Path("/tmp/app.app"), fail)
            self.assertEqual(list(inbox.glob("*.json")), [])

    def test_symlink_inbox_and_full_queue_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "actual"
            target.mkdir(mode=0o700)
            link = Path(tmp) / "inbox"
            link.symlink_to(target, target_is_directory=True)
            with self.assertRaises(ValueError):
                host.enqueue_capture(capture(), link)
            for i in range(host.MAX_PENDING):
                (target / f"{i}.json").write_text("{}")
            with self.assertRaises(ValueError):
                host.enqueue_capture(capture(), target)


if __name__ == "__main__":
    unittest.main()
