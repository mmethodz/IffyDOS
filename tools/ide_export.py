"""Validate exported IffyDOS targets and separate their KERNAL and drive data."""
import binascii
from pathlib import Path
import re
import subprocess
import tempfile

from patch_roms import SPANS


# $0801, BASIC line 10 SYS 2061, end of BASIC, RTS, package signature.
IDE_HEADER = bytes.fromhex("01 08 0b 08 0a 00 9e 32 30 36 31 00 00 00 60") + b"IFFY"


def read_ide_prg(path, *, vice=False):
    """Unwrap only the packing target's PRG, never a generic C64 program."""
    header = IDE_HEADER + (b"\x02" if vice else b"\x01")
    target = "VICE" if vice else "IffyDOS"
    split = len(header) + sum(n for _, n in SPANS)
    if path.stat().st_size != split + 0x4000:
        raise ValueError(f"Wrong PRG size. Export the {target} target in X64 IDE")
    data = path.read_bytes()
    if not data.startswith(header):
        raise ValueError(f"Wrong header. Export the {target} target in X64 IDE")
    spans, drive = data[len(header):split], data[split:]
    stage_size = 0xc0 if vice else 0xfa
    tail = b"\xff" * 64 if vice else b"\x00\x80" * 3
    stage = drive[0x3f00:0x3f00+stage_size]
    if not drive.endswith(tail) or not stage.startswith(b"M-R\x00\xbf" + bytes([stage_size])):
        raise ValueError("Invalid 1541-II vectors or bootstrap")
    # Verify both CMP operands emitted by the packing target, independently of
    # the assembly-time CRC calculation and the addresses of the instructions.
    crc = binascii.crc_hqx(drive[0x3000:0x3f00], 0xffff)
    # The VICE bootstrap keeps its CRC in cassette RAM, the mirrored one in zero page.
    pattern = (rb"\xad.\x03\xc9(.)\xd0.\xad.\x03\xc9(.)\xd0.\x4c\x00\xc0" if vice
               else rb"\xa5\xfb\xc9(.)\xd0.\xa5\xfc\xc9(.)\xd0")
    check = re.search(pattern, stage, re.DOTALL)
    if not check or check[1] + check[2] != crc.to_bytes(2, "little"):
        raise ValueError("Resident CRC does not match the bootstrap")
    return spans, drive


def build_ide_project(project, builder, *, vice=False):
    """Run the saved project's packing target and consume only this run's output."""
    target = "VICE" if vice else "IffyDOS"
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run([builder, project.resolve(strict=True), "--target", target,
                        "--output", tmp], check=True)
        return read_ide_prg(Path(tmp)/f"{target.lower()}.prg", vice=vice)
