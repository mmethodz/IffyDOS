"""Select stock ROMs or apply the IffyDOS expansion locally for X64 IDE's VICE."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import tempfile
from zipfile import BadZipFile, ZipFile

KIT_VERSION = "0.3.0-dev"
ROM_PATHS = {
    "KernalName": "C64/kernal-901227-03.bin", "BasicName": "C64/basic-901226-01.bin",
    "ChargenName": "C64/chargen-901225-01.bin", "DosName1541ii": "DRIVES/dos1541ii-251968-03.bin",
}
BASES = {
    "KernalName": "83c60d47047d7beab8e5b7bf6f67f80daa088b7a6a27de0d7e016f6484042721",
    "DosName1541ii": "326c289c38753323d7e8167897447cf61ef35189d82eb8d75210ece949adda7c",
}
# Revision-3 sign-on call, title and spare area. Keep stock VIC-II colors.
SPANS = ((0x429, 7), (0x473, 57), (0x4b7, 28))
SIZES = {"KernalName": 8192, "BasicName": 8192, "ChargenName": 4096, "DosName1541ii": 16384}
ROM_FLAGS = {"KernalName": "-kernal", "BasicName": "-basic", "ChargenName": "-chargen",
             "DosName1541ii": "-dos1541II"}
DRIVE_SETTINGS = {"Drive8Type": 1542, "Drive8TrueEmulation": 1, "TrapDevice8": 0,
                  "Drive8RAM8000": 0, "Drive8RAMA000": 0}
KIT_MEMBERS = {"__main__.py", "patch.json", "kernal-spans.bin", "1541ii-expansion.bin",
               "README.md", "LICENSE", "NOTICE.txt"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def recipe():
    return {
        "inputs": {key: {"path": name, "bytes": SIZES[key],
                         **({"sha256": BASES[key]} if key in BASES else {})}
                   for key, name in ROM_PATHS.items()},
        "outputs": {
            "KernalName": {"operation": "overlay", "payload": "kernal-spans.bin",
                           "spans": [{"offset": offset, "length": size} for offset, size in SPANS]},
            "DosName1541ii": {"operation": "prepend", "payload": "1541ii-expansion.bin"},
            "BasicName": {"operation": "reuse"}, "ChargenName": {"operation": "reuse"},
        },
        "resources": DRIVE_SETTINGS, "startupArguments": [],
    }


def selection(mode, resources):
    args = [value for key, flag in ROM_FLAGS.items() for value in (flag, resources[key])]
    if mode == "enable":
        args += ["-drive8type", "1542", "-drive8truedrive", "+trapdevice8",
                 "+drive8ram8000", "+drive8rama000"]
    return {"mode": mode, "resources": resources, "viceArguments": args}


def payloads(kit):
    with ZipFile(kit) as archive:
        if sorted(archive.namelist()) != sorted(KIT_MEMBERS):
            raise ValueError("Unexpected patch kit contents")
        if archive.getinfo("patch.json").file_size > 32768:
            raise ValueError("Invalid patch manifest size")
        manifest = json.loads(archive.read("patch.json"))
        if (not isinstance(manifest, dict) or manifest.get("format") != 1
                or manifest.get("version") != KIT_VERSION or manifest.get("recipe") != recipe()
                or not isinstance(manifest.get("members"), dict)):
            raise ValueError("Unsupported IffyDOS patch kit")
        parts = []
        for name, length in (("kernal-spans.bin", sum(n for _, n in SPANS)),
                             ("1541ii-expansion.bin", 16384)):
            if archive.getinfo(name).file_size != length:
                raise ValueError(f"Damaged patch payload: {name}")
            data = archive.read(name)
            if sha(data) != manifest["members"].get(name):
                raise ValueError(f"Damaged patch payload: {name}")
            parts.append(data)
    return parts


def apply_kernal(base, spans):
    if len(spans) != sum(n for _, n in SPANS):
        raise ValueError("Invalid KERNAL patch length")
    kernal = bytearray(base)
    cursor = 0
    for start, count in SPANS:
        kernal[start:start+count] = spans[cursor:cursor+count]
        cursor += count
    return bytes(kernal)


def validated_rom(key, path):
    if path.stat().st_size != SIZES[key]:
        raise ValueError(f"Unsupported {key} image size: {path.name}")
    data = path.read_bytes()
    if key in BASES and sha(data) != BASES[key]:
        raise ValueError(f"Unsupported {key} SHA-256 for {path.name}; check the stock ROM revision")
    return data


def select_roms(mode, data_dir, cache=None, kit=None, overrides=None):
    if mode not in ("enable", "standard"):
        raise ValueError("Select enable or standard")
    data_dir = Path(data_dir).resolve(strict=True)
    overrides = overrides or {}
    paths = {key: Path(overrides.get(key) or data_dir/name).resolve(strict=True)
             for key, name in ROM_PATHS.items()}
    resources = {key: str(path) for key, path in paths.items()}
    if mode == "standard":
        return selection(mode, resources)
    if cache is None or kit is None:
        raise ValueError("Enabling IffyDOS requires a local cache and a patch kit")
    cache = Path(cache).resolve()
    if cache.is_relative_to(data_dir):
        raise ValueError("Choose a user cache outside the installed ROM directories")
    base = {key: validated_rom(key, path) for key, path in paths.items()}
    spans, bank = payloads(kit)
    images = {"iffydos-kernal.bin": apply_kernal(base["KernalName"], spans),
              "iffydos-1541ii.bin": bank + base["DosName1541ii"]}
    hashes = {name: sha(data) for name, data in images.items()}
    # Keep paths short enough for the Windows VICE ROM loader. Validate both
    # full SHA-256 values when opening the set, including on a cache hit.
    set_id = sha("".join(hashes.values()).encode())[:32]
    target = cache / ("iffydos-" + set_id)
    cache.mkdir(parents=True, exist_ok=True)
    if not target.exists():
        with tempfile.TemporaryDirectory(prefix=".iffydos-", dir=cache) as tmp:
            staged = Path(tmp)/"set"
            staged.mkdir()
            for name, content in images.items():
                (staged/name).write_bytes(content)
            try:
                staged.rename(target)
            except OSError:
                if not target.is_dir():
                    raise
    for name, expected in hashes.items():
        path = target/name
        if (target.resolve() != target or path.is_symlink() or not path.is_file()
                or path.stat().st_size != len(images[name]) or sha(path.read_bytes()) != expected):
            raise ValueError(f"Invalid cached ROM set: {path}. Select a fresh cache directory")
    resources.update(KernalName=str(target/"iffydos-kernal.bin"), DosName1541ii=str(target/"iffydos-1541ii.bin"),
                     **DRIVE_SETTINGS)
    result = selection(mode, resources)
    result.update(patchVersion=KIT_VERSION, sha256=hashes)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("enable", "standard"))
    parser.add_argument("--vice-data", required=True, type=Path, help="directory containing C64/ and DRIVES/")
    parser.add_argument("--cache", type=Path, help="per-user output directory, required for enable")
    parser.add_argument("--kit", type=Path, help="patch .pyz when invoking the source script")
    for option in ("kernal", "basic", "chargen", "drive"):
        parser.add_argument("--"+option, type=Path, help="currently selected local ROM")
    args = parser.parse_args()
    kit = args.kit or Path(sys.argv[0])
    try:
        result = select_roms(args.mode, args.vice_data, args.cache, kit, {
            "KernalName": args.kernal, "BasicName": args.basic, "ChargenName": args.chargen, "DosName1541ii": args.drive})
    except (OSError, ValueError, KeyError, BadZipFile) as exc:
        parser.exit(1, f"IffyDOS: {exc}\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
