"""Boot the shipped X64 IDE helper offline. Type commands through its input API."""
import argparse
import json
import os
import shutil
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import threading
import time

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from disk import fixture_payload
from media_cases import fragmented_media, check_fragmented


class Resident:
    HEADER=struct.Struct("<4sHHIiQQQ")

    def __init__(self, process):
        self.process=process
        self.request=self.epoch=self.generation=0
        self.call(0)

    def call(self, operation, body=b""):
        self.request+=1
        self.process.stdin.write(self.HEADER.pack(b"X64V",2,operation,len(body),0,
                                 self.request,self.epoch,self.generation)+body)
        self.process.stdin.flush()
        h=self.process.stdout.read(self.HEADER.size)
        if len(h)!=self.HEADER.size:
            raise RuntimeError("helper closed the pipe")
        magic,version,op,length,status,request,self.epoch,self.generation=self.HEADER.unpack(h)
        if (magic,version,op,status,request)!=(b"X64V",2,operation,0,self.request) or length>32*1024*1024:
            raise RuntimeError(f"unexpected reply to helper operation {operation}")
        return self.process.stdout.read(length)

    def ram(self,address,count):
        assert address >= 0 and (address+count<=0xa000 or 0xc000<=address and address+count<=0xd000)
        return b"".join(self.call(6,struct.pack("<II",address+i,min(count-i,4096)))
                        for i in range(0,count,4096))

    def screen(self):
        data=self.ram(0x400,1000)
        def char(b):
            b &= 127
            return chr(b+64 if b<32 else b)
        return "\n".join("".join(map(char,data[i:i+40])).rstrip() for i in range(0,1000,40)).strip()

    def until(self, condition, timeout=15):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            if condition():
                return
            time.sleep(.015)
        raise TimeoutError(self.screen())

    def key(self,code,pressed,value=""):
        strings=[s.encode() for s in ("key",code,value)]
        body=struct.pack("<IIIii",*map(len,strings),pressed,-1)+b"".join(strings)
        self.call(38,body)

    def type(self,text):
        for c in text+"\r":
            shifted={'"':'2','!':'1','$':'4','#':'3','%':'5','?':'/',"'":'7'}
            shift=c in shifted
            code=shifted.get(c,{'\r':'RETURN',' ':'SPACE'}.get(c,c))
            if shift:
                self.key("SHIFT_LEFT",1)
            self.key(code,1,code.lower())
            time.sleep(.025)
            self.key(code,0,code.lower())
            if shift:
                self.key("SHIFT_LEFT",0)
            time.sleep(.015)

    def run(self,line,timeout=60):
        initial=self.screen()
        self.type(line)
        def finished():
            current=self.screen()
            return current!=initial and current.rstrip(" @").endswith("READY.") and line in current.replace("\n","")
        self.until(finished, timeout)
        screen=self.screen()
        if "?" in screen.split(line)[-1]:
            raise RuntimeError(screen)
        return screen


