"""Run without downloads, a real model, or microphone permission."""
import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import model_files as model


class ModelFilesTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        cache = Path(tmp.name)
        self.root = cache / model.MODEL
        self.root.mkdir()
        self.bundle = cache / "bundle"
        self.bundle.mkdir()
        for name in [*model.WEIGHTS.values(), "en.phone"]:
            (self.root / name).write_bytes(name.encode())
        self.expected = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                         for p in self.root.iterdir()}
        for change in (patch.object(model, 'CACHE', cache),
                       patch('urllib.request.urlopen', side_effect=AssertionError("network"))):
            change.start()
            self.addCleanup(change.stop)

    def test_empty_cache_files_are_rejected(self):
        for path in self.root.iterdir():
            path.write_bytes(b'')
        with self.assertRaises(ValueError):
            model.model_dir()

    def test_unchanged_size_is_not_a_checksum(self):
        with patch.object(model, 'DIGESTS', self.expected):
            self.assertEqual(model.model_dir(), self.root)
            (self.root / 'en.phone').write_bytes(b'corrupt!')
            with self.assertRaises(ValueError):
                model.model_dir()

    def test_only_expected_files_are_bundled(self):
        (self.root / 'unrelated.onnx').write_bytes(b'not for distribution')
        with patch.object(model, 'DIGESTS', self.expected):
            model.bundle_model(self.bundle)
        self.assertEqual({p.name for p in self.bundle.iterdir()}, set(self.expected))
        for p in self.bundle.iterdir():
            self.assertEqual(p.read_bytes(), p.name.encode())

    def test_cached_symlink_is_rejected(self):
        path = self.root / 'en.phone'
        outside = path.rename(self.root.parent / 'copy')
        path.symlink_to(outside)
        with patch.object(model, 'DIGESTS', self.expected), self.assertRaises(ValueError):
            model.model_dir()

    def test_bundle_is_checked_after_copy(self):
        def replace_one(source, target):
            Path(target).write_bytes(b'different')
        with patch.object(model, 'DIGESTS', self.expected), \
                patch('shutil.copyfile', side_effect=replace_one), self.assertRaises(ValueError):
            model.bundle_model(self.bundle)
