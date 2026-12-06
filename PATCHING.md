# Use IffyDOS with the installed X64 IDE ROMs

The development patch kit adds fast PRG reads to a C64 running its existing BASIC V2 and character ROM. It targets X64 IDE's native VICE C64 and 1541-II on unit 8. The proposed **Use IffyDOS** checkbox defaults to off. This repository provides the patcher and the launch settings for that future control.

## What goes in the distribution

The IffyDOS deliverable is `iffydos-x64-patch-0.2.0-dev.pyz`. It contains the offline patcher, two original IffyDOS payloads, a machine-readable patch recipe, this guide, the license and the clean-room notice. X64 IDE supplies its usual stock ROMs through its VICE installation. Generated ROMs live in a separate user cache. Copyright Siteledger Solutions, 2026 applies to IffyDOS. The IffyDOS Noncommercial License 1.0 reserves distribution with X64 IDE to Siteledger Solutions Oy. Commodore BASIC, the other stock ROMs and VICE retain their original notices.

## Build and run

From the IffyDOS checkout, use Python 3.10 or later and the same cc65 tools as the firmware build. Building the kit requires only IffyDOS source. Applying the kit requires Python's standard library and the locally installed ROMs.

```sh
python tools/build_patches.py
```

In PowerShell, these commands exercise both settings with the usual per-user X64 IDE installation.

```powershell
$kit = '.\dist\iffydos-x64-patch-0.2.0-dev.pyz'
$viceData = Join-Path $env:LOCALAPPDATA 'Programs\X64 IDE\runtime\vice\data'
$cache = Join-Path $env:LOCALAPPDATA 'X64 IDE\IffyDOS\rom-cache'
python $kit standard --vice-data $viceData
python $kit enable --vice-data $viceData --cache $cache
```

For standalone VICE, point `--vice-data` at the directory containing `C64` and `DRIVES`. The options `--kernal`, `--basic`, `--chargen` and `--drive` accept explicit local paths for the user's selected ROMs.

| VICE resource | Default input | Result when enabled |
| --- | --- | --- |
| `KernalName` | `C64/kernal-901227-03.bin` | An 8 KiB local copy with three patch ranges totaling 83 bytes for activation, the short initial greeting and the black border. The original free-memory text, editor, keyboard tables and KERNAL jump table run in place. |
| `BasicName` | `C64/basic-901226-01.bin` | Uses the same 8 KiB file at the same path. |
| `ChargenName` | `C64/chargen-901225-01.bin` | Uses the same 4 KiB file at the same path, including a user-selected character ROM. The guest keyboard mapping still comes from the KERNAL. |
| `DosName1541ii` | `DRIVES/dos1541ii-251968-03.bin` | A local 32 KiB expanded image. The lower 16 KiB holds IffyDOS and the upper 16 KiB is the original stock DOS, byte for byte, including its reset vector. |

The patcher checks SHA-256 for both revision-specific inputs and both payloads before creating any ROMs. It stages both images together, publishes them in a content-addressed user cache and verifies cached files on reuse. A different KERNAL or drive revision needs its own qualified recipe. The standalone release's regional replacement KERNALs are a separate option.

## Connect the checkbox

1. **Unchecked.** Use the saved stock ROM paths. The `standard` operation returns those paths and their VICE arguments without reading the patch payloads or creating a cache.
2. **Checked.** Run `enable` with the installed stock inputs and a per-user cache. A successful process returns JSON on stdout. Pass its `viceArguments` as individual arguments on the next fresh C64 and drive boot. The list selects the four ROM slots, model 1542, True Drive Emulation, the expansion ROM address range and startup pairing. `resources` gives the equivalent resource values for a native adapter. A resource-based adapter also queues the startup command once the BASIC prompt is ready.
3. **Failed enable.** A nonzero exit reports the missing, unsupported or damaged input on stderr. Keep the current selection and surface the diagnostic. Commit the checkbox preference after successful preparation. Apply settings on a fresh machine session so the old drive state and LOAD vector cannot carry across profiles.
4. **Unchecked again.** Use the saved stock launch settings and stock ROM paths on the next boot. Apply IffyDOS overrides to a copy of the user's normal settings so the original drive and trap preferences are available. A later enable can reuse the verified local cache.

The `.pyz` is also an ordinary ZIP. A native IDE implementation can consume `patch.json` directly. Check the trusted kit version and payload digests, apply the `overlay` spans in order from consecutive payload bytes, and `prepend` the entire expansion to the verified drive base. The `reuse` entries point to installed files.

## At the C64

