import concurrent.futures
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import patch_roms as roms
import build_x64u


class PatchTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.data = self.root/"VICE data"
        self.cache = self.root/"user cache"
        self.originals = {}
        self.paths = {}
        for index, (key, name) in enumerate(roms.ROM_PATHS.items()):
            path = self.data/name
            path.parent.mkdir(parents=True, exist_ok=True)
            self.originals[key] = bytes([index+1]) * roms.SIZES[key]
            path.write_bytes(self.originals[key])
            self.paths[key] = path
        # Unit fixtures are synthetic. The native test exercises the real allowlist.
        fingerprints = {key: roms.sha(self.originals[key]) for key in roms.BASES}
        override = patch.dict(roms.BASES, fingerprints)
        override.start()
        self.addCleanup(override.stop)
        self.kit = self.root/"fixture.pyz"
        self.spans = bytes(range(sum(n for _, n in roms.SPANS)))
        self.bank = bytes(range(256))*64
        self.write_kit()

    def write_kit(self, corrupt=False):
        parts = {"kernal-spans.bin": self.spans, "1541ii-expansion.bin": self.bank}
        manifest = {"format": 1, "version": roms.KIT_VERSION, "recipe": roms.recipe(),
                    "members": {key: roms.sha(data) for key, data in parts.items()}}
        if corrupt:
            parts["kernal-spans.bin"] = self.spans[::-1]
        with ZipFile(self.kit, "w") as archive:
            archive.writestr("patch.json", json.dumps(manifest))
            for name, data in parts.items():
                archive.writestr(name, data)
            for name in roms.KIT_MEMBERS - {"patch.json", *parts}:
                archive.writestr(name, b"fixture")

    def enable(self):
        return roms.select_roms("enable", self.data, self.cache, self.kit)

    def test_native_x64u_uses_private_copies_and_needs_no_drive_base(self):
        destination = self.root/"portable/runtime/data"
        self.paths["DosName1541ii"].unlink()
        with patch.object(build_x64u, "assemble_pair", return_value=(self.spans, self.bank)) as assemble:
            for _ in range(2):
                result = build_x64u.build_x64u(self.data, destination, self.cache)
                self.assertEqual(result, destination)
                assemble.assert_called_with(self.cache, None, x64u=True)
        actual = {key: (result/name).read_bytes() for key, name in roms.ROM_PATHS.items()}
        self.assertEqual(actual["DosName1541ii"], self.bank)
        self.assertEqual(actual["KernalName"],
                         roms.apply_kernal(self.originals["KernalName"], self.spans))
        for key in ("BasicName", "ChargenName"):
            self.assertEqual(actual[key], self.originals[key])
        for key in ("KernalName", "BasicName", "ChargenName"):
            self.assertEqual(self.paths[key].read_bytes(), self.originals[key])

    def test_native_x64u_refuses_in_place_and_unrecognized_inputs(self):
        with self.assertRaisesRegex(ValueError, "outside"):
            build_x64u.build_x64u(self.data, self.data, self.cache)
        with self.assertRaisesRegex(ValueError, "outside"):
            build_x64u.build_x64u(self.data, self.cache, self.data/"work")
        with patch.object(build_x64u, "assemble_pair", return_value=(self.spans, self.bank)):
            other = self.root/"existing"
            other.mkdir()
            with self.assertRaisesRegex(ValueError, "already exists"):
                build_x64u.build_x64u(self.data, other, self.cache)
            self.assertFalse(any(other.iterdir()))
        self.paths["KernalName"].write_bytes(b"X"*8192)
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            build_x64u.build_x64u(self.data, self.cache, self.root/"work")
        self.assertFalse(self.cache.exists())

    def test_enable_preserves_originals_and_patches_only_the_declared_spans(self):
        choice = self.enable()
        active = choice["resources"]
        expected = bytearray(self.originals["KernalName"])
        pos = 0
        for offset, size in roms.SPANS:
            expected[offset:offset+size] = self.spans[pos:pos+size]
            pos += size
        self.assertEqual(Path(active["KernalName"]).read_bytes(), expected)
        self.assertEqual(Path(active["DosName1541ii"]).read_bytes(), self.bank+self.originals["DosName1541ii"])
        self.assertEqual(active["Drive8Type"], 1542)
        self.assertEqual(active["Drive8TrueEmulation"], 1)
        for key in ("BasicName", "ChargenName"):
            self.assertEqual(Path(active[key]), self.paths[key])
        for key, path in self.paths.items():
            self.assertEqual(path.read_bytes(), self.originals[key])
        self.assertNotIn("-keybuf", choice["viceArguments"])

    def test_unchecked_needs_no_cache_or_kit_and_selects_originals_after_enable(self):
        stock = roms.select_roms("standard", self.data)
        self.assertFalse(self.cache.exists())
        self.enable()
        self.assertEqual(stock, roms.select_roms("standard", self.data))
        self.assertEqual(stock["resources"], {k: str(v) for k,v in self.paths.items()})
        self.assertNotIn("-keybuf", stock["viceArguments"])

    def test_custom_character_rom_is_used_in_place(self):
        custom = self.root/"my-chargen.rom"
        custom.write_bytes(bytes(range(256))*16)
        result = roms.select_roms("enable", self.data, self.cache, self.kit, {"ChargenName": custom})
        self.assertEqual(result["resources"]["ChargenName"], str(custom))

    def test_unknown_bases_and_bad_payloads_write_nothing(self):
        for key in roms.BASES:
            path = self.paths[key]
            path.write_bytes(b"X"*roms.SIZES[key])
            with self.assertRaisesRegex(ValueError, "Unsupported.*SHA-256"):
                self.enable()
            self.assertFalse(self.cache.exists())
            path.write_bytes(self.originals[key])
        self.write_kit(corrupt=True)
        with self.assertRaisesRegex(ValueError, "Damaged"):
            self.enable()
        self.assertFalse(self.cache.exists())
        self.write_kit()
        with ZipFile(self.kit, "a") as archive:
            archive.writestr("unrequested.rom", b"fixture")
        with self.assertRaisesRegex(ValueError, "Unexpected patch kit contents"):
            self.enable()

    def test_cache_is_atomic_reusable_and_separate_from_installation(self):
        with self.assertRaisesRegex(ValueError, "outside"):
            roms.select_roms("enable", self.data, self.data/"cache", self.kit)
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            selections = list(pool.map(lambda _: self.enable(), range(12)))
        self.assertTrue(all(result == selections[0] for result in selections))
        self.assertEqual(len(list(self.cache.iterdir())), 1)
        target = Path(selections[0]["resources"]["KernalName"])
        stamp = target.stat().st_mtime_ns
        self.enable()
        self.assertEqual(target.stat().st_mtime_ns, stamp)
        target.write_bytes(b"damaged")
        with self.assertRaisesRegex(ValueError, "Invalid cached"):
            self.enable()

    def test_interrupted_pair_can_be_retried(self):
        write = Path.write_bytes
        def fail_second(path, data):
            if path.name == "iffydos-1541ii.bin":
                raise OSError("simulated full disk")
            return write(path, data)
        with patch.object(Path, "write_bytes", fail_second):
            with self.assertRaisesRegex(OSError, "full disk"):
                self.enable()
        self.assertEqual(list(self.cache.iterdir()), [])
        self.assertTrue(Path(self.enable()["resources"]["DosName1541ii"]).is_file())
