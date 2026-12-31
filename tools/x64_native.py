"""Generate a self-contained X64 IDE project from the IffyDOS sources."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re

from build import ROOT
from expand_asm import expand, _code_comment
from gcr import tables


def sections(lines, prefix):
    """Translate a single ca65 unit. Keep each CPU's symbol space separate."""
    groups = defaultdict(list)
    segment = "definitions"
    scope = "unit"
    anon = 0
    names = set()
    bss = 0xcfd0
    align = iter((0x9800, 0x9f00))

    def anonymous(match):
        direction = match[1]
        index = anon + len(direction) if direction[0] == "+" else anon + 1 - len(direction)
        return f"anon_{index}"

    for line in lines:
        code, comment = _code_comment(line)
        code = code.strip()
        if code.startswith(".segment"):
            segment = code.split('"')[1]
            continue
        if code.startswith((".setcpu", ".assert", ".export", ".import", ".org")):
            continue
        if segment == "PROMPTVARS":
            if code.endswith(":"):
                names.add(code[:-1])
                groups["definitions"].append((f"{code[:-1]} = ${bss:04x}", comment))
            elif code.startswith(".res "):
                bss += int(code.split()[1])
                if bss > 0xcfe0:
                    raise ValueError("PROMPTVARS exceeds the bootstrap scratch area")
            elif code:
                raise ValueError(f"Unknown PROMPTVARS declaration {code}")
            continue
        if code.startswith(".align"):
            code = f".fill ${next(align):04x}-*, $ff"
        if code.startswith((".lobytes", ".hibytes")):
            op = "<" if code.startswith(".lo") else ">"
            code = ".byte " + ", ".join(op+s.strip() for s in code.split(None, 1)[1].split(","))
        if code.startswith(".byte") and '"' in code:
            comment = "; " + code + " " + comment
        # Keep PETSCII data independent of the editor's string encoding.
        code = re.sub(r"'[^']'|\"[^\"]*\"",
                      lambda m: ", ".join(f"${ord(c):02x}" for c in m[0][1:-1]), code)
        label = re.match(r"(\w+):", code)
        if label and not label[1].startswith("__exp_"):
            scope = label[1]
        code = re.sub(r"@(\w+)", lambda m: f"{scope}_local_{m[1]}", code)
        if code.startswith(":"):
            anon += 1
            code = f"anon_{anon}" + code
        code = re.sub(r":(\++|-+)", anonymous, code)
        if match := re.match(r"(\w+)\s*[:=]", code):
            names.add(match[1])
        if prefix == "boot" and code in ("cmp #<RESIDENT_CRC", "cmp #>RESIDENT_CRC"):
            # Give the packer the operand locations so edited code can move.
            byte = "low" if "<" in code else "high"
            groups[segment].append((f"crc_{byte}:", ""))
            names.add(f"crc_{byte}")
        groups[segment].append((code, comment))

    def emit(code, comment):
        code = re.sub(r"(?<![\w$])\w+", lambda m: f"{prefix}_{m[0]}" if m[0] in names else m[0], code)
        if code and not (code.endswith(":") or "=" in code):
            code = "    " + code
        return (code + ("  " if code and comment else "") + comment).rstrip()

    return {key: [emit(*line) for line in group] for key, group in groups.items()}


def sources(work):
    """Translate the two drive mappings, sharing the resident and drive core."""
    work.mkdir(parents=True, exist_ok=True)
    tables(work / "gcr_tables.inc")
    dirs = [work, ROOT/"src", ROOT/"src/kernal", ROOT/"src/drive/1541"]

    def unit(prefix, path, **defines):
        return sections(expand(ROOT/"src"/path, dirs, defines), prefix)

    def layout(mirrored):
        model = {"X64U": 1} if mirrored else {}
        drive = unit("drive", "drive/1541/main.s", STOCK_PATCH=1, **model)
        boot = unit("boot", "patch/boot.s", RESIDENT_CRC=0, **model)
        kernal = unit("kernal", "patch/entry.s", **model)
        core = drive.pop("definitions")
        code = drive.pop("CODE")
        split = code.index("drive_closing_channel:")
        core.extend([".org $8000", *code[:split]])
        out = ["; Copyright Siteledger Solutions, 2026",
               "; Assemble at execution addresses. Build the packing target to export.",
               "RESIDENT_CRC = 0"]
        for group in (boot, kernal):
            out.extend(group.pop("definitions", []))

        def section(start, end, name, lines):
            out.extend(["", "; " + name, f".org ${start:04x}", *lines, f"    .fill ${end:04x}-*, $00"])

        if mirrored:
            host = unit("host", "patch/resident.s", **model)
            out.extend(["__TAPE_LOAD__ = $ce00", "__TAPE_RUN__ = $033c",
                        "__TAPE_SIZE__ = installer_end - $033c", *host.pop("definitions", [])])
            section(0x033c, 0x03fc, "C64 installer", [*host.pop("TAPE"), "installer_end:"])
        else:
            # The expanded drive uses this address for its first bootstrap.
            # Its packing target reads the common installer from the other map.
            section(0x033c, 0x03fc, "Stock DOS bootstrap", boot.pop("CODE"))
        out.extend(["", '; 1541-II firmware', '.include "drive.asm"', *code[split:],
                    *drive.pop("VECTORS", []), "    .fill $b000-*, $ff"])
        if mirrored:
            section(0xc000, 0xce00, "C64 resident", host.pop("CODE"))
            section(0xcec0, 0xcf00, "Greeting", host.pop("BOOTDATA"))
            section(0xcf00, 0xcffa, "C64 bootstrap", boot.pop("CODE"))
            if host:
                raise ValueError("Unmapped resident section")
        else:
            out.append(".org $cffa")
        out.append("    .word boot_crc_low+1, boot_crc_high+1")
        section(0xe429, 0xe430, "KERNAL cold start", kernal.pop("COLD"))
        section(0xe473, 0xe4ac, "KERNAL title", kernal.pop("TITLE"))
        section(0xe4b7, 0xe4d3, "KERNAL activation", kernal.pop("ENTRY"))
        if any((drive, boot, kernal)):
            raise ValueError("Unmapped firmware section")
        return out, core

    main, core = layout(True)
    vice, second_core = layout(False)
    if core != second_core:
        raise ValueError("The two drive cores differ before the boot protocol")
    return {path: "\n".join(lines) + "\n" for path, lines in
            (("main.asm", main), ("vice.asm", vice), ("drive.asm", core))}


def portable_project(work, folder=ROOT/"x64"):
    """Bundle this source-only project for earlier X64 command-line builders."""
    catalog = json.loads((folder/"IffyDOS.x64proj").read_text(encoding="utf-8"))
    project = catalog["web64Metadata"]
    project["files"] = []
    for item in catalog["files"]:
        text = (folder/item["storagePath"]).read_text(encoding="utf-8")
        if item["fileId"] == catalog["rootFileId"]:
            project["main"]["source"] = text
        else:
            project["files"].append({"kind": "source", "name": item["name"],
                                     "path": item["path"], "source": text})
    work.mkdir(parents=True, exist_ok=True)
    path = work/"IffyDOS.web64proj"
    path.write_text(json.dumps(project, indent=2) + "\n", encoding="utf-8")
    return path


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-dir", type=Path, default=ROOT/"build/x64ide")
    parser.add_argument("--translate", action="store_true", help="translate source units into the build directory for comparison")
    args = parser.parse_args()
    if args.translate:
        for name, source in sources(args.build_dir).items():
            (args.build_dir/name).write_text(source, encoding="utf-8")
    else:
        print(portable_project(args.build_dir))