The enabled launch queues `SYS58551`. After a short startup greeting, the paired screen shows `**** COMMODORE 64 BASIC V2 ****`, `64K RAM SYSTEM`, the BASIC memory count, and `IFFYDOS PEER   F1 DIRECTORY   @? HELP`. The border is black and the background is blue. The ordinary cold-start count is 38,911 bytes. The activation routine reads the receiver from the drive ROM over the command channel, checks its CRC and installs the public RAM LOAD vector. It works with an empty drive. With just the ROMs installed in a fresh VICE session, type `SYS58551` once.

| At BASIC `READY.` | Action |
| --- | --- |
| **F1** or `@$` | List the disk while keeping the BASIC program and variables. `@$:GA*` filters filenames. RUN/STOP interrupts a listing. |
| **F3** or `/GAME` | Load a BASIC program to the current BASIC start address. Type `RUN` when ready. |
| **F5** or `↑GAME` | Load and run a BASIC program after a successful LOAD. Use the C64 up-arrow character or F5. |
| **F7** or `%MODULE` | Load machine code at its PRG header address. BASIC variables and program pointers are preserved. |
| `'GAME` | VERIFY the in-memory file against its on-disk load address. |
| `@`, `@I`, `@#8` | Read drive status, initialize the drive, or select a responding default disk device. An absent device leaves the previous selection active. |
| `@F` | Toggle prompt function keys. Running BASIC programs receive their ordinary function-key codes. |
| `@?`, `@ABOUT` on unit 8 | Show a one-line shortcut guide or the IffyDOS copyright notice. |
| `←NAME` | Request a BASIC save. The accelerated unit 8 reports write protection. Select the stock profile for disk writes. |

Type a bare filename, or use quotes and an optional device such as `/"GAME LOAD",8`. From a directory listing, move the cursor to column zero of a PRG row, press F3, F5 or F7, then RETURN. These shortcuts operate on direct input. Use ordinary BASIC `LOAD`, `SAVE` and `VERIFY` in numbered programs. BASIC and machine-language callers can both use KERNAL LOAD. Shortcut syntax and the four function-key assignments follow CMD's published user interface. [JiffyDOS user manual, function keys](https://jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=13) · [CMD load and verify commands](https://jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=33)

The foreground loader temporarily blanks the screen. Its resident code and buffers occupy `$C000–$CFFF`, above BASIC program memory. Activation also uses the cassette buffer. Start a stock session for programs that need this RAM. An ordinary unexpanded 1541-II fails the peer identification and continues with conventional IEC.

The accelerated drive mode currently supports reads. Select the stock profile and start a fresh C64 and drive session to write disks. Selecting IffyDOS again on a fresh boot reuses the cached ROMs and can fast-load a PRG saved by stock DOS.

## Qualification

The owner plans to offer the checkbox in X64 IDE after the stock-based version matches the intended JiffyDOS operations. This is a private development kit. The native test checks automatic startup and a byte-verified 177-block LOAD. Its `--reactivate` case cold-boots stock DOS on the same disposable disk, saves, reloads, runs and verifies a BASIC program, then cold-boots IffyDOS and fast-loads that program. Accelerated writes, full DOS command compatibility and physical C64U operation remain open.

The 0.2 kit's median 177-block LOAD took 12.94 seconds over 20 NTSC sessions and 12.96 seconds over three PAL sessions. Each delivered 44,956 verified bytes with zero retries. The reference of 12.0 seconds comes from an independent physical JiffyDOS test with the same payload size. [Published hardware result](https://www.obliterator918.com/dtb/)

```powershell
$vice = Join-Path (Split-Path $viceData) 'normal\x64sc.exe'
python tools/build.py
python tests/native_patch.py $vice $viceData $kit --ntsc
python tests/native_patch.py $vice $viceData $kit --reactivate
python tests/native_patch.py $vice $viceData $kit --prompt
python tests/native_patch.py $vice $viceData $kit --no-disk
python tests/native_patch.py $vice $viceData $kit --stock-drive
python tests/native_patch.py $vice $viceData $kit --standard
```

The KERNAL interfaces, 1541 command channel and ROM slot settings follow their published documentation. The build uses the VICE fork's expanded 1541-II mapping at `$8000–$FFFF`. No JiffyDOS ROM or disassembly was used. [Commodore KERNAL interface](https://www.devili.iki.fi/Computers/Commodore/C64/Programmers_Reference/Chapter_5/) · [Commodore 1541-II User's Guide, chapter 8](https://oldcrap.org/wp-content/uploads/2024/02/commodore-1541-ii-users-guide.pdf#page=81) · [VICE manual](https://vice-emu.sourceforge.io/vice_6.html)
