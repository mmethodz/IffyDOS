"""Exercise the actual BASIC editor, drive and VIC-II through X64 IDE's native VICE."""
import struct
import time

from disk import fixture_payload, make_disk


def prompt_disk(title=b"PROMPT TEST"):
    line = b'\x0a\x00\x99"GAME RAN"\x00'
    program = b"\x01\x08" + (0x803 + len(line)).to_bytes(2, "little") + line + b"\0\0"
    return make_disk([(b"GAME LOAD", program), (b"MODULE", b"\x00\x40\x5a")], title)


def tap(c64, key):
    c64.key(key, 1)
    time.sleep(.045)
    c64.key(key, 0)
    time.sleep(.04)


def rendered_colors(c64):
    frame = c64.call(8)
    width, height, _, size = struct.unpack_from("<4I", frame)
    assert width * height * 4 == size == len(frame) - 16
    return set(pixel for pixel, in struct.iter_unpack("4s", memoryview(frame)[16:]))


def display_disk():
    return make_disk([(b"LONG", b"\x00\x10" + fixture_payload(44956)),
                      (b"MODULE", b"\x00\x40\x5a"), (b"OVERLAP", b"\x00\xc1\x00")])


def check_reset(c64):
    boot_code = c64.ram(0xc000, 16)
    assert boot_code[0] != 0
    for mode in ("CPU reset", "Power cycle", "C64-only reset"):
        c64.run('LOAD"GAME LOAD",8')
        assert "GAME RAN" in c64.run("RUN")
        c64.run("POKE49152,0")  # simulate a game reusing the RAM installer
        c64.type('PRINT CHR$(147)"RESET TEST"')
        c64.until(lambda: c64.screen().startswith("RESET TEST") and c64.screen().endswith("READY."))
        if mode == "C64-only reset":
            c64.type("SYS64738")  # enter the KERNAL reset vector while drive 8 keeps running
        else:
            c64.call(37, struct.pack("<I", int(mode == "Power cycle")))
        c64.until(lambda: "IFFYDOS PEER" in c64.screen() and c64.screen().endswith("READY."), 50)
        assert "38911 BASIC BYTES FREE" in c64.screen() and c64.ram(0xc000, 16) == boot_code
        tap(c64, "F1")
        c64.until(lambda: '"GAME LOAD" PRG' in c64.screen() and c64.screen().endswith("READY."))
        tap(c64, "F5")
        c64.until(lambda: c64.screen().endswith("LOAD AND RUN - FILENAME?"))
        c64.type("GAME LOAD")
        c64.until(lambda: c64.screen().endswith("RUN\nGAME RAN\n\nREADY."))
        assert c64.ram(0xcf2a, 1) == b"\x01"
    return {"resets": ["cpu", "power", "hostOnly"], "residentReloaded": True,
            "directoryAndFastLoadRunAfterEachReset": True}


def check_display(c64, interrupt=False):
    def control():
        c64.run("POKE1020,PEEK(53265)AND127")
        return c64.ram(1020, 1)[0]

    before = control()
    assert before & 0x10
    colors = rendered_colors(c64)
    assert len(colors) >= 3, "Expected distinct border, background and text"
    c64.type('LOAD"LONG",8,1')
    c64.until(lambda: 0 < c64.ram(0xcf2a, 1)[0] < 177 and len(rendered_colors(c64)) == 1)
    if interrupt:
        c64.key("RUNSTOP", 1)
        try:
            c64.until(lambda: c64.screen().endswith("READY.") and "LOADING" in c64.screen(), 30)
        finally:
            c64.key("RUNSTOP", 0)
        frames = c64.ram(0xcf2a, 1)[0]
        assert 0 < frames < 177, frames
        c64.until(lambda: rendered_colors(c64) == colors)
        assert control() == before
        return {"stoppedAfterFrames": frames, "displayRestoredOnStop": True}

    c64.until(lambda: c64.screen().endswith("READY.") and c64.ram(0xcf2a, 1)[0] == 177, 40)
    c64.until(lambda: rendered_colors(c64) == colors)
    assert control() == before
    assert c64.ram(0x1000, 256) == fixture_payload(256)
    c64.run("NEW")  # BASIC LOAD set end-of-program to the end of the large binary.
    c64.run('POKE53265,11')
    c64.until(lambda: len(rendered_colors(c64)) == 1)
    c64.run('LOAD"MODULE",8,1')
    assert c64.ram(0x4000, 1) == b"Z" and control() == 11 and len(rendered_colors(c64)) == 1
    c64.run(f"POKE53265,{before}")
    c64.type('LOAD"OVERLAP",8,1')  # the header reaches the reserved resident, after blanking
    c64.until(lambda: "?FILE NOT FOUND" in c64.screen() and c64.screen().endswith("READY."))
    c64.until(lambda: rendered_colors(c64) == colors)
    assert control() == before
    return {"foregroundFrames": 177, "vicControlBeforeAndAfter": before, "visibleColors": len(colors),
            "displayRestoredOnTransferError": True, "callerBlankPreserved": True}


