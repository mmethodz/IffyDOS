"""Check the development ZIP without extracting or installing anything."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

from keymaps import PROFILES

# SHA-256 of the publisher's plain text, with LF line endings.
POLYFORM_SHA256="ffcca38841adb694b6f380647e15f17c446a4d1656fed51a1e2041d064c94cc8"
IFFYDOS_LICENSE_SHA256="70ea18687bf80cbf5614d81c2ee3c5a13fe05248df0e302918f03750a75f166d"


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
        documents={"quickStart":"USAGE.md","cleanRoomNotice":"NOTICE.txt"}
        legacy=(manifest["version"] in ("0.1.0-dev","0.2.0-dev") and
                manifest.get("licenseStatus")=="owner decision pending")
        if legacy:
            if "license" in manifest:
                raise ValueError("unexpected license in a historical unlicensed bundle")
        else:
            license_info=manifest.get("license",{})
            issued=("PolyForm-Noncommercial-1.0.0", POLYFORM_SHA256) if manifest["version"]=="0.2.0-dev.1" else (
                "LicenseRef-IffyDOS-Noncommercial-1.0", IFFYDOS_LICENSE_SHA256)
            if (not isinstance(license_info,dict) or manifest.get("licenseStatus")!="licensed" or
                (license_info.get("spdxId"),license_info.get("sha256"))!=issued):
                raise ValueError("invalid license metadata for this release")
            documents["license"]="LICENSE"
        if set(names)!=set(expected)|{"manifest.json"}|set(documents.values()):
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
        for key,path in documents.items():
            item=manifest[key]
            if item["path"]!=path or hashlib.sha256(archive.read(path)).hexdigest()!=item["sha256"]:
                raise ValueError(f"invalid document {path}")
        return manifest


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    manifest=verify(parser.parse_args().archive)
    print(f"Verified {len(manifest['artifacts'])} artifacts, regional pairs and bundled documents.")
