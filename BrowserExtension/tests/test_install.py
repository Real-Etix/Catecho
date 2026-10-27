import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("installer", Path(__file__).parents[1] / "install_native_host.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallTests(unittest.TestCase):
    def test_registers_only_requested_extension_and_app(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "Catecho Reader.app"
            executable = app / "Contents/MacOS/LittleRadio"
            executable.parent.mkdir(parents=True)
            executable.write_text("fixture")
            result = installer.install("a" * 32, app, root / "manifests", root / "support")
            manifest = json.loads(result.read_text())
            self.assertEqual(manifest["allowed_origins"], ["chrome-extension://" + "a" * 32 + "/"])
            launcher = Path(manifest["path"])
            self.assertIn(str(app), launcher.read_text())
            self.assertEqual(launcher.stat().st_mode & 0o777, 0o700)
            self.assertTrue((root / "support/native_host.py").is_file())
            self.assertTrue((root / "support/video_jobs.py").is_file())
            config = root / "support/browser.json"
            self.assertEqual(json.loads(config.read_text()), {"schemaVersion":1,"extensionID":"a"*32})
            self.assertEqual(config.stat().st_mode & 0o777, 0o600)

    def test_refuses_hardlinked_and_symlink_destinations(self):
        for kind in ["hardlink", "symlink", "directory"]:
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp); app = root / "Fixture.app"
                executable = app / "Contents/MacOS/LittleRadio"
                executable.parent.mkdir(parents=True); executable.write_text("fixture")
                support = root / "support"; support.mkdir(mode=0o700)
                target = root / "untouched"; target.write_text("original")
                destination = support / "browser.json"
                if kind == "hardlink":
                    import os
                    os.link(target,destination)
                elif kind == "symlink": destination.symlink_to(target)
                else: destination.mkdir()
                with self.assertRaises(ValueError):
                    installer.install("a"*32,app,root/"manifests",support)
                self.assertEqual(target.read_text(),"original")

    def test_bad_id_or_missing_app_leaves_no_registration(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for identifier in ["bad", "../" * 11, "z" * 32]:
                with self.assertRaises(ValueError):
                    installer.install(identifier, root / "Missing.app", root / "manifests", root / "support")
            self.assertFalse((root / "manifests").exists())
            with self.assertRaises(ValueError):
                installer.install("b" * 32, root / "Missing.app", root / "manifests", root / "support")


if __name__ == "__main__":
    unittest.main()