def check_prompt(c64):
    def command(line, expected):
        c64.type(line)

        def finished():
            screen = c64.screen()
            return (line in screen and expected in screen.rsplit(line, 1)[1]
                    and screen.rstrip(" @").endswith("READY."))
        c64.until(finished, 24)

    def clear():
        # PRINT CHR$(147) clears the real screen without affecting variables.
        c64.type('PRINT CHR$(147)')
        c64.until(lambda: c64.screen().strip(" @\n") == "READY.")

    def filename(key, title):
        tap(c64, key)
        c64.until(lambda: c64.screen().endswith(title + " - FILENAME?"))

    def select_row(key, title, column):
        clear()
        tap(c64, "F1")
        c64.until(lambda: "BLOCKS FREE." in c64.screen() and c64.screen().endswith("READY."))
        row = c64.ram(0x400, 1000).index(bytes((7, 1, 13, 5, 32, 12, 15, 1, 4))) // 40
        tap(c64, "HOME")
        for _ in range(row):
            tap(c64, "CURSOR_DOWN")
        for _ in range(column):
            tap(c64, "CURSOR_RIGHT")
        tap(c64, key)
        c64.until(lambda: title + ' "GAME LOAD"\nRETURN OR NEW NAME?' in c64.screen())

    # Read the VIC registers in the guest so the helper only needs its RAM API.
    c64.run("POKE1020,PEEK(53280)AND15")
    c64.run("POKE1021,PEEK(53281)AND15")
    assert c64.ram(1020, 2) == bytes((0, 6))
    c64.type('10 PRINT"ORIGINAL PROGRAM"')
    assert "ORIGINAL PROGRAM" in c64.run("LIST")
    c64.run("A=53")
    before = c64.ram(0x801, 28)
    clear()
    tap(c64, "F1")
    c64.until(lambda: "BLOCKS FREE." in c64.screen() and c64.screen().strip().endswith("READY."))
    assert '"GAME LOAD" PRG' in c64.screen() and '"MODULE" PRG' in c64.screen()
    assert c64.ram(0x801, 28) == before
    command("PRINT A", "53")
    clear()
    command('@$:GAME*', "BLOCKS FREE.")
    assert '"GAME LOAD" PRG' in c64.screen() and '"MODULE" PRG' not in c64.screen()
    command('@', "00,OK,00,00")
    command('@?', "F5 LOAD/RUN")
    command('@ABOUT', "COPYRIGHT SITELEDGER SOLUTIONS, 2026")
    command('@#30', "DEVICE NOT PRESENT")
    command('@ABOUT', "COPYRIGHT SITELEDGER SOLUTIONS, 2026")
    c64.run('@#9')
    clear()
    command('@$', "SECOND DRIVE")
    c64.run('@#8')
    clear()
    command('@$', "PROMPT TEST")
    c64.run('@F')
    clear()
    tap(c64, "F1")
    assert "BLOCKS FREE." not in c64.screen() and "@$" not in c64.screen()
    c64.run('@F')
    clear()
    filename("F3", "LOAD BASIC")
    tap(c64, "RETURN")
    c64.until(lambda: c64.screen().endswith("READY."))
    assert c64.ram(0x801, 28) == before
    command("PRINT A", "53")
    filename("F3", "LOAD BASIC")
    c64.type('"GAME LOAD",8')
    c64.until(lambda: b"GAME RAN" in c64.ram(0x801, 20) and c64.screen().endswith("READY."))
    assert "GAME RAN" not in c64.screen()
    command("RUN", "GAME RAN")
    filename("F7", "LOAD MACHINE CODE")  # first input after a running program returns
    tap(c64, "RETURN")
    c64.until(lambda: c64.screen().endswith("READY."))
    c64.run("'GAME LOAD")
    # The ML shortcut must preserve existing BASIC variables and pointers.
    c64.run("A=37")
    pointers = c64.ram(0x2b, 10)
    filename("F7", "LOAD MACHINE CODE")
    c64.type("MODULE")
    c64.until(lambda: c64.ram(0x4000, 1) == b"Z" and c64.screen().endswith("READY."))
    assert pointers == c64.ram(0x2b, 10)
    command("PRINT A", "37")
    clear()
    filename("F5", "LOAD AND RUN")
    command("GAME LOAD", "GAME RAN")
    clear()
    filename("F5", "LOAD AND RUN")
    command("MISSING", "FILE NOT FOUND")
    assert "GAME RAN" not in c64.screen()
    clear()
    command('@"S:GAME LOAD"', "26,WRITE PROTECT ON")
    tap(c64, "~")             # native VICE binds ~ to the C64 left-arrow key
    command("COPY", "26,WRITE PROTECT ON")
    command('/5 "GAME LOAD" PRG', "READY.")
    command("RUN", "GAME RAN")
    select_row("F5", "LOAD AND RUN", 6)
    tap(c64, "RETURN")
    c64.until(lambda: "GAME RAN" in c64.screen() and c64.screen().strip().endswith("READY."))
    c64.run("POKE16384,0")
    select_row("F7", "LOAD MACHINE CODE", 0)
    c64.type("MODULE")  # override the selected filename
    c64.until(lambda: c64.ram(0x4000, 1) == b"Z" and c64.screen().endswith("READY."))
    # Read the real matrix through BASIC GET while the program owns the keyboard.
    c64.run("NEW")
    c64.type("10 FOR I=0 TO 3")
    c64.type('20 GET A$:IF A$="" THEN 20')
    c64.type("30 POKE1020+I,ASC(A$):NEXT")
    c64.type('40 PRINT"KEYS OK"')
    clear()
    c64.type("RUN")
    for key in ("F1", "F3", "F5", "F7"):
        tap(c64, key)
    c64.until(lambda: "KEYS OK" in c64.screen() and c64.screen().endswith("READY."))
    keys = list(c64.ram(1020, 4))
    assert keys == [133, 134, 135, 136], keys
    return {"promptCommands": "passed", "physicalFunctionKeys": [1, 3, 5, 7],
            "directoryRowLoadAndRun": "passed", "directoryFilenameOverride": "passed",
            "emptyFilenameCancel": "passed", "secondaryDevice": 9,
            "functionKeyToggle": "passed", "programFunctionKeyPetscii": keys,
            "saveOnAcceleratedDrive": "26,WRITE PROTECT ON", "border": 0, "background": 6}
