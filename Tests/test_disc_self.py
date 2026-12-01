"""Offline regression tests for the disc importer; fixtures contain no game data."""
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import disc_self
from make_sample import build
from preflight import inspect_boot


class DiscImportTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / "source.bin"
        self.output = self.root / "Boot.elf"
        self.elf = build()

    def container(self, app_type=4):
        prefix = bytearray(512)
        struct.pack_into(">4sIHHIQQ", prefix, 0, b"SCE\0", 2, 1, 1, 32, len(prefix), len(self.elf))
        struct.pack_into(">6Q", prefix, 32, 3, 112, 144, 208, 512+0x2200, 320)
        struct.pack_into(">I", prefix, 124, app_type)
        prefix[144:320] = self.elf[:176]
        return prefix + self.elf

    def test_disc_header_and_unsupported_types(self):
        source = self.container()
        self.source.write_bytes(source)
        self.assertEqual(inspect_boot(self.source), ("SELF", len(self.elf)))
        self.source.write_bytes(self.container(8))
        with self.assertRaisesRegex(ValueError, "типа SELF"):
            inspect_boot(self.source)
        struct.pack_into(">Q", source, 56, len(source) + 1)
        self.source.write_bytes(source)
        with self.assertRaisesRegex(ValueError, "заголовок"):
            inspect_boot(self.source)

    def test_decrypt_in_private_copy(self):
        original = self.container()
        self.source.write_bytes(original)

        def execute(args, **kw):
            if "--decrypt" in args:
                self.assertIn("--allow-any-location", args)
                copy = args[-1]
                self.assertNotEqual(copy, self.source)
                self.assertEqual(copy.read_bytes(), original)
                self.assertEqual(Path(kw["env"]["HOME"]).parent, copy.parent)
                copy.with_suffix(".elf").write_bytes(self.elf)
            return subprocess.CompletedProcess(args, 0)

        with patch.object(disc_self, "prepare_archive", return_value=self.root / "fake.7z"), patch("subprocess.run", side_effect=execute):
            events = []
            disc_self.decrypt_disc(self.source, self.output, events.append)
        self.assertEqual(events, [disc_self.DECRYPT])
        self.assertEqual(self.output.read_bytes(), self.elf)
        self.assertEqual(self.source.read_bytes(), original)
        self.assertEqual(set(self.root.iterdir()), {self.source, self.output})

    def test_exit_zero_without_elf_fails(self):
        self.source.write_bytes(self.container())
        with patch.object(disc_self, "prepare_archive", return_value=self.root / "fake.7z"), patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)):
            with self.assertRaisesRegex(ValueError, "не смог"):
                disc_self.decrypt_disc(self.source, self.output, lambda _: None)
        self.assertFalse(self.output.exists())

    def test_cache_integrity_and_offline_reuse(self):
        content = b"official test archive"
        revision = ("test", "test.7z", hashlib.sha256(content).hexdigest())
        cache = self.root / "Library/Caches/PS3toApple/RPCS3/test.7z"
        def download(args, **kw):
            Path(args[-2]).write_bytes(content)
        with patch.dict(os.environ, HOME=str(self.root)), patch.object(disc_self, "RELEASES", {"current": revision, "sonoma": revision}):
            with patch("subprocess.run", side_effect=download) as fetch:
                disc_self.prepare_archive(self.root, lambda _: None)
                disc_self.prepare_archive(self.root, lambda _: None)
                self.assertEqual(fetch.call_count, 1)
                cache.write_bytes(b"damaged")
                disc_self.prepare_archive(self.root, lambda _: None)
                self.assertEqual(fetch.call_count, 2)
            cache.unlink()
            with patch("subprocess.run", side_effect=lambda args, **kw: Path(args[-2]).write_bytes(b"wrong")):
                with self.assertRaisesRegex(ValueError, "Контрольная сумма"):
                    disc_self.prepare_archive(self.root, lambda _: None)
            self.assertFalse(cache.exists())


if __name__ == "__main__":
    unittest.main()
