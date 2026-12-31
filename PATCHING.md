# VICE patch kit and BASIC command reference

This guide covers the 32 KiB expanded 1541-II image for VICE. The [X64U guide](X64U.md) uses a separate 16 KiB drive image. Build the target for the emulator where you will install the ROMs.

The development patch kit adds fast PRG reads to a C64 running its existing BASIC V2 and character ROM. It uses VICE's C64 and 1541-II emulation on unit 8. The patcher returns explicit ROM paths and launch arguments for a fresh session. The proposed **Use IffyDOS** checkbox in X64 IDE remains future integration work.

## What goes in the distribution

The IffyDOS deliverable is `iffydos-x64-patch-0.3.0-dev.pyz`. It contains the offline patcher, two original IffyDOS payloads, a machine-readable patch recipe, this guide, the license and the clean-room notice. Applying it uses the stock ROMs from your existing VICE installation. Generated ROMs live in a separate user cache. Copyright Siteledger Solutions, 2026 applies to IffyDOS. The IffyDOS Noncommercial License 1.0 reserves distribution with X64 IDE to Siteledger Solutions Oy. Commodore BASIC, the other stock ROMs and VICE retain their original notices.

## Build and run

Open [x64/IffyDOS.x64proj](x64/IffyDOS.x64proj) in X64 IDE. Build the **VICE** target and export it as `build/vice.prg`. Its dependency assembles the firmware with X64 Native, and the KickAssembler 5 packing target consumes **Payload bytes**. [Project build and export instructions](X64-IDE.md)

From the checkout, use Python 3.10 or later to package that export. The packaging and application tools use Python's standard library.

```sh
python tools/build_patches.py --ide-prg build/vice.prg
```

The export is a package containing the patch payloads and metadata. Give it to the packaging tool unchanged. The resulting `.pyz` validates and patches your own stock ROMs when enabled.

For standalone VICE, choose its executable and the ROM directory containing `C64` and `DRIVES`. Portable distributions can put these in different folders. Replace the example paths below and select a D64 you want to test. The cache must be outside the stock ROM directory.

```powershell
$kit = '.\dist\iffydos-x64-patch-0.3.0-dev.pyz'
$vice = 'C:\path\to\VICE\x64sc.exe'
$viceData = 'C:\path\to\VICE\data'
$disk = 'C:\path\to\test.d64'
$cache = Join-Path $env:LOCALAPPDATA 'IffyDOS\rom-cache'

$stockJson = python $kit standard --vice-data "$viceData"
if ($LASTEXITCODE -ne 0) { throw 'Stock ROM selection failed' }
$stock = $stockJson | ConvertFrom-Json

$activeJson = python $kit enable --vice-data "$viceData" --cache "$cache"
if ($LASTEXITCODE -ne 0) { throw 'IffyDOS preparation failed' }
$active = $activeJson | ConvertFrom-Json

$iffydosArguments = @('-default', '-8', $disk) + @($active.viceArguments)
& $vice @iffydosArguments
```

Pass the returned arguments as individual arguments, as PowerShell's array expansion does above. They select the matching ROM pair, 1541-II model, True Drive Emulation and drive RAM settings. The command starts from VICE defaults. To use custom local ROM paths, supply `--kernal`, `--basic`, `--chargen` or `--drive` to both selections. The KERNAL and drive images must match the revisions supported by the patch recipe.

Close the IffyDOS session before changing ROMs. To start a stock 1541-II session with the selected original files, use the saved standard selection.

```powershell
$stockArguments = @('-default', '-drive8type', '1542', '-drive8truedrive',
    '+trapdevice8', '+drive8ram8000', '+drive8rama000', '-8', $disk) + @($stock.viceArguments)
& $vice @stockArguments
```

The original ROM files remain unchanged. Your normal VICE launcher restores your usual configuration. Keep the temporary IffyDOS selection in its own launch command instead of saving it over that configuration.

