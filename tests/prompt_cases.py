"""Exercise the actual BASIC editor and drive through X64 IDE's keyboard API."""
import time

from disk import make_disk


def prompt_disk(title=b"PROMPT TEST"):
    line = b'\x0a\x00\x99"GAME RAN"\x00'
    program = b"\x01\x08" + (0x803 + len(line)).to_bytes(2, "little") + line + b"\0\0"
    return make_disk([(b"GAME LOAD", program), (b"MODULE", b"\x00\x40\x5a")], title)


def tap(c64, key):
    c64.key(key, 1)
    time.sleep(.045)
    c64.key(key, 0)
    time.sleep(.04)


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
    tap(c64, "F3")
    c64.type('"GAME LOAD",8')
    c64.until(lambda: c64.ram(0x801, 20).find(b"GAME RAN") >= 0)
    command("RUN", "GAME RAN")
    c64.run("'GAME LOAD")
    # The ML shortcut must preserve existing BASIC variables and pointers.
    c64.run("A=37")
    pointers = c64.ram(0x2b, 10)
    tap(c64, "F7")
    c64.type("MODULE")
    c64.until(lambda: c64.ram(0x4000, 1) == b"Z")
    assert pointers == c64.ram(0x2b, 10)
    command("PRINT A", "37")
    clear()
    tap(c64, "F5")
    command("GAME LOAD", "GAME RAN")
    clear()
    tap(c64, "F5")
    command("MISSING", "FILE NOT FOUND")
    assert "GAME RAN" not in c64.screen()
    clear()
    command('@"S:GAME LOAD"', "26,WRITE PROTECT ON")
    tap(c64, "~")             # native VICE binds ~ to the C64 left-arrow key
    command("COPY", "26,WRITE PROTECT ON")
    command('/5 "GAME LOAD" PRG', "READY.")
    command("RUN", "GAME RAN")
    clear()
    tap(c64, "F1")
    c64.until(lambda: "BLOCKS FREE." in c64.screen() and c64.screen().strip().endswith("READY."))
    screen_codes = c64.ram(0x400, 1000)
    row = screen_codes.index(bytes((7, 1, 13, 5, 32, 12, 15, 1, 4))) // 40
    tap(c64, "HOME")
    for _ in range(row):
        tap(c64, "CURSOR_DOWN")
    tap(c64, "F5")
    tap(c64, "RETURN")
    c64.until(lambda: "GAME RAN" in c64.screen() and c64.screen().strip().endswith("READY."))
    # A running BASIC program receives raw F1 (PETSCII 133).
    c64.run("NEW")
    c64.type('10 GET A$:IF A$="" THEN 10')
    c64.type("20 PRINT ASC(A$)")
    clear()
    c64.type("RUN")
    tap(c64, "F1")
    c64.until(lambda: "133" in c64.screen() and c64.screen().strip().endswith("READY."))
    assert "@$" not in c64.screen()
    return {"promptCommands": "passed", "physicalFunctionKeys": [1, 3, 5, 7],
            "directoryRowLoadAndRun": "passed", "secondaryDevice": 9,
            "functionKeyToggle": "passed", "programFunctionKeyPetscii": 133,
            "saveOnAcceleratedDrive": "26,WRITE PROTECT ON", "border": 0, "background": 6}
