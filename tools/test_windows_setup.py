"""Offline tests for SDK selection, discovery, integrity and setup decisions.

Run with python -m unittest discover -s tools -p test_windows_setup.py.
Windows-specific commands are substituted in orchestration tests. These
checks do not establish that winget or Visual Studio works on Windows.
"""

import hashlib
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import zipfile

import windows_setup as setup


class SetupTests(unittest.TestCase):
    def test_symlink_probe_creates_and_removes_link(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.assertIsNone(setup.probe_directory_symlinks(root))
            self.assertEqual(list(root.iterdir()), [])

    def test_symlink_check_only_does_not_open_settings(self):
        record = {}
        arguments = SimpleNamespace(check_only=True, yes=True)
        with patch.object(setup, "probe_directory_symlinks", return_value="permission denied"), \
             patch.object(setup.os, "startfile", create=True) as launch:
            with self.assertRaises(setup.SetupError):
                setup.ensure_symlink_support(arguments, record, Path("project"))
            launch.assert_not_called()
        self.assertEqual(record["symlinkCheck"]["status"], "blocked")

    def test_symlink_support_rechecked_after_settings(self):
        record = {}
        arguments = SimpleNamespace(check_only=False, yes=True)
        with patch.object(setup, "probe_directory_symlinks", side_effect=["permission denied", None]) as probe, \
             patch.object(setup.os, "startfile", create=True) as launch, \
             patch("builtins.input", return_value=""):
            setup.ensure_symlink_support(arguments, record, Path("project"))
            self.assertEqual(probe.call_count, 2)
            launch.assert_called_once_with("ms-settings:developers")
        self.assertEqual(record["symlinkCheck"]["status"], "passed")

    def test_symlink_support_still_blocked_after_settings(self):
        record = {}
        arguments = SimpleNamespace(check_only=False, yes=True)
        with patch.object(setup, "probe_directory_symlinks", return_value="permission denied"), \
             patch.object(setup.os, "startfile", create=True), \
             patch("builtins.input", return_value=""):
            with self.assertRaises(setup.SetupError):
                setup.ensure_symlink_support(arguments, record, Path("project"))
        self.assertEqual(record["symlinkCheck"]["status"], "blocked")

    def test_stable_release_selection(self):
        manifest = {"current_release": {"stable": "current"}, "releases": [
            {"hash": "old", "channel": "stable", "dart_sdk_arch": "x64"},
            {"hash": "current", "channel": "stable", "dart_sdk_arch": "arm64"},
            {"hash": "current", "channel": "stable", "dart_sdk_arch": "x64"},
        ]}
        self.assertEqual(setup.choose_release(manifest, "x64")["dart_sdk_arch"], "x64")
        with self.assertRaises(setup.SetupError):
            setup.choose_release(manifest, "x86")

    def test_explicit_sdk_discovery(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(setup.SetupError):
                setup.find_flutter(root, root)
            (root / "bin").mkdir()
            for name in ("flutter.bat", "dart.bat"):
                (root / "bin" / name).touch()
            self.assertEqual(setup.find_flutter(root, root), root)

    def test_doctor_ignores_mobile_errors(self):
        self.assertTrue(setup.doctor_visual_studio_ok("[!] Android toolchain\n[√] Visual Studio - develop Windows apps (Visual Studio 2022)"))
        self.assertFalse(setup.doctor_visual_studio_ok("[!] Visual Studio - develop Windows apps"))
        self.assertFalse(setup.doctor_visual_studio_ok("[✓] Flutter"))

    def test_checksum(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "source.zip"
            source.write_bytes(b"fixture")
            destination = root / "target.zip"
            setup.download_archive(source.as_uri(), destination, hashlib.sha256(b"fixture").hexdigest())
            self.assertEqual(destination.read_bytes(), b"fixture")
            with self.assertRaises(setup.SetupError):
                setup.download_archive(source.as_uri(), destination, "0" * 64)

    def test_archive_traversal_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "bad.zip"
            with zipfile.ZipFile(archive, "w") as bundle:
                bundle.writestr("flutter/../escape.txt", "unsafe")
            with self.assertRaises(setup.SetupError):
                setup.extract_sdk(archive, root)
            self.assertFalse((root / "escape.txt").exists())

    def test_check_only_blocks_installation(self):
        with self.assertRaises(setup.SetupError):
            setup.require_approval("Missing prerequisite", SimpleNamespace(check_only=True, yes=True))

    def test_missing_sdk_is_installed_then_verified(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "flutter"
            arguments = SimpleNamespace(install_root=root, flutter_sdk=None, persist_path=False, check_only=False, yes=True)
            record = {}
            calls = []
            def run(name, command):
                calls.append(name)
                return {"exitCode": 0, "log": name}
            with patch.object(setup.platform, "system", return_value="Windows"), \
                 patch.object(setup, "ensure_symlink_support"), \
                 patch.object(setup, "refresh_path"), patch.object(setup, "ensure_git"), \
                 patch.object(setup, "prepend_path"), patch.object(setup, "find_flutter", return_value=None), \
                 patch.object(setup, "install_flutter", return_value={"version": "test"}) as install, \
                 patch.object(setup, "ensure_visual_studio") as visual_studio:
                setup.prepare_windows(arguments, run, lambda result: "", record)
            # The installer receives a canonical path, even through a symlink.
            install.assert_called_once_with(root.resolve())
            self.assertEqual(calls, ["flutter-version", "dart-version"])
            visual_studio.assert_called_once()
            self.assertEqual(record["downloadedSdk"]["version"], "test")

    def test_visual_studio_is_rechecked_after_install(self):
        calls = []
        arguments = SimpleNamespace(check_only=False, yes=True)
        def run(name, command):
            calls.append(name)
            return {"exitCode": 0, "log": name}
        def read_log(result):
            if result["log"] == "flutter-doctor-after":
                return "[✓] Visual Studio - develop Windows apps"
            return "[!] Visual Studio - develop Windows apps"
        with patch.object(setup, "installed_visual_studio", return_value=(Path("installer"), None)), \
             patch.object(setup, "winget_command", return_value="winget"), patch.object(setup, "refresh_path"):
            setup.ensure_visual_studio(arguments, "flutter", run, read_log)
        self.assertEqual(calls, ["flutter-doctor-before", "install-visual-studio", "flutter-doctor-after"])


if __name__ == "__main__":
    unittest.main()
