"""Validate the checked-in X64 IDE project, exported patches and benchmark."""
import binascii
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
from benchmark_disk import benchmark_disk
from ide_export import build_ide_project, read_ide_prg
from x64_native import portable_project, sections


class IdeBuild(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_scoped_labels_and_literals(self):
        source = ['.segment "CODE"', 'one:', 'bne @done', '__exp_3_loop:', ':',
                  'bne :-', '@done:', 'bne :+', 'two:', 'bne @done', ':', '@done:',
                  '.byte "@done;:", 0']
        code = "\n".join(sections(source, "host")["CODE"])
        self.assertIn("bne host_one_local_done", code)
        self.assertIn("host_one_local_done:", code)
        self.assertIn("bne host_two_local_done", code)
        self.assertIn("bne host_anon_1", code)
        self.assertIn("bne host_anon_2", code)
        self.assertIn(".byte $40, $64, $6f, $6e, $65, $3b, $3a, 0", code)

    def test_project_assembles_source_and_passes_body(self):
        project = json.loads(portable_project(self.root).read_text(encoding="utf-8"))
        first, second, drive, vice, bench = project["build"]["targets"]
        self.assertEqual(first["assemblyDialect"], "web64-native")
        self.assertEqual(second["assemblyDialect"], "kick5")
        self.assertEqual(project["build"]["activeTargetId"], second["id"])
        self.assertEqual(second["dependencies"], [
            {"targetId": first["id"], "path": "payload.bin", "representation": "body"}])
        self.assertEqual(vice["dependencies"], second["dependencies"] + [
            {"targetId": drive["id"], "path": "vice.bin", "representation": "body"}])
        self.assertEqual(bench["id"], "Benchmark")
        files = {f["path"]: f["source"] for f in project["files"]}
        asm = project["main"]["source"]
        self.assertIn("drive_reset:", files["drive.asm"])
        for unit in (asm, files["vice.asm"]):
            self.assertIn('.include "drive.asm"', unit)
        self.assertIn("host_start_pair:", asm)
        self.assertIn(".word boot_crc_low+1, boot_crc_high+1", asm)
        self.assertNotIn(".incbin", asm)
        self.assertIn('LoadBinary("payload.bin")', files["packer.asm"])

    def test_read_export_and_reject_wrong_or_damaged_input(self):
        path = self.root/"iffydos.prg"
        spans = bytes(range(92))
        bank = bytearray(16384)
        bank[-6:] = b"\x00\x80" * 3
        bank[0x3f00:0x3f06] = b"M-R\x00\xbf\xfa"
        lo, hi = binascii.crc_hqx(bank[0x3000:0x3f00], 0xffff).to_bytes(2, "little")
        bank[0x3fc0:0x3fcc] = bytes([0xa5,0xfb,0xc9,lo,0xd0,17,0xa5,0xfc,0xc9,hi,0xd0,11])
        header = bytes.fromhex("01080b080a009e32303631000000604946465901")
        good = header + spans + bank
        path.write_bytes(good)
        self.assertEqual(read_ide_prg(path), (spans, bank))
        with self.assertRaisesRegex(ValueError, "VICE"):
            read_ide_prg(path, vice=True)
        for damaged in (good[2:], good[:-1], good + b"\0"):
            path.write_bytes(damaged)
            with self.assertRaisesRegex(ValueError, "size"):
                read_ide_prg(path)
        for pos, error in [(0, "header"), (19, "header"), (-1, "vectors"),
                           (-256, "bootstrap"), (-512, "CRC"), (-61, "CRC")]:
            with self.subTest(pos=pos):
                modified = bytearray(good)
                modified[pos] ^= 1
                path.write_bytes(modified)
                with self.assertRaisesRegex(ValueError, error):
                    read_ide_prg(path)

    @unittest.skipUnless(os.environ.get("X64_BUILD"), "Set X64_BUILD to the x64-build executable")
    def test_build_matches_qualified_images_and_recomputes_crc_after_edit(self):
        project = Path(shutil.copytree(ROOT/"x64", self.root/"x64"))/"IffyDOS.x64proj"
        cli = os.environ["X64_BUILD"]
        spans, drive = build_ide_project(project, cli)
        self.assertEqual(hashlib.sha256(spans + drive).hexdigest(),
                         "3364549305fb283902d53c16c993453fe1ad497eb09516f1a4e31ff2280cd977")
        vspans, vdrive = build_ide_project(project, cli, vice=True)
        self.assertEqual(hashlib.sha256(vspans + vdrive).hexdigest(),
                         "1b4bf9ae5b1ea8e4575fba4791204f17d355fda320cbae41693497dd9df2cce0")
        subprocess.run([cli, project, "--target", "Benchmark", "--output", self.root], check=True)
        disk = benchmark_disk((self.root/"benchmark.prg").read_bytes())
        self.assertEqual(hashlib.sha256(disk).hexdigest(),
                         "af44b08ed78412586ca513b8208d015d50c55e443179f77ad2d380388dccd9a1")
        # An edit to the greeting must force a new resident CRC in the bootstrap.
        main = project.with_name("main.asm")
        source = main.read_text(encoding="utf-8")
        changed = source.replace("$20, $49, $46, $46, $59, $44, $4f, $53",
                                 "$20, $58, $46, $46, $59, $44, $4f, $53", 1)
        main.write_text(changed, encoding="utf-8")
        edited_spans, edited = build_ide_project(project, cli)
        self.assertEqual(edited_spans, spans)
        self.assertIn(b"XFFYDOS", edited[0x3ec0:0x3f00])
        self.assertNotEqual(drive[0x3f00:], edited[0x3f00:])
