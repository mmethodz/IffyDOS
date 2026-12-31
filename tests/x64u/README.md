# Native X64U test runner

This helper compiles against a local X64U checkout's board crate and runs its
native C64, keyboard, video, IEC bus and 1541-II core. The build writes to the
IffyDOS build directory and leaves the X64U checkout untouched.

Use the Rust toolchain required by the supplied checkout. Cargo, the compiler
and platform linker must be configured. On Windows run from a Visual Studio
developer shell with the Windows SDK libraries available. The default build
uses cached Cargo dependencies through `--offline`.

```python
from x64u import build, X64U

executable = build("/path/to/x64u")
with X64U("/path/to/roms", "/path/to/test.d64", executable=executable) as c64:
    boot = c64.until()
    c64.tap("F1")
    listing = c64.until("BLOCKS FREE.")
    c64.screenshot("directory.png")
```

The ROM directory contains `C64/basic-901226-01.bin`,
`C64/kernal-901227-03.bin`, `C64/chargen-901225-01.bin` and
`DRIVES/dos1541ii-251968-03.bin`. It accepts custom ROM contents at the
native core's required sizes. The drive ROM is 16 KiB, mirrored at $8000 and
$C000 by X64U's current drive mapping.

The process accepts one JSON request per line and returns one reply per line.
`step` takes `frames`, `type` takes `text`, `tap` takes a keyboard `code`,
`reset` takes a `power` boolean, and `ram` takes `address` and `length`.
`drive` reports a fenced snapshot of drive 8 RAM and CPU/VIA state.
`capture` writes the native palette pixels to `path` and returns their
dimensions and palette. `quit` closes the process.

Every ordinary reply reports decoded screen RAM, clock, frames, CPU PC,
cursor row and the core's `boardReady` flag. That flag recognizes the
stock BASIC prompt at a fixed screen location. Customized firmware may use a
different location. Tests should also check their expected banner and an
observable keyboard command.

`until` steps up to the requested frame budget and requires the screen to
contain the supplied text and end at `READY.`. Pass `ready=False` for an
input prompt that is waiting for a filename. Choose a response specific to
the current command to avoid matching a previous prompt.

The screenshot convenience method requires Pillow. It renders the exact
palette and packed frame supplied by X64U.

The keyboard codes follow X64U's native matrix API. The four cursor codes are
`CURSOR_UP`, `CURSOR_DOWN`, `CURSOR_LEFT` and `CURSOR_RIGHT`. It also accepts
`HOME`, `DEL`, `RETURN`, `SPACE`, `RUNSTOP`, `RESTORE`, `F1` through
`F8`, `SHIFT_LEFT`, `SHIFT_RIGHT`, `ControlLeft` (C64 CTRL) and
`ControlRight` (C64 Commodore). Letter and digit codes use `A` through `Z`
and `0` through `9`. C64 punctuation positions use their literal ASCII
names, including `@`, `*`, `+`, `-`, `=`, `:`, `;`, `,`, `.`
and `/`. The C64 up-arrow position is `^` and left-arrow is a backtick.

`tap` holds a key for three frames and releases it for three frames. The
shifted function and cursor keys expand through the native X64U mapping.
For other chords, hold the modifier with `key`, tap the second key, then
release the modifier.

```python
c64.call("key", code="SHIFT_LEFT", pressed=True)
c64.tap("HOME")
c64.call("key", code="SHIFT_LEFT", pressed=False)
```
