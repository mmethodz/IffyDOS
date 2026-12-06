"""Check the development ZIP without extracting or installing anything."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

from keymaps import PROFILES


def verify(filename):
    with zipfile.ZipFile(filename) as archive:
        names=archive.namelist()
        if len(set(names))!=len(names) or any(Path(n).name!=n or "/" in n or "\\" in n for n in names):
            raise ValueError("archive contains duplicate or nested member names")
        manifest=json.loads(archive.read("manifest.json"))
        if (manifest["schemaVersion"],manifest["project"])!=(1,"IffyDOS"):
            raise ValueError("unsupported manifest")
        expected={}
        for profile in PROFILES:
            expected[f"iffydos-kernal-{profile}.rom"]=("c64-kernal","C64",8192,"KernalName")
            expected[f"iffydos-chargen-{profile}.rom"]=("c64-chargen","C64",4096,"ChargenName")
        expected["iffydos-1541.rom"]=("drive-dos","1541",16384,"DosName1541")
        expected["iffydos-boot.prg"]=("basic-launcher","C64",None,None)
        expected["iffydos-wedge.prg"]=("dos-utility","C64",None,None)
        expected["iffydos-test.d64"]=("test-media","1541",174848,None)
        expected["iffydos-benchmark.d64"]=("benchmark-media","1541",174848,None)
        if set(names)!=set(expected)|{"manifest.json","NOTICE.txt","USAGE.md"}:
            raise ValueError("unexpected archive members")
        artifacts=manifest["artifacts"]
        if len(artifacts)!=len(expected) or {a["path"] for a in artifacts}!=set(expected):
            raise ValueError("artifact inventory mismatch")
        for a in artifacts:
            name=a["path"]
            data=archive.read(name)
            role,model,length,resource=expected[name]
            if ((a["id"],a["role"],a["model"],a.get("resource"))!=(Path(name).stem,role,model,resource)
                    or length is not None and len(data)!=length
                    or a["byteLength"]!=len(data) or a["sha256"]!=hashlib.sha256(data).hexdigest()):
                raise ValueError(f"invalid artifact {name}")
        profiles={p["keyboardLayoutId"]:p for p in manifest["keyboardProfiles"]}
        if len(manifest["keyboardProfiles"])!=len(PROFILES) or profiles.keys()!=PROFILES.keys():
            raise ValueError("keyboard profile inventory mismatch")
        for profile,data in profiles.items():
            if (data["locales"]!=list(PROFILES[profile][0]) or data["kernal"]!="iffydos-kernal-"+profile or
                    data["chargen"]!="iffydos-chargen-"+profile):
                raise ValueError(f"keyboard pair mismatch for {profile}")
        for key,path in (("quickStart","USAGE.md"),("cleanRoomNotice","NOTICE.txt")):
            item=manifest[key]
            if item["path"]!=path or hashlib.sha256(archive.read(path)).hexdigest()!=item["sha256"]:
                raise ValueError(f"invalid document {path}")
        return manifest


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    manifest=verify(parser.parse_args().archive)
    print(f"Verified {len(manifest['artifacts'])} artifacts, regional pairs, guide and notice.")
