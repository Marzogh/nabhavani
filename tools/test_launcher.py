"""Offline tests for the accepted native DLL and launch-source protection."""

import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import test_mpv as launcher


class LauncherTests(unittest.TestCase):
    def test_accepted_cached_dll_requires_no_network(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            dll = root / 'verification/native-libraries' / launcher.RELEASE / 'libmpv-2.dll'
            dll.parent.mkdir(parents=True)
            dll.write_bytes(b'test fixture')
            digest = hashlib.sha256(b'test fixture').hexdigest()
            with patch.object(launcher, 'ROOT', root), \
                    patch.object(launcher, 'ACCEPTED_DLL_SHA', digest), \
                    patch.object(launcher.urllib.request, 'urlopen') as network:
                self.assertEqual(launcher.prepare_library(), dll)
                network.assert_not_called()

    def test_unverified_download_is_rejected(self):
        from io import BytesIO
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with patch.object(launcher, 'ROOT', root), \
                    patch.object(launcher.urllib.request, 'urlopen', return_value=BytesIO(b'invalid archive')):
                with self.assertRaisesRegex(RuntimeError, 'SHA-256'):
                    launcher.prepare_library()
                self.assertFalse(list(root.rglob('*.partial')))
                self.assertFalse(list(root.rglob('*.dll')))

    def test_launcher_does_not_edit_source(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'lib/main.dart'
            source.parent.mkdir()
            source.write_text('void main() {}', encoding='utf-8')
            with patch.object(launcher, 'ROOT', root):
                with self.assertRaises(RuntimeError):
                    launcher.verify_library_selection()
            self.assertEqual(source.read_text(encoding='utf-8'), 'void main() {}')
