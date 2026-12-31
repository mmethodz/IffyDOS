"""Exercise the paired ROMs on the standalone X64U board, including real key events."""
import argparse
import json
from pathlib import Path
from statistics import median
import sys
import tempfile

from x64u import build, X64U

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
from disk import address, fixture_payload, make_disk


TITLE = "IFFYDOS V0.3 (C)2026 SITELEDGER"
MEMORY = " C-64 BASIC V2   38911 BASIC BYTES FREE"
BOOT = f"{TITLE}\n\n{MEMORY}\n\nREADY."


def demo_disk():
    line = b'\x0a\x00\x99"PROGRAM RAN"\x00'
    program = b"\x01\x08" + (0x803 + len(line)).to_bytes(2, "little") + line + b"\0\0"
    disk = bytearray(make_disk([(b"HELLO", program), (b"MODULE", b"\x00\x40\x5a"),
                                (b"NOTES", b"TEXT FROM DISK\r")], title=b"IFFYDOS TEST"))
    disk[address(18, 1)+34] = 0xc2  # locked PRG
    disk[address(18, 1)+66] = 0x81  # closed SEQ
    return disk


def ram(c64, address, length=1):
    return bytes(c64.call("ram", address=address, length=length)["bytes"])


def boot(c64, reset=None, budget=250):
    if reset == "host":
        c64.type("SYS64738")
    elif reset:
        c64.call("reset", power=reset == "power")
    # A reset can leave the previous READY on the screen until IOINIT.
    c64.call("step", frames=80)
    for frame in range(85, budget+1, 5):
        state = c64.call("step", frames=5)
        if state["boardReady"] and state["screen"] == BOOT:
            assert state["cursorRow"] == 6 and ram(c64, 0xd3) == b"\0"
            assert ram(c64, 0x400+40, 4) == b"    "
            assert ram(c64, 0x330+1)[0] in range(0xc0, 0xce)
            return frame
    raise AssertionError((reset, state))


def clear(c64):
    c64.call("key", code="SHIFT_LEFT", pressed=True)
    c64.tap("HOME")
    c64.call("key", code="SHIFT_LEFT", pressed=False)
    assert not c64.call("screen")["screen"]


def command(c64, line, expected="READY."):
    clear(c64)
    c64.type(line)
    return c64.until(expected, frames=450)["screen"]


def directory(c64):
    c64.tap("F1")
    screen = c64.until("661 BLOCKS FREE.", frames=300)["screen"]
    assert '@$:*\n0 "IFFYDOS TEST    " IF 2A' in screen, screen
    assert '1   "HELLO"            PRG\n' in screen, screen
    assert '1   "MODULE"           PRG<\n' in screen, screen
    assert '1   "NOTES"            SEQ\n' in screen, screen
    cells = ram(c64, 0x400, 1000)
    assert bytes([0xa2, 0x89, 0x86, 0x86, 0x99]) in cells, "missing reverse header"


def select(c64, name, key, column=8):
    cells = bytes(v & 127 for v in ram(c64, 0x400, 1000))
    row = cells.index(bytes(ord(char) & 63 for char in name)) // 40
    c64.tap("HOME")
    for _ in range(row):
        c64.tap("CURSOR_DOWN")
    for _ in range(column):
        c64.tap("CURSOR_RIGHT")
    c64.tap(key)
    prefix = {"F2": "@D", "F3": "/", "F4": "@T", "F5": "^", "F7": "%"}[key]
    assert ram(c64, 0xd3) == bytes([len(prefix)])
    assert ram(c64, 0x400+row*40, len(prefix)) == bytes(ord(c) & 63 for c in prefix)
    c64.tap("RETURN")


