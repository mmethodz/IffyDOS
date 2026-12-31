"""Build an offline X64 IDE patch kit entirely from original IffyDOS inputs."""
import argparse
import binascii
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from build import ROOT, digest, locate
from gcr import tables
from patch_roms import KIT_VERSION, SPANS, recipe


def assemble_pair(work, cc65_bin=None, *, x64u=False):
    ca, ld = (locate(program, cc65_bin) for program in ("ca65", "ld65"))
    work.mkdir(parents=True, exist_ok=True)
    tables(work / "gcr_tables.inc")

    def assemble(name, source, defines=()):
        obj = work / (name + ".o")
        binary = work / (name + ".bin")
        args = [ca, str(ROOT / source), "-g", "-o", str(obj)]
        for directory in (work, ROOT/"src", ROOT/"src/kernal", ROOT/"src/drive/1541"):
            args.extend(["-I", str(directory)])
        for define in defines:
            args.extend(["-D", define])
        if x64u:
            args.extend(["-D", "X64U=1"])
        subprocess.run(args, check=True)
        subprocess.run([ld, "-C", str(ROOT/"build-config"/(name+".cfg")),
                        "-o", str(binary), "-Ln", str(work/(name+".lbl")), str(obj)], check=True)
        return binary.read_bytes()

    spans = assemble("patchentry", "src/patch/entry.s")
    peer = assemble("expansion", "src/drive/1541/main.s", ["STOCK_PATCH=1"])
    receiver = assemble("resident", "src/patch/resident.s")
    boot = assemble("bootfast" if x64u else "patchboot", "src/patch/boot.s",
                    [f"RESIDENT_CRC={binascii.crc_hqx(receiver, 0xffff)}"])
    sizes = (sum(n for _, n in SPANS), 0x3000, 0xf00, 0xfa if x64u else 0xc0)
    if tuple(map(len, (spans, peer, receiver, boot))) != sizes:
        raise ValueError("Assembled patch does not fit the C64 and 1541-II memory layout")
    bank = bytearray(b"\xff" * 0x4000)
    bank[:0x3000] = peer
    bank[0x3000:0x3f00] = receiver
    bank[0x3f00:0x3f00+len(boot)] = boot
    if x64u:
        # A standalone 16 KiB 1541-II ROM, mirrored at $8000 and $C000.
        bank[-6:] = b"\x00\x80" * 3
    return spans, bytes(bank)


def build_kit(output, work, cc65_bin=None):
    output.parent.mkdir(parents=True, exist_ok=True)
    spans, bank = assemble_pair(work, cc65_bin)
    members = {"kernal-spans.bin": spans, "1541ii-expansion.bin": bank}
    manifest = {"format": 1, "version": KIT_VERSION, "recipe": recipe(), "members": {
        name: digest(content) for name, content in members.items()}}
    members["patch.json"] = json.dumps(manifest, sort_keys=True).encode()
    members["__main__.py"] = (ROOT/"tools/patch_roms.py").read_text(encoding="utf-8").encode()
    for name in ("NOTICE.txt", "LICENSE"):
        members[name] = (ROOT/name).read_text(encoding="utf-8").encode()
    members["README.md"] = (ROOT/"PATCHING.md").read_text(encoding="utf-8").encode()
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        staged = Path(tmp)/"kit.pyz"
        with ZipFile(staged, "w") as archive:
            for name, data in sorted(members.items()):
                info = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                archive.writestr(info, data, compress_type=ZIP_DEFLATED, compresslevel=9)
        staged.replace(output)
    print(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc65-bin")
    parser.add_argument("--output", type=Path, default=ROOT/"dist"/f"iffydos-x64-patch-{KIT_VERSION}.pyz")
    parser.add_argument("--build-dir", type=Path, default=ROOT/"build/stock-patch")
    args = parser.parse_args()
    build_kit(args.output, args.build_dir, args.cc65_bin)
