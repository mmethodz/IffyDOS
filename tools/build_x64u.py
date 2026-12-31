"""Build a private X64U runtime/data folder from local C64 ROMs."""
import argparse
from pathlib import Path
from subprocess import CalledProcessError
import tempfile

from build import ROOT
from build_patches import assemble_pair
from ide_export import build_ide_project, read_ide_prg
from patch_roms import ROM_PATHS, apply_kernal, validated_rom


def build_x64u(roms, output, work, cc65_bin=None, *, ide_prg=None, ide_project=None,
               builder="x64-build"):
    roms = roms.resolve(strict=True)
    output = output.resolve()
    if output.is_relative_to(roms) or work.resolve().is_relative_to(roms):
        raise ValueError("Choose build and output directories outside the stock ROM tree")
    images = {key: validated_rom(key, roms/name) for key, name in ROM_PATHS.items()
              if key != "DosName1541ii"}
    if ide_prg is not None:
        spans, drive = read_ide_prg(ide_prg)
    elif ide_project is not None:
        spans, drive = build_ide_project(ide_project, builder)
    else:
        spans, drive = assemble_pair(work, cc65_bin, x64u=True)
    images["KernalName"] = apply_kernal(images["KernalName"], spans)
    images["DosName1541ii"] = drive
    if output.exists():
        if all((output/ROM_PATHS[key]).is_file() and (output/ROM_PATHS[key]).read_bytes() == data
               for key, data in images.items()):
            return output
        raise ValueError("Output already exists with different contents. Choose a new directory")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        staged = Path(tmp)/"data"
        for key, data in images.items():
            path = staged/ROM_PATHS[key]
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)
        staged.rename(output)
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roms", type=Path, required=True, help="stock root containing C64/")
    parser.add_argument("--output", type=Path, required=True, help="new portable runtime/data folder")
    parser.add_argument("--build-dir", type=Path, default=ROOT/"build/x64u")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--cc65-bin")
    source.add_argument("--ide-prg", type=Path, help="use the exported IffyDOS PRG from X64 IDE")
    source.add_argument("--ide-project", type=Path, help="build the saved IffyDOS target with x64-build")
    parser.add_argument("--x64-build", default="x64-build", help="X64 command-line builder executable")
    args = parser.parse_args()
    try:
        print(build_x64u(args.roms, args.output, args.build_dir, args.cc65_bin,
                         ide_prg=args.ide_prg, ide_project=args.ide_project, builder=args.x64_build))
    except (OSError, ValueError, CalledProcessError) as exc:
        parser.exit(1, f"IffyDOS: {exc}\n")
