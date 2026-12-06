import binascii
import hashlib
import json
from pathlib import Path
import struct
import sys
import unittest
import zipfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from disk import address, fixture_payload
from keymaps import KEYS, PROFILES, tables
from font import charset

# An optional local install leaves the system interpreter untouched.
sys.path.insert(0,str(ROOT/".work/testdeps"))
from py65.devices.mpu6502 import MPU


class Board(list):
    def __init__(self):
        super().__init__([0]*65536)
        self.switches=[]

    def __getitem__(self,key):
        if key==0xdc01:
            result=255
            for index in self.switches:
                if not super().__getitem__(0xdc00)&(1<<(index//8)):
                    result &= ~(1<<(index%8))
            return result
        return super().__getitem__(key)


class Rom:
    def __init__(self,profile):
        drive=profile=="1541"
        self.memory=Board()
        image="iffydos-1541.rom" if drive else f"iffydos-kernal-{profile}.rom"
        self.memory[0xc000 if drive else 0xe000:]=(ROOT/"dist"/image).read_bytes()
        self.cpu=MPU(memory=self.memory)
        self.names={}
        for line in (ROOT/"build"/profile/"symbols.lbl").read_text().splitlines():
            fields=line.split()
            if len(fields)==3:
                self.names[fields[2].lstrip(".")]=int(fields[1],16)

    def call(self,label,a=0,x=0,y=0):
        m=self.cpu
        m.a,m.x,m.y=a,x,y
        m.sp=0xfd
        self.memory[0x1fe:0x200]=[0xff,0x07]
        m.pc=self.names[label] if isinstance(label,str) else label
        for _ in range(500000):
            if m.pc==0x0800:
                return m.a,m.x,m.y,m.p&1
            m.step()
        raise AssertionError(f"{label} did not return")

    def type_key(self,key,*modifiers):
        self.memory.switches=[]
        self.call(0xff9f)
        self.memory.switches=[KEYS.index(k) for k in (key,*modifiers)]
        self.call(0xff9f)
        return self.call(0xffe4)[0]


class FirmwareTests(unittest.TestCase):
    def test_artifacts_notice_and_vectors(self):
        manifest=json.loads((ROOT/"dist/manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(len(manifest["keyboardProfiles"]),7)
        with zipfile.ZipFile(ROOT/"dist/iffydos-0.1.0-dev.zip") as z:
            arts=manifest["artifacts"]
            self.assertEqual(set(z.namelist()),{a["path"] for a in arts}|{"NOTICE.txt","USAGE.md","manifest.json"})
            self.assertEqual(hashlib.sha256(z.read("USAGE.md")).hexdigest(),manifest["quickStart"]["sha256"])
            notice=z.read("NOTICE.txt")
            self.assertEqual(notice,(ROOT/"NOTICE.txt").read_text(encoding="utf-8").encode())
            self.assertIn(b"No JiffyDOS ROM was disassembled",notice)
            self.assertIn(b"sole technical reference",notice)
            self.assertEqual(hashlib.sha256(notice).hexdigest(),manifest["cleanRoomNotice"]["sha256"])
            for a in arts:
                data=z.read(a["path"])
                self.assertEqual((len(data),hashlib.sha256(data).hexdigest()),(a["byteLength"],a["sha256"]))
                if a["role"]=="c64-kernal":
                    self.assertEqual(len(data),8192)
                    self.assertTrue(all(data[k] in (0x4c,0x6c) for k in range(0x1f81,0x1ff4,3)))
                    self.assertTrue(all(v>=0xe000 for v in struct.unpack("<HHH",data[-6:])))
                if a["role"]=="drive-dos":
                    self.assertEqual(len(data),16384)

    def test_all_physical_maps_and_character_roms(self):
        cases={"standard":[("3",("LSHIFT",),35),("POUND",(),92)],
               "fi-sv":[("@",(),"Å"),(";",(),"Ä"),(":",(),"Ö"),(";",("CBM",),"Ø")],
               "da":[(":",(),"Æ"),(";",(),"Ø"),("@",(),"Å")],
               "no":[(":",(),"Ø"),(";",(),"Æ"),("@",(),"Å")],
               "de":[("Y",(),ord("Z")),("Z",(),ord("Y")),(";",(),"Ä"),("S",("CBM",),"ß")],
               "pl":[(k,("CBM",),c) for k,c in zip("ACELNOSXZ","ĄĆĘŁŃÓŚŹŻ")],
               "fr":[("Q",(),ord("A")),("W",(),ord("Z")),("2",(),"É"),("2",("LSHIFT",),ord("2"))]}
        for profile,checks in cases.items():
            r=Rom(profile)
            r.call("ram_init")
            r.call("restore")
            r.call("console_init")
            letters=PROFILES[profile][1]
            font=charset(profile)
            for key,mods,expected in checks:
                with self.subTest(profile=profile,key=key,mods=mods):
                    value=0xa1+letters.index(expected) if isinstance(expected,str) else expected
                    self.assertEqual(r.type_key(key,*mods),value)
                    r.call(0xffd2,value)
                    if isinstance(expected,str):
                        pos=r.memory[0xd3]-1
                        self.assertEqual(r.memory[0x0400+pos],value-0x40)
                        for bank in (0,2048):
                            start=bank+(value-0x40)*8
                            self.assertTrue(any(font[start:start+8]))
                            self.assertEqual(bytes(v^255 for v in font[start:start+8]),font[start+1024:start+1032])
            self.assertEqual(len(tables(profile)[0]),64)
        r=Rom("fi-sv")
        r.call("ram_init")
        r.call("restore")
        self.assertEqual(r.type_key(";","CBM","LSHIFT"),0xb4)

    def test_disk_payloads_and_last_sector(self):
        for disk,name,size in (("iffydos-test.d64",b"IFFYTEST",16384),
                               ("iffydos-benchmark.d64",b"BENCH177",44956)):
            data=(ROOT/"dist"/disk).read_bytes()
            self.assertEqual(len(data),174848)
            directory=address(18,1)
            entries=[data[directory+i:directory+i+32] for i in range(0,256,32)]
            file=next(e for e in entries if e[5:21].rstrip(b"\xa0")==name)
            t,s=file[3:5]
            seen=set()
            content=b""
            while t:
                self.assertNotIn((t,s),seen)
                seen.add((t,s))
                start=address(t,s)
                t,s=data[start:start+2]
                content+=data[start+2:start+(256 if t else s+1)]
            self.assertEqual(content[2:],fixture_payload(size))
            self.assertEqual(len(seen),int.from_bytes(file[30:32],"little"))

    def test_drive_gcr_all_symbols_and_invalid_symbol(self):
        writecodes=[10,11,18,19,14,15,22,23,9,25,26,27,13,29,30,21]
        plain=bytes(range(256))+bytes((0,255,170,85))
        bits="".join(f"{writecodes[n]:05b}" for b in plain for n in (b>>4,b&15))
        packed=int(bits,2).to_bytes(325,"big")
        for good in (True,False):
            r=Rom("1541")
            r.memory[0x300:0x300+325]=packed
            if not good:
                r.memory[0x300]=0
            r.memory[0x20:0x24]=[0,3,0,5]
            r.memory[0x2f]=65
            self.assertEqual(r.call("decode")[3],0 if good else 1)
            if good:
                self.assertEqual(bytes(r.memory[0x500:0x604]),plain)

    def test_crc_and_corrupt_frames(self):
        r=Rom("standard")
        r.call("crc_init")
        for n in b"123456789":
            r.call("crc_byte",n)
        base=0xce00
        self.assertEqual(bytes(r.memory[base+156:base+158]),b"\xb1\x29")
        data=b"\x00\x20X"
        header=bytes([1,1,0x34,0x12,4,0,128,0,0,len(data)])
        def frame(h,p):
            r.memory[base:base+len(p)]=p
            r.memory[base+128:base+138]=h
            r.memory[base+138:base+145]=[0x34,0x12,4,0,128,0,0]
            r.memory[base+161:base+163]=binascii.crc_hqx(h+p,65535).to_bytes(2,"little")
        frame(header,data)
        self.assertEqual(r.call("valid_frame")[3],0)
        r.memory[base+2]^=1
        self.assertEqual(r.call("valid_frame")[3],1)
        for index,value in [(0,2),(1,0),(1,4),(2,0),(4,5),(6,129),(9,129)]:
            h=bytearray(header)
            h[index]=value
            frame(h,data)
            self.assertEqual(r.call("valid_frame")[3],1)

    def test_drive_replays_only_the_outstanding_block(self):
        r=Rom("1541")
        r.memory[0x36:0x3a]=[3,0,3,0]
        r.memory[0x3a]=1
        r.memory[0x700:0x710]=range(16)
        snapshot=bytes(r.memory[0x700:0x710])
        self.assertEqual(r.call("fetch_frame")[3],0)
        self.assertEqual(snapshot,bytes(r.memory[0x700:0x710]))
        r.memory[0x38]=5
        self.assertEqual(r.call("fetch_frame")[3],1)
        self.assertEqual(snapshot,bytes(r.memory[0x700:0x710]))


if __name__=="__main__":
    unittest.main()