| VICE resource | Default input | Result when enabled |
| --- | --- | --- |
| `KernalName` | `C64/kernal-901227-03.bin` | An 8 KiB local copy with three patch ranges totaling 92 bytes for the sign-on hook and receiver bootstrap. The original free-memory text, editor, keyboard tables and KERNAL jump table run in place. |
| `BasicName` | `C64/basic-901226-01.bin` | Uses the same 8 KiB file at the same path. |
| `ChargenName` | `C64/chargen-901225-01.bin` | Uses the same 4 KiB file at the same path, including a user-selected character ROM. The guest keyboard mapping still comes from the KERNAL. |
| `DosName1541ii` | `DRIVES/dos1541ii-251968-03.bin` | A local 32 KiB expanded image. The lower 16 KiB holds IffyDOS and the upper 16 KiB is the original stock DOS, byte for byte, including its reset vector. |

The patcher checks SHA-256 for both revision-specific inputs and both payloads before creating any ROMs. It stages both images together, publishes them in a content-addressed user cache and verifies cached files on reuse. A different KERNAL or drive revision needs its own qualified recipe. The standalone release's regional replacement KERNALs are a separate option.

## Connect the checkbox

1. **Unchecked.** Use the saved stock ROM paths. The `standard` operation returns those paths and their VICE arguments without reading the patch payloads or creating a cache.
2. **Checked.** Run `enable` with the installed stock inputs and a per-user cache. A successful process returns JSON on stdout. Pass its `viceArguments` as individual arguments on the next fresh C64 and drive boot. The list selects the four ROM slots, model 1542, True Drive Emulation and the expansion ROM address range. `resources` gives the equivalent resource values for a native adapter. The patched KERNAL activates IffyDOS itself on each cold start.
3. **Failed enable.** A nonzero exit reports the missing, unsupported or damaged input on stderr. Keep the current selection and surface the diagnostic. Commit the checkbox preference after successful preparation. Apply settings on a fresh machine session so the old drive state and LOAD vector cannot carry across profiles.
4. **Unchecked again.** Use the saved stock launch settings and stock ROM paths on the next boot. Apply IffyDOS overrides to a copy of the user's normal settings so the original drive and trap preferences are available. A later enable can reuse the verified local cache.

The `.pyz` is also an ordinary ZIP. A native IDE implementation can consume `patch.json` directly. Check the trusted kit version and payload digests, apply the `overlay` spans in order from consecutive payload bytes, and `prepend` the entire expansion to the verified drive base. The `reuse` entries point to installed files.

## At the C64

The paired KERNAL installs the resident on each cold start. The light blue border, blue background and text colors come from the C64. The title appears once activation succeeds. BASIC calculates the memory count and prints its own suffix and `READY.` prompt. The count below is typical for an unexpanded C64.

```text
    IFFYDOS V0.3 (C)2026 SITELEDGER

 C-64 BASIC V2   38911 BASIC BYTES FREE

READY.
```

| At BASIC `READY.` | Action |
| --- | --- |
| **F1** | Send `@$:*` and RETURN. `@$` lists all entries and `@$:GA*` filters filenames. Hold CTRL to pause. CTRL-S freezes until a key is pressed. RUN/STOP interrupts the listing. |
| **F2** or `@D:GAME` | List a tokenized BASIC file from disk. |
| **F3** or `/GAME` | Load at the BASIC start address. Type `RUN` when ready. |
| **F4** or `@T:NOTES` | Display text from disk, including a closed sequential file. |
| **F5** or `↑GAME` | Load a BASIC program and queue RUN after success. |
| **F6** or `←NAME` | Request a BASIC save. The accelerated unit 8 reports write protection. |
| **F7** or `%MODULE` | Load at the saved PRG address while preserving BASIC pointers. |
| **F8** | Prepare a scratch command for editing. Unit 8 is read-only. |
| SHIFT + RUN/STOP | Load and run the first matching BASIC program using `↑*`. |
| `'GAME` | Verify memory against the file at its saved address. |
| `@`, `@I`, `@#8` | Read status, initialize or select a responding default device. A failed selection keeps the previous device. |
| `@F`, `@Q` | Disable function keys, or disable both direct commands and keys. Normal LOAD remains available. |
| `SYS58451`, `SYS58551` | At the prompt, restore commands only or restore commands and keys. |
| `@?`, `@ABOUT` on unit 8 | Show a one-line shortcut guide or the IffyDOS copyright. |

