"""Independent raw PRG, fragmented sector chain, and guest VIC register probe."""
from collections import defaultdict
import random

from disk import address, make_disk


def fragmented_media():
    rng=random.Random(65101541)
    payload=rng.randbytes(16385)
    prg=b"\x00\x20"+payload
    # At $0C00 sample D011 bits 0–6 in RAM. At $0C09 clear the display bit.
    probe=bytes.fromhex("00 0c ad 11 d0 29 7f 8d f0 0e 60 ad 11 d0 29 6f 8d 11 d0 60")
    disk=bytearray(make_disk([(b"IFFYTEST",prg),(b"DISPLAY",probe),
                             (b"BADADDR",b"\x00\xd0BAD"),(b"SINGLE",b"\x00\x20\x5a"),
                             (b"EMPTYPRG",b"\x00\x20"),(b"BROKEN",b"\x00\x60"+b"X"*255)]))
    entry=address(18,1)
    bad=address(*disk[entry+5*32+3:entry+5*32+5])
    disk[bad:bad+2]=bytes((36,0))  # valid first sector, impossible successor
    t,s=disk[entry+3:entry+5]
    tracks=defaultdict(list)
    while t:
        tracks[t].append(s)
        offset=address(t,s)
        t,s=disk[offset:offset+2]
    for sectors in tracks.values():
        rng.shuffle(sectors)
    # Revisit tracks in several batches, with nonmonotonic physical sector
    # numbers in each batch. Every originally allocated block stays in use.
    chain=[(t,s) for start in range(0,21,6) for t,sectors in tracks.items() for s in sectors[start:start+6]]
    disk[entry+3:entry+5]=bytes(chain[0])
    for i,(t,s) in enumerate(chain):
        chunk=prg[254*i:254*(i+1)]
        successor=chain[i+1] if i+1<len(chain) else (0,len(chunk)+1)
        offset=address(t,s)
        disk[offset:offset+256]=bytes(successor)+chunk.ljust(254,b"\0")
    return bytes(disk),payload


def check_fragmented(mon,result,payload):
    mon.run('LOAD"DISPLAY",8,1')
    def display():
        mon.run("SYS3072")
        return mon.ram(0x0ef0,1)[0]
    before=display()
    assert before&0x10
    assert "IFFYDOS PEER" in mon.run("!PAIR 8")
    mon.run('LOAD"IFFYTEST",8,1')
    assert mon.ram(0x2000,len(payload))==payload
    assert display()==before
    frames=mon.ram(0xcf2a,1)[0]
    assert frames==(len(payload)+2+253)//254
    retries=int.from_bytes(mon.ram(0xcf7e,2),"little")
    mon.run('LOAD"EMPTYPRG",8,1')
    assert mon.ram(0xcf2a,1)==b"\x01" and mon.ram(0x2000,1)==payload[:1]
    try:
        mon.run('LOAD"BADADDR",8,1')
    except RuntimeError as err:
        assert "?DISK ERROR" in str(err)
    else:
        raise AssertionError("reserved I/O load address was accepted")
    assert display()==before
    assert "IFFYDOS PEER" in mon.run("!PAIR 8")
    try:
        mon.run('LOAD"BROKEN",8,1')
    except RuntimeError as err:
        assert "?DISK ERROR" in str(err)
    else:
        raise AssertionError("an invalid track link returned a successful LOAD")
    assert mon.ram(0xcf2a,1)==b"\x01" and display()==before
    assert "IFFYDOS PEER" in mon.run("!PAIR 8")
    mon.run("SYS3081")
    mon.run('LOAD"SINGLE",8,1')
    assert mon.ram(0x2000,1)==b"\x5a" and display()==before&~0x10
    result.update(bytes=len(payload),validatedFrames=frames,frameRetries=retries,
                  verifiedDisplayOnSuccess=True,verifiedDisplayOnError=True,
                  verifiedAlreadyBlank=True,verifiedHeaderOnly=True,verifiedInvalidLink=True)