def main(args, observe=None):
    with tempfile.TemporaryDirectory(prefix="iffydos-") as lab:
        dist=getattr(args,"bundle",ROOT/"dist").resolve()
        disk=dist/("iffydos-benchmark.d64" if args.case.startswith("dtb") else "iffydos-test.d64")
        disk=Path(shutil.copyfile(disk,Path(lab)/disk.name))
        if args.case=="fragmented":
            medium,random_payload=fragmented_media()
            disk.write_bytes(medium)
        cmd=[str(args.vice.resolve()),"-no-redirect-streams","-default","-sound","-sounddev","web","-warp",
             "-logfile",str(Path(lab)/"vice.log"),"-directory",str(args.data.resolve()),
             "-model","ntsc" if args.ntsc else "pal","-drive8type",str(args.model),
             "+drive8truedrive" if args.no_tde else "-drive8truedrive",
             "+trapdevice8","-drive8idle","0","-8",str(disk)]
        if args.host=="iffy":
            cmd.extend(["-kernal",str(dist/f"iffydos-kernal-{args.profile}.rom"),
                        "-chargen",str(dist/f"iffydos-chargen-{args.profile}.rom")])
        if args.drive=="iffy":
            cmd.extend(["-dos1541" if args.model==1541 else "-dos1541II",str(dist/"iffydos-1541.rom")])
        env=dict(os.environ,X64_NATIVE_PIPE="1",APPDATA=lab,XDG_CONFIG_HOME=lab)
        with subprocess.Popen(cmd,cwd=lab,env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                              creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0)) as process:
            timer=threading.Timer(240,process.kill)
            timer.start()
            try:
                mon=Resident(process)
                mon.call(3)
                mon.until(lambda:"READY." in mon.screen())
                result=dict(runtime="X64 IDE native x64sc",host=args.host,drive=args.drive,case=args.case,
                            profile=args.profile,model=args.model,standard="NTSC" if args.ntsc else "PAL")
                if args.case=="fragmented":
                    check_fragmented(mon,result,random_payload)
                elif args.case=="status":
                    if args.host=="stock":
                        mon.type("10 OPEN15,8,15:INPUT#15,A,B$,C,D:PRINTB$:CLOSE15")
                    screen=mon.run("!STATUS 8" if args.host=="iffy" else "RUN")
                    assert ("IFFYDOS 1541" if args.drive=="iffy" else "1541") in screen
                elif args.case=="dir":
                    assert '"IFFYTEST"' in mon.run("!DIR 8")
                elif args.case=="aliases":
                    mon.run("@#8")
                    assert '"SINGLE"' in mon.run("@$")
                    mon.run("%SINGLE")
                    assert mon.ram(0x2000,1)==b"\x5a"
                elif args.case=="about":
                    reply=mon.run("ABOUT")
                    assert "NO JIFFYDOS ROM WAS DISASSEMBLED." in reply
                    assert "WAS THE SOLE TECHNICAL REFERENCE." in reply
                elif args.case=="fallback":
                    assert "STANDARD IEC" in mon.run("!PAIR 8")
                    mon.run('%SINGLE')
                    assert mon.ram(0x2000,1)==b"\x5a"
                elif args.case=="virtual":
                    reply=mon.run("!PAIR 8")
                    assert "STANDARD IEC" in reply,reply
                    try:
                        mon.run("%SINGLE",20)
                    except RuntimeError as err:
                        assert "?DISK ERROR" in str(err)
                        result["ordinaryLoad"]="bounded disk error"
                    else:
                        assert mon.ram(0x2000,1)==b"\x5a"
                        result["ordinaryLoad"]="correct byte"
                elif args.case=="save":
                    mon.run('LOAD"HELLO",8')
                    reply=mon.run('SAVE"ROUNDTRIP",8')
                    if args.drive=="stock":
                        assert "00,OK" in reply.replace(" ",""),reply
                        mon.run('VERIFY"ROUNDTRIP",8')
                    else:
                        assert "26,WRITE PROTECT" in reply,reply
                elif args.case=="keyboard":
                    checks={
                        "standard":[("A",1,False),("3",0x33,False)],
                        "fi-sv":[("@",0x61,False),(";",0x62,False),(":",0x63,False),(";",0x64,True)],
                        "da":[(":",0x62,False),(";",0x63,False),("@",0x61,False)],
                        "no":[(":",0x63,False),(";",0x62,False),("@",0x61,False)],
                        "de":[("Y",26,False),("Z",25,False),(";",0x61,False)],
                        "pl":[("A",0x61,True),("L",0x64,True)],
                        "fr":[("Q",1,False),("W",26,False),("2",0x61,False)]}
                    for code,wanted,cbm in checks[args.profile]:
                        position=0x0400+40*mon.ram(0xd6,1)[0]+mon.ram(0xd3,1)[0]
                        assert mon.ram(position,1)==b" "
                        if cbm:
                            mon.key("CBM",1)
                        mon.key(code,1,code)
                        time.sleep(.05)
                        mon.key(code,0,code)
                        if cbm:
                            mon.key("CBM",0)
                        mon.until(lambda:mon.ram(position,1)[0]==wanted)
                else:
                    large=args.case.startswith("dtb")
                    benchmark=args.case.startswith("bench") or large
                    if benchmark:
                        mon.run('LOAD"BENCH",8,1')
                    paired=args.case in ("fast","fastshort","benchfast","dtbfast","dtbvisible")
                    if paired:
                        if args.host=="stock":
                            mon.run('LOAD"IFFYBOOT",8')
                            mon.run("RUN")
                        pairing=mon.run("!VISIBLE 8" if args.case=="dtbvisible" else "!PAIR 8")
                        assert "IFFYDOS PEER" in pairing,pairing
                        if args.host=="stock":
                            mon.run("EXIT")
                    longer=args.case in ("long","fast") or benchmark
                    name="IFFYTEST" if longer else "SINGLE"
                    command=("SYS3075" if large else "SYS3072") if benchmark else f'LOAD"{name}",8,1'
                    try:
                        if observe:
                            mon.type(command)
                            observe(mon)
                            mon.until(lambda: mon.screen().rstrip(" @").endswith("READY."),150)
                        else:
                            mon.run(command,150)
                    except RuntimeError:
                        if paired and args.host=="stock":
                            sym=next(l for l in (ROOT/"build/wedge/symbols.lbl").read_text().splitlines() if l.endswith(" .peerwork"))
                            addr=int(sym.split()[1],16)
                            print("utility frame count, status, first destination byte",mon.ram(addr+170,1).hex(),mon.ram(0x90,1).hex(),mon.ram(0x2000,1).hex(),flush=True)
                        raise
                    size=44956 if large else 16384 if longer else 1
                    if not large:
                        expected=fixture_payload(size) if longer else b"\x5a"
                        assert mon.ram(0x2000,size)==expected
                    if paired:
                        full, tail = divmod(size+2,254)
                        frames=2*full+(tail+127)//128
                        if args.host=='iffy':
                            frames=full+bool(tail)
                        if getattr(args,'legacy_frames',False):
                            frames=(size+129)//128
                        if args.host=="iffy":
                            counter=0xceaa if getattr(args,'legacy_frames',False) else 0xcf2a
                        else:
                            sym=next(l for l in (ROOT/"build/wedge/symbols.lbl").read_text().splitlines() if l.endswith(" .peerwork"))
                            counter=int(sym.split()[1],16)+170
                        actual=mon.ram(counter,1)[0]
                        assert actual==frames % 256,(actual,frames,mon.ram(0xf00,9).hex(),mon.ram(0xcf7e,2).hex())
                        result["validatedFrames"]=frames
                        if args.host=="iffy" and not getattr(args,"legacy_frames",False):
                            result["frameRetries"]=int.from_bytes(mon.ram(0xcf7e,2),"little")
                    if benchmark:
                        record=mon.ram(0x0f00,9)
                        end=(0x1000 if large else 0x2000)+size
                        assert record[4:7]==end.to_bytes(2,"little")+b"\0",record
                        assert record[8]==0,"guest verification failed"
                        cycles=int.from_bytes(record[:4],"little")
                        result.update(cycles=cycles,bytes=size,seconds=cycles/(1022730 if args.ntsc else 985248))
                result["result"]="pass"
                print(json.dumps(result),flush=True)
                mon.call(15)
                return result
            finally:
                timer.cancel()
                if process.poll() is None:
                    process.terminate()
                process.wait(timeout=5)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("vice",type=Path)
    p.add_argument("data",type=Path)
    p.add_argument("host",choices=["iffy","stock"])
    p.add_argument("drive",choices=["iffy","stock"])
    p.add_argument("case",choices=["status","dir","short","long","fast","fastshort","bench","benchfast","dtb","dtbfast","dtbvisible","keyboard","aliases","fallback","save","about","virtual","fragmented"])
    p.add_argument("--profile",default="standard")
    p.add_argument("--ntsc",action="store_true")
    p.add_argument("--no-tde",action="store_true")
    p.add_argument("--model",type=int,choices=[1541,1542],default=1541,help="VICE model 1542 selects the 1541-II")
    main(p.parse_args())
