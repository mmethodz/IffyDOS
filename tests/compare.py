"""Time the same 177-block KERNAL LOAD in fresh X64 IDE native sessions."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import statistics
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[1]
CONFIGURATIONS=(("stock","stock","dtb"),("iffy","iffy","dtb"),
                ("iffy","iffy","dtbvisible"),("iffy","iffy","dtbfast"))
CLOCK=1022730
PAYLOAD=44956
MEDIA_HASH="af44b08ed78412586ca513b8208d015d50c55e443179f77ad2d380388dccd9a1"


def compare(vice,data,repeats,paired_repeats,limit):
    dist=ROOT/"dist"
    manifest_bytes=(dist/"manifest.json").read_bytes()
    manifest=json.loads(manifest_bytes)
    inputs={a["id"]:a for a in manifest["artifacts"] if a["id"] in
            ("iffydos-kernal-standard","iffydos-1541","iffydos-benchmark")}
    def check_inputs():
        for item in inputs.values():
            if sha256((dist/item["path"]).read_bytes()).hexdigest()!=item["sha256"]:
                raise RuntimeError(f"Benchmark input changed: {item['path']}")
        if inputs["iffydos-benchmark"]["sha256"]!=MEDIA_HASH:
            raise RuntimeError("The original comparison disk has changed")
    check_inputs()
    def measure(case):
        cmd=[sys.executable,str(ROOT/"tests/native.py"),str(vice),str(data),*case,"--ntsc","--model","1542"]
        result=subprocess.run(cmd,capture_output=True,text=True,timeout=245)
        if result.returncode:
            raise RuntimeError(result.stdout+result.stderr)
        return json.loads(result.stdout.strip())
    jobs=list(CONFIGURATIONS)*repeats+[CONFIGURATIONS[-1]]*(paired_repeats-repeats)
    with ThreadPoolExecutor(max_workers=3) as pool:
        rows=list(pool.map(measure,jobs))
    summary=[]
    for host,drive,case in CONFIGURATIONS:
        samples=[row["cycles"] for row in rows if (row["host"],row["drive"],row["case"])==(host,drive,case)]
        seconds=statistics.median(samples)/CLOCK
        summary.append(dict(host=host,drive=drive,mode=case,cycles=samples,medianSeconds=round(seconds,4),
                            minSeconds=round(min(samples)/CLOCK,4),maxSeconds=round(max(samples)/CLOCK,4),
                            bytesPerSecond=round(PAYLOAD/seconds,1)))
    check_inputs()
    if (dist/"manifest.json").read_bytes()!=manifest_bytes:
        raise RuntimeError("The manifest changed during measurement")
    gate=all(row["seconds"]<=limit for row in rows if row["case"]=="dtbfast")
    return dict(test="177-block KERNAL LOAD",payloadBytes=PAYLOAD,driveModel="1541-II",
                clockHz=CLOCK,videoStandard="NTSC",runtimeSHA256=sha256(vice.read_bytes()).hexdigest(),
                reference=dict(publishedSeconds=12.0,source="https://www.obliterator918.com/dtb/"),
                gate=dict(mode="dtbfast",maxSeconds=limit,everyRunPassed=gate),
                inputs={k:v["sha256"] for k,v in inputs.items()},summary=summary,runs=rows)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("vice",type=Path)
    p.add_argument("data",type=Path)
    p.add_argument("--repeats",type=int,default=3,help="fresh launches for each configuration")
    p.add_argument("--paired-repeats",type=int,help="total fresh foreground paired launches, at least --repeats")
    p.add_argument("--max-seconds",type=float,default=13.2,help="ceiling for every foreground paired run")
    p.add_argument("--output",type=Path)
    a=p.parse_args()
    paired=a.paired_repeats if a.paired_repeats is not None else a.repeats
    if a.repeats<1 or paired<a.repeats or not a.max_seconds>0:
        p.error("require positive repeats and ceiling, and paired repeats >= repeats")
    results=compare(a.vice.resolve(),a.data.resolve(),a.repeats,paired,a.max_seconds)
    if a.output:
        a.output.parent.mkdir(exist_ok=True,parents=True)
        a.output.write_text(json.dumps(results,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(results["summary"],indent=2))
    if not results["gate"]["everyRunPassed"]:
        raise SystemExit("A paired LOAD exceeded the benchmark ceiling")
