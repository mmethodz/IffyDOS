"""Assemble original firmware, build the test disk and create the offline bundle."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile

from disk import fixtures, fixture_payload, make_disk
from font import charset
from gcr import tables as gcr_tables
from keymaps import PROFILES, write_include

ROOT = Path(__file__).resolve().parents[1]
VERSION = "0.2.0-dev"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def locate(name, directory):
    choices = ([directory] if directory else
               [os.environ.get("CC65_BIN"), str(ROOT/".work/cc65/bin"), None])
    for place in choices:
        if place is None and directory:
            continue
        path = shutil.which(name, path=place) if place else shutil.which(name)
        if path:
            return path
    raise SystemExit(f"Cannot find {name}. Set CC65_BIN or pass --cc65-bin.")


def build(directory, output, build_dir, profile_drive=False):
    ca, ld = [locate(n, directory) for n in ("ca65","ld65")]
    output.mkdir(parents=True, exist_ok=True)
    build_dir.mkdir(parents=True, exist_ok=True)
    artifacts = []
    members = {}
    keyboards = []

    def store(name, data, role, model, slot=None):
        members[name] = data
        (output/name).write_bytes(data)
        item = dict(id=name.split(".")[0], role=role, model=model, path=name,
                    byteLength=len(data), sha256=digest(data))
        if slot:
            item.update(format="raw", resource=slot)
        artifacts.append(item)
        return item["id"]

    def assemble(kind, source, tag, includes=()):
        dest = build_dir/tag
        dest.mkdir(exist_ok=True)
        args = [ca, str(ROOT/source), "-g", "-o", str(dest/"image.o")]
        if profile_drive and kind in ("drive","kernal"):
            args.extend(["-D","DRIVE_PROFILE=1"])
        for inc in (ROOT/"src", *includes):
            args.extend(["-I",str(inc)])
        subprocess.run(args, check=True)
        subprocess.run([ld, "-C", str(ROOT/"build-config"/f"{kind}.cfg"),
                        "-o", str(dest/"image.bin"), "-Ln", str(dest/"symbols.lbl"),
                        "-m", str(dest/"link.map"), str(dest/"image.o")], check=True)
        return (dest/"image.bin").read_bytes()

    host = ROOT/"src/kernal"
    for profile, (aliases, letters) in PROFILES.items():
        dest = build_dir/profile
        dest.mkdir(exist_ok=True)
        write_include(profile, dest/"keyboard.inc")
        data = assemble("kernal", "src/kernal/main.s", profile, (dest,host))
        if len(data) != 8192 or data[0x1f81] != 0x4c:
            raise ValueError("invalid KERNAL image")
        kernal = store(f"iffydos-kernal-{profile}.rom",data,"c64-kernal","C64","KernalName")
        font = charset(profile)
        if len(font) != 4096:
            raise ValueError("invalid character generator")
        chargen = store(f"iffydos-chargen-{profile}.rom",font,"c64-chargen","C64","ChargenName")
        keyboards.append(dict(keyboardLayoutId=profile, locales=aliases,
                              kernal=kernal, chargen=chargen, nationalLetters=letters))
    drive_dir = build_dir/"1541"
    drive_dir.mkdir(exist_ok=True)
    gcr_tables(drive_dir/"gcr_tables.inc")
    drive = assemble("drive", "src/drive/1541/main.s","1541",(ROOT/"src/drive/1541", drive_dir))
    if len(drive) != 16384:
        raise ValueError("invalid drive image")
    store("iffydos-1541.rom",drive,"drive-dos","1541","DosName1541")
    wedge = assemble("wedge", "src/wedge/main.s","wedge",(host,))
    store("iffydos-wedge.prg",wedge,"dos-utility","C64")
    boot = assemble("boot","src/wedge/boot.s","boot")
    store("iffydos-boot.prg",boot,"basic-launcher","C64")
    bench = assemble("bench", "tests/bench.s","bench")
    store("iffydos-test.d64",fixtures(wedge,bench,boot),"test-media","1541")
    medium = make_disk([(b"BENCH177", b"\x00\x10"+fixture_payload(44956)), (b"BENCH",bench)],
                       title=b"IFFY BENCHMARK", interleave=10)
    store("iffydos-benchmark.d64",medium,"benchmark-media","1541")
    inputs = []
    for group in ("src","build-config","tools"):
        for path in sorted((ROOT/group).rglob("*")):
            if path.is_file() and path.suffix in (".s",".inc",".cfg",".py"):
                inputs.append((path.relative_to(ROOT).as_posix(),digest(path.read_bytes().replace(b"\r\n",b"\n"))))
    inputs.append(("tests/bench.s",digest((ROOT/"tests/bench.s").read_bytes().replace(b"\r\n",b"\n"))))
    source_id = digest(json.dumps(inputs, separators=(",",":")).encode())
    versions = {Path(tool).stem:subprocess.run([tool,"--version"], capture_output=True,
                 text=True,check=True).stderr.strip() for tool in (ca,ld)}
    manifest = dict(schemaVersion=1, project="IffyDOS", version=VERSION,
                    sourceDigest=source_id, tools=versions, releaseStatus="development",
                    licenseStatus="owner decision pending", hardwareQualified=False,
                    artifacts=artifacts, keyboardProfiles=keyboards, defaultKeyboardLayoutId="standard",
                    driveModel=1541, trueDriveEmulation=True, trapDevice8=False,
                    activation="explicit-session-only")
    if profile_drive:
        manifest.update(releaseStatus="diagnostic",instrumentation="1541 VIA stage counters")
    notice=(ROOT/"NOTICE.txt").read_text(encoding="utf-8").encode("utf-8")
    members["NOTICE.txt"]=notice
    (output/"NOTICE.txt").write_bytes(notice)
    manifest["cleanRoomNotice"]={"path":"NOTICE.txt","sha256":digest(notice)}
    guide=(ROOT/"USAGE.md").read_text(encoding="utf-8").encode("utf-8")
    members["USAGE.md"]=guide
    (output/"USAGE.md").write_bytes(guide)
    manifest["quickStart"]={"path":"USAGE.md","sha256":digest(guide)}
    manifest["preset"]={
        "optIn":True, "machine":"C64", "unit":8,
        "driveRom":"iffydos-1541", "kernalFrom":"keyboardProfiles[].kernal",
        "chargenFrom":"keyboardProfiles[].chargen",
        "viceResources":{"Drive8Type":1541,"Drive8TrueEmulation":1,"TrapDevice8":0},
        "testedDriveSlots":[{"Drive8Type":1541,"resource":"DosName1541"},
                            {"Drive8Type":1542,"resource":"DosName1541ii"}],
        "hardwareQualified":False
    }
    members["manifest.json"]=(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n").encode()
    (output/"manifest.json").write_bytes(members["manifest.json"])
    suffix="-drive-profile" if profile_drive else ""
    archive = output/f"iffydos-{VERSION}{suffix}.zip"
    with zipfile.ZipFile(archive,"w") as bundle:
        for name,data in sorted(members.items()):
            entry=zipfile.ZipInfo(name,(1980,1,1,0,0,0))
            entry.create_system=3
            entry.external_attr=0o100644 << 16
            bundle.writestr(entry,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    print(f"{archive} ({len(artifacts)} artifacts)")


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc65-bin")
    parser.add_argument("--profile-drive",action="store_true",help="build diagnostic ROMs with 1541 stage counters")
    parser.add_argument("--output",type=Path)
    parser.add_argument("--build-dir",type=Path)
    options=parser.parse_args()
    output=options.output or ROOT/(".work/drive-profile" if options.profile_drive else "dist")
    build_dir=options.build_dir or ROOT/(".work/profile-build" if options.profile_drive else "build")
    build(options.cc65_bin,output.resolve(),build_dir.resolve(),options.profile_drive)
