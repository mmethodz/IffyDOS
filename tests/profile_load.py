"""Collect X64 IDE native aggregate PC windows during the verified 177-block LOAD."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import struct
import time
import native

def labels(path):
    result = {}
    for line in path.read_text().splitlines():
        fields = line.split()
        if len(fields) == 3:
            result.setdefault(fields[2].lstrip("."), []).append(int(fields[1],16))
    return result

def capture(mon, syms):
    def addr(name):
        return syms[name][0]
    def local(name, floor):
        return min(x for x in syms[name] if x >= floor)
    rx=addr("fast_receive")
    hand=local("@hand",rx)
    ack=local("@ack",hand)
    ranges=[(rx,ack,"Waiting for drive to prepare frame"),
            (ack,addr("fast_byte"),"Frame reception"),
            (addr("crc_init"),addr("crc_table_lo"),"CRC"),
            (addr("valid_frame"),rx,"Frame validation"),
            (addr("fast_load"),addr("valid_frame"),"Placement and transfer control"),
            (addr("listen"),addr("acptr_bad")+16,"Standard IEC"),
            (addr("irq"),addr("irq_default")+50,"Interrupts")]
    if "group_receive" in syms:
        ranges.insert(0,(addr("group_receive"),addr("group_receive_end"),"IEC symbols and raster pacing"))
        ranges.insert(0,(addr("packet_crc"),rx,"CRC"))
    else:
        start=addr("fast_byte")
        ranges.insert(0,(start,local("@bad",start)+16,"IEC symbols and raster pacing"))
    totals=Counter()
    windows=[]
    def info():
        return struct.unpack("<46I",mon.call(13))
    epoch=info()[6]
    def control(action,frames=0):
        response=mon.call(12,struct.pack("<4I",action,frames,0,epoch))
        assert struct.unpack("<i",response)==(1,)
    until=time.monotonic()+210
    while mon.ram(0xf04,3)!=b"\x9c\xbf\0":
        if time.monotonic()>until:
            raise TimeoutError("profiling LOAD did not return")
        control(3)
        control(1,1)
        while True:
            w=info()
            if w[4]>=3:
                break
            time.sleep(.002)
        assert w[4:6]==(3,0),w[4:6]
        aggregate=mon.call(14,struct.pack("<I",2))
        assert len(aggregate)==w[14]*48
        for cpu,stolen,pc,*_ in struct.iter_unpack("<QQ8I",aggregate):
            node=next((n for lo,hi,n in ranges if lo<=pc<hi),"Other C64 execution")
            totals[node]+=cpu
            totals["VIC bus stalls"]+=stolen
        windows.append(w[8]*w[9]*w[10])
    assert sum(windows)==sum(totals.values())
    return dict(capture="X64 IDE native aggregate profiler, one video frame per window",
                windows=len(windows),sampledCycles=sum(windows),nodes=dict(totals))

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("vice",type=Path)
    p.add_argument("data",type=Path)
    p.add_argument("--bundle",type=Path,default=native.ROOT/"dist")
    p.add_argument("--symbols",type=Path,default=native.ROOT/"build/standard/symbols.lbl")
    p.add_argument("--drive-counters",action="store_true",help="read the instrumented drive build’s final receipt")
    p.add_argument("--legacy-frames",action="store_true",help="profile the original 0.1 wire format")
    p.add_argument("--output",type=Path,required=True)
    a=p.parse_args()
    a.host=a.drive="iffy"
    a.case="dtbfast"
    a.profile="standard"
    a.model=1542
    a.ntsc=True
    a.no_tde=False
    def observe(mon):
        result=capture(mon,labels(a.symbols))
        if a.drive_counters:
            stages=list(struct.unpack("<8I",mon.ram(0x0e80,32)))
            # Raw acquisition is timed inside the sector-search stage.
            stages[1]-=stages[2]
            assert all(value>0 for value in stages),stages
            names=("Control","Sector search and headers","Raw GCR capture","GCR decode and checksum",
                   "Frame construction and CRC","IEC transmission","Waiting for host","Track indexing")
            result.update(driveClockHz=1000000,driveCycles=sum(stages),driveNodes=dict(zip(names,stages)))
        result["kernalSHA256"]=hashlib.sha256((a.bundle/"iffydos-kernal-standard.rom").read_bytes()).hexdigest()
        result["driveSHA256"]=hashlib.sha256((a.bundle/"iffydos-1541.rom").read_bytes()).hexdigest()
        result["profilerSHA256"]=hashlib.sha256(a.vice.read_bytes()).hexdigest()
        report.update(result)
    report={}
    measurement=native.main(a,observe)
    report["verifiedLoad"]=measurement
    a.output.parent.mkdir(exist_ok=True,parents=True)
    a.output.write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