def run(roms, disk, executable, ntsc, pictures, budget):
    standard = "ntsc" if ntsc else "pal"
    with X64U(roms, disk, ntsc, executable) as c64:
        times = {"cold": boot(c64, budget=budget)}
        code = ram(c64, 0xc000, 32)
        if pictures:
            c64.call("step", frames=2)
            c64.screenshot(pictures/f"{standard}-boot.png")
        directory(c64)
        if pictures:
            c64.call("step", frames=2)
            c64.screenshot(pictures/f"{standard}-directory.png")
        for mode in ("cpu", "power", "host"):
            select(c64, "HELLO", "F5")
            c64.until("PROGRAM RAN", frames=300)
            assert ram(c64, 0xcf2a) == b"\x01", "LOAD did not use fast transfer"
            command(c64, "POKE49152,0")
            assert ram(c64, 0xc000) != code[:1]
            times[mode] = boot(c64, mode, budget)
            assert ram(c64, 0xc000, len(code)) == code
            directory(c64)
        select(c64, "MODULE", "F7", 24)
        c64.call("step", frames=200)
        assert ram(c64, 0x4000) == b"Z"
        command(c64, "NEW")
        c64.type('10 PRINT"ORIGINAL"')
        c64.call("step", frames=45)
        command(c64, "A=37")
        before = ram(c64, 0x801, 32)
        clear(c64)
        directory(c64)
        select(c64, "HELLO", "F2")
        c64.until('10 PRINT"PROGRAM RAN"', frames=300)
        assert ram(c64, 0x801, 32) == before
        assert " 37" in command(c64, "PRINT A")
        clear(c64)
        directory(c64)
        select(c64, "NOTES", "F4")
        c64.until("TEXT FROM DISK", frames=300)
        assert ram(c64, 0x801, 32) == before
        filtered = command(c64, "@$:HEL*", "BLOCKS FREE.")
        assert '"HELLO"' in filtered and '"MODULE"' not in filtered
        command(c64, "POKE1020,PEEK(53280)AND15:POKE1021,PEEK(53281)AND15")
        assert ram(c64, 1020, 2) == bytes([14, 6])
        for key, prefix, rest in (("F6", "_", "COPY"), ("F8", '@ "S:', 'HELLO"')):
            clear(c64)
            assert c64.tap(key)["screen"] == prefix
            c64.type(rest)
            c64.until("26,WRITE PROTECT ON", frames=160)
        command(c64, "@F")
        clear(c64)
        c64.tap("F1")
        assert not c64.call("step", frames=80)["screen"]
        command(c64, "SYS58551")
        clear(c64)
        c64.tap("F1")
        c64.call("key", code="ControlLeft", pressed=True)
        paused = c64.call("step", frames=80)["screen"]
        assert "BLOCKS FREE." not in paused and "@$:*" in paused
        c64.tap("S")
        c64.call("key", code="ControlLeft", pressed=False)
        # A long pause used to exhaust the 1541 listener timeout.
        assert c64.call("step", frames=150)["screen"] == paused
        c64.tap("SPACE")
        c64.until("661 BLOCKS FREE.", frames=160)
        assert "DEVICE NOT PRESENT" in command(c64, "@#30")
        assert "SYNTAX" not in command(c64, "@Q")
        assert "SYNTAX" in command(c64, "@$")
        command(c64, "SYS58451")
        assert "BLOCKS FREE." in command(c64, "@$", "BLOCKS FREE.")
        command(c64, "SYS 58551")
        clear(c64)
        assert c64.tap("F3")["screen"] == "/"
        c64.type("HELLO")
        c64.until("LOADING", frames=300)
        assert "PROGRAM RAN" in command(c64, "RUN", "PROGRAM RAN")
        command(c64, "NEW")
        for line in ('10 FOR I=0 TO 3', '20 GET A$:IF A$="" THEN 20',
                     '30 POKE1020+I,ASC(A$):NEXT', '40 PRINT"KEYS OK"'):
            c64.type(line)
            c64.call("step", frames=60)
        c64.type("RUN")
        c64.call("step", frames=30)
        for key in ("F1", "F3", "F5", "F7"):
            c64.tap(key)
        c64.until("KEYS OK", frames=100)
        assert ram(c64, 1020, 4) == bytes(range(133, 137))
        return {"standard": standard, "readyByFrame": times, "directoryAndKeys": "passed"}


def benchmark(roms, disk, executable, ntsc):
    # BENCH times the public KERNAL call with CIA2, then verifies every byte.
    clock = 1022730 if ntsc else 985248
    cycles = []
    for delay in (0, 3, 7):
        with X64U(roms, disk, ntsc, executable) as c64:
            boot(c64)
            if delay:
                c64.call("step", frames=delay)
            command(c64, 'LOAD"BENCH",8,1', "LOADING")
            assert ram(c64, 0xc00) == b"L"
            clear(c64)
            c64.type("SYS3075")
            c64.until("LOADING", frames=1800)
            record = ram(c64, 0xf00, 9)
            assert record[4:7] == b"\x9c\xbf\0" and record[8] == 0
            assert ram(c64, 0xcf2a) == b"\xb1" and ram(c64, 0xcf7e, 2) == b"\0\0"
            assert ram(c64, 0x1000, 44956) == fixture_payload(44956)
            cycles.append(int.from_bytes(record[:4], "little"))
    return {"standard": "ntsc" if ntsc else "pal", "cycles": cycles,
            "medianSeconds": round(median(cycles)/clock, 4), "bytes": 44956, "retries": 0}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roms", required=True, type=Path)
    parser.add_argument("--checkout", type=Path, help="build the runner from a local X64U checkout")
    parser.add_argument("--pictures", type=Path)
    parser.add_argument("--benchmark", type=Path, help="optional iffydos-benchmark.d64 from tools/build.py")
    args = parser.parse_args()
    runner = build(args.checkout) if args.checkout else None
    if args.pictures:
        args.pictures.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        disk = Path(tmp)/"prompt.d64"
        disk.write_bytes(demo_disk())
        for ntsc in (False, True):
            print(json.dumps(run(args.roms, disk, runner, ntsc, args.pictures, 250)), flush=True)
            if args.benchmark:
                print(json.dumps(benchmark(args.roms, args.benchmark, runner, ntsc)), flush=True)
