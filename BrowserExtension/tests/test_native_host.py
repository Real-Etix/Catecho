import importlib.util
import io
import json
import os
import subprocess
import sys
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

    def test_concurrent_summary_translation_admission_is_bounded(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            inbox.mkdir(mode=0o700)
            for i in range(host.MAX_PENDING - 1):
                (inbox / f"{i}.json").write_text("{}")
            # Delay publication after admission so unlocked hosts reliably overlap.
            script = """
import importlib.util, sys, time
spec = importlib.util.spec_from_file_location('host', sys.argv[1])
host = importlib.util.module_from_spec(spec); spec.loader.exec_module(host)
original = host.tempfile.mkstemp
def slow(*args, **kwargs):
    time.sleep(0.3)
    return original(*args, **kwargs)
host.tempfile.mkstemp = slow
try:
    value = {'schemaVersion':1,'kind':'page','title':'Fixture','text':'Synthetic'}
    if sys.argv[3] == '1':
        value = {'type':'translation-request','schemaVersion':1,'selection':{'kind':'selection','title':'Fixture','text':'Synthetic'}}
    host.handle_message(value, sys.argv[2], '/tmp/Fixture.app', lambda args: None)
except ValueError:
    sys.exit(2)
"""
            workers = [subprocess.Popen([sys.executable, "-c", script, str(MODULE), str(inbox), str(i % 2)]) for i in range(4)]
            statuses = [worker.wait(timeout=10) for worker in workers]
            self.assertEqual(statuses.count(0), 1)
            self.assertEqual(statuses.count(2), 3)
            self.assertEqual(len(list(inbox.glob("*.json"))), host.MAX_PENDING)

    def test_symlink_lock_is_rejected_without_touching_target(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            inbox.mkdir(mode=0o700)
            target = Path(tmp) / "target"
            target.write_text("untouched")
            target.chmod(0o644)
            (inbox / ".queue.lock").symlink_to(target)
            with self.assertRaises((ValueError, OSError)):
                host.enqueue_capture(capture(), inbox)
            self.assertEqual(target.read_text(), "untouched")
            self.assertEqual(target.stat().st_mode & 0o777, 0o644)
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


class TranslationHostTests(unittest.TestCase):
    def test_typed_envelope_is_never_accepted_as_legacy_capture(self):
        with self.assertRaises(ValueError):
            host.validate_capture({**capture(), "type": "translation-request", "selection": {"kind": "selection", "title": "Fixture", "text": "Only these words"}})

    def request(self, **changes):
        return {"type": "translation-request", "schemaVersion": 1, "selection": {
            "kind": "selection", "title": "Fixture", "text": "  Text\r\n    code\r\n", "sourceURL": "https://example.test/a", **changes}}

    def test_clean_exact_envelope_preserves_selection(self):
        value = self.request(extra="discard")
        value["extra"] = "discard"
        clean = host.validate_translation_request(value)
        self.assertEqual(set(clean), {"type", "schemaVersion", "selection"})
        self.assertEqual(set(clean["selection"]), {"kind", "title", "text", "sourceURL"})
        self.assertEqual(clean["selection"]["text"], "  Text\n    code\n")
        self.assertEqual(host.validate_translation_request(self.request(text="中" * 4000))["selection"]["text"], "中" * 4000)
        self.assertEqual(host.validate_translation_request(self.request(title="", sourceURL=None))["selection"]["title"], "")
        self.assertEqual(host.validate_translation_request(self.request(title="x" * 512, sourceURL="HTTPS://example.test/" + "x" * (4096 - 21)))["selection"]["title"], "x" * 512)

    def test_rejects_invalid_translation_and_legacy_type_confusion(self):
        for changes in [{"text": " "}, {"text": "中" * 4001}, {"text": "x\0"}, {"title": "x\0"},
                        {"title": "x" * 513}, {"sourceURL": "https://example.test/" + "x" * 4096},
                        {"sourceURL": "https://user:p@example.test"}, {"sourceURL": "https://example.test/\t"},
                        {"sourceURL": "file:///private/test"}, {"sourceURL": "https://example.test\\private"}, {"kind": "page"}, {"text": "\r\n" * 6000 + "x"}]:
            with self.subTest(changes=list(changes)), self.assertRaises(ValueError):
                host.validate_translation_request(self.request(**changes))
        for changes in [{"type": "unknown"}, {"schemaVersion": 2}, {"schemaVersion": True}, {"selection": None}]:
            with self.assertRaises(ValueError):
                host.validate_translation_request({**self.request(), **changes})
        with self.assertRaises(ValueError):
            host.validate_capture({**capture(), "type": "translation-request", "selection": self.request()["selection"]})

    def test_translation_publication_prefix_private_atomic_and_response(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            original = host.os.replace
            publications = []
            def replace(source, destination):
                self.assertEqual(list(inbox.glob("*.json")), [])
                self.assertEqual(Path(source).stat().st_mode & 0o777, 0o600)
                publications.append(destination)
                original(source, destination)
            host.os.replace = replace
            try:
                response = host.handle_message(self.request(), inbox, Path("/tmp/Fixture.app"), lambda args: None)
            finally:
                host.os.replace = original
            self.assertIn("translation", response["message"])
            self.assertEqual(len(publications), 1)
            self.assertTrue(publications[0].name.startswith("translation-"))
            self.assertEqual(json.loads(publications[0].read_text()), host.validate_translation_request(self.request()))
            self.assertEqual(inbox.stat().st_mode & 0o777, 0o700)
            self.assertEqual([p.name for p in inbox.iterdir() if p.name.startswith(".capture-")], [])
            # Both lanes share one queue bound.
            for i in range(host.MAX_PENDING - 1):
                host.enqueue_capture(capture(), inbox)
            with self.assertRaises(ValueError):
                host.handle_message(self.request(), inbox, Path("/tmp/Fixture.app"), lambda args: None)

    def test_unknown_envelopes_oversized_frames_and_launch_failure_publish_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "inbox"
            for value in [{**self.request(), "type": "unknown"}, {**self.request(), "schemaVersion": 9}]:
                with self.assertRaises(ValueError):
                    host.handle_message(value, inbox, Path("/tmp/Fixture.app"), lambda args: None)
            def fail(args):
                raise OSError("fail")
            with self.assertRaises(OSError):
                host.handle_message(self.request(), inbox, Path("/tmp/Fixture.app"), fail)
            self.assertEqual(list(inbox.glob("*.json")), [])
            sys.path.insert(0, str(MODULE.parent))
            try:
                value = {**self.request(), "ignored": "x" * (128 * 1024)}
                frame, output = io.BytesIO(), io.BytesIO()
                host.write_message(frame, value)
                frame.seek(0)
                host.serve(frame, output, Path(tmp) / "jobs", inbox, Path("/tmp/Fixture.app"), lambda args: None)
                output.seek(0)
                self.assertFalse(host.read_message(output)["ok"])
                self.assertEqual(list(inbox.glob("*.json")), [])
            finally:
                sys.path.pop(0)


if __name__ == "__main__":
    unittest.main()
