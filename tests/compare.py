"""Measure the 177-block LOAD on three independent, fresh native sessions per configuration."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import statistics
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[1]
CONFIGURATIONS=(("stock","stock","dtb"),("iffy","iffy","dtb"),("iffy","iffy","dtbfast"))


def compare(vice,data,repeats):
    manifest_path=ROOT/"dist/manifest.json"
    initial_manifest=manifest_path.read_bytes()
    def measure(case):
        cmd=[sys.executable,str(ROOT/"tests/native.py"),str(vice),str(data),*case,"--ntsc","--model","1542"]
        result=subprocess.run(cmd,capture_output=True,text=True,timeout=245)
        if result.returncode:
            raise RuntimeError(result.stdout+result.stderr)
        return json.loads(result.stdout.strip())
    rows=[]
    for _ in range(repeats):
        with ThreadPoolExecutor(max_workers=3) as pool:
            rows.extend(pool.map(measure,CONFIGURATIONS))
    summary=[]
    for host,drive,case in CONFIGURATIONS:
        samples=[row["cycles"] for row in rows if (row["host"],row["drive"],row["case"])==(host,drive,case)]
        seconds=statistics.median(samples)/1022730
        summary.append(dict(host=host,drive=drive,mode=case,cycles=samples,medianSeconds=round(seconds,3),
                            bytesPerSecond=round(44956/seconds,1)))
    if manifest_path.read_bytes()!=initial_manifest:
        raise RuntimeError("The benchmark inputs changed during measurement")
    manifest=json.loads(initial_manifest)
    return dict(test="177-block KERNAL LOAD",payloadBytes=44956,driveModel="1541-II",
                clockHz=1022730,videoStandard="NTSC",runtimeSHA256=sha256(vice.read_bytes()).hexdigest(),
                inputs={a["id"]:a["sha256"] for a in manifest["artifacts"] if a["id"] in
                        ("iffydos-kernal-standard","iffydos-1541","iffydos-benchmark")},
                summary=summary,runs=rows)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("vice",type=Path)
    p.add_argument("data",type=Path)
    p.add_argument("--repeats",type=int,default=3)
    p.add_argument("--output",type=Path)
    a=p.parse_args()
    if a.repeats<1:
        p.error("--repeats must be at least one")
    results=compare(a.vice.resolve(),a.data.resolve(),a.repeats)
    record=json.dumps(results,indent=2)+"\n"
    if a.output:
        a.output.parent.mkdir(exist_ok=True,parents=True)
        a.output.write_text(record,encoding="utf-8")
    print(json.dumps(results["summary"],indent=2))