On a blank line, F3, F5 and F7 insert an editable prefix. Type a bare name or a quoted name with an optional device, such as `/"GAME LOAD",8`. RETURN submits the line. A prefix alone cancels. In a directory, put the cursor on the file row, press the key, check or edit the line and press RETURN. The prefix replaces the first block-count digit. The reader extracts the quoted name and ignores the remaining count and file metadata.

Directory, BASIC and text listings leave the current BASIC program and variables in memory. Running games and programs can read raw function keys. Use ordinary BASIC commands in numbered lines. The direct commands follow the [V6 manual, printed pp. 10–12, 30–35 and 43–44](https://www.jiffydos.com/docs/JiffyDOS_V6_User_Manual.pdf#page=9). The SYS shortcuts are handled as complete direct-mode lines. They do not implement a general machine-language compatibility layer.

The foreground loader temporarily blanks the screen and restores the caller's display setting before returning on success, error or RUN/STOP. A caller that enters LOAD with the display disabled keeps that setting. The resident code and buffers occupy `$C000–$CFFF`, above BASIC program memory. Activation also uses the cassette buffer. Start a stock session for programs that need this RAM. An ordinary unexpanded 1541-II fails the peer identification and continues with conventional IEC.

The accelerated drive mode currently supports reads. Select the stock profile and start a fresh C64 and drive session to write disks. Selecting IffyDOS again on a fresh boot reuses the cached ROMs and can fast-load a PRG saved by stock DOS.

## Qualification

The owner plans to offer the checkbox in X64 IDE after the stock-based version matches the intended JiffyDOS operations. This is a private development kit. The native test checks automatic startup and a byte-verified 177-block LOAD. Its `--reactivate` case cold-boots stock DOS on the same disposable disk, saves, reloads, runs and verifies a BASIC program, then cold-boots IffyDOS and fast-loads that program. Accelerated writes, full DOS command compatibility and physical C64U operation remain open.

The historical 0.2.0-dev.2 kit's median 177-block LOAD took 12.54 seconds over 20 NTSC sessions and 12.94 seconds over three PAL sessions. Each delivered 44,956 verified bytes with zero retries. These are measurements of that earlier kit. The 12.0-second reference comes from an independent physical JiffyDOS test with the same payload size. [Archived run data](evidence/prompt-load-fix.json) · [Published hardware result](https://www.obliterator918.com/dtb/)

For a current benchmark disk, build the project's **Benchmark** target and export `build/benchmark.prg`, then run the disk writer.

```powershell
python tools/benchmark_disk.py build/benchmark.prg
```

This creates `dist/iffydos-benchmark.d64` with the original 177-block test layout. Mount it for a manual VICE run and enter these lines to time and verify the large LOAD. The result is recorded in guest RAM at `$0F00`.

```text
LOAD"BENCH",8,1
SYS3075
```

The automated checks below require X64 IDE's native VICE helper protocol. Set `$nativeVice` to that helper executable. An upstream standalone VICE installation uses the manual launch procedure above.

```powershell
$nativeVice = 'C:\path\to\native\VICE\x64sc.exe'
python tests/native_patch.py $nativeVice $viceData $kit --ntsc
python tests/native_patch.py $nativeVice $viceData $kit --reactivate
python tests/native_patch.py $nativeVice $viceData $kit --prompt
python tests/native_patch.py $nativeVice $viceData $kit --display
python tests/native_patch.py $nativeVice $viceData $kit --reset
python tests/native_patch.py $nativeVice $viceData $kit --no-disk
python tests/native_patch.py $nativeVice $viceData $kit --stock-drive
python tests/native_patch.py $nativeVice $viceData $kit --standard
```

The KERNAL interfaces, 1541 command channel and ROM slot settings follow their published documentation. The build uses the VICE fork's expanded 1541-II mapping at `$8000–$FFFF`. No JiffyDOS ROM or disassembly was used. [Commodore KERNAL interface](https://www.devili.iki.fi/Computers/Commodore/C64/Programmers_Reference/Chapter_5/) · [Commodore 1541-II User's Guide, chapter 8](https://oldcrap.org/wp-content/uploads/2024/02/commodore-1541-ii-users-guide.pdf#page=81) · [VICE manual](https://vice-emu.sourceforge.io/vice_6.html)
