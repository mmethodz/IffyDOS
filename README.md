# IffyDOS

IffyDOS is an independently written C64 fast loader with BASIC prompt commands and read-only 1541 firmware. **0.3 is a private development build for standalone X64U.** It uses your own C64 KERNAL, BASIC V2 and character ROMs. The paired drive supplies the loader on each cold boot, CPU reset and power cycle. No pairing command is needed.

## Try it in X64U

[Build a separate portable X64U copy](X64U.md) and attach a D64 to drive 8. Wait for the IffyDOS banner, BASIC memory count and `READY.` on the blue C64 screen.

1. Press **F1** for the directory. Your BASIC program and variables stay in memory.
2. Move the cursor anywhere on a program row. Press **F3** to load, **F5** to load and run, or **F7** to load machine code at its saved address.
3. Edit the command on that row if needed, then press **RETURN**. On a blank line the same keys insert `/`, `↑` or `%` before the filename you type.

**F2** lists BASIC from disk and **F4** displays text. Normal `LOAD"GAME",8,1` uses the fast reader. Running programs receive ordinary function-key codes. [All current commands and limitations](PATCHING.md#at-the-c64)

On X64U, the median 177-block LOAD took **11.94 seconds** on both PAL and NTSC. Each of the six runs verified all 44,956 bytes with zero retries. The [published physical NTSC 1541-II result with JiffyDOS](https://www.obliterator918.com/dtb/) is 12.0 seconds. The tests used different systems. [X64U measurements and reset checks](X64U.md#repeat-the-native-checks)

The V6 manual is a reference for the user interface. Accelerated writes, full command compatibility and physical Commodore 64 Ultimate testing remain open. The standalone replacement-ROM package below is the older **0.2.0-dev.2** console. It has a separate boot process. [Legacy VICE patch kit](PATCHING.md)

## Clean-room disclaimer

No JiffyDOS ROM was disassembled, inspected or copied, and no existing JiffyDOS disassembly was used. IffyDOS was written from scratch using publicly available documentation as its sole technical reference. IffyDOS 0.2 applies an insight from the original Web64/X64 hardware loader documentation. The C64 receives a sector into a buffer, checks its CRC, and then places the verified bytes at their destination. The firmware and serial protocol are original. [Packaged notice](NOTICE.txt) · [Design references](governance/references.md)

On the same 177-block disk image in X64 IDE, the median paired LOAD improved from **88.94 seconds in IffyDOS 0.1 to 11.93 seconds in 0.2**. The test used an emulated NTSC C64 and 1541-II with True Drive Emulation. All 20 foreground runs verified all 44,956 bytes with zero frame retries. This mode temporarily blanks the screen. With the picture visible, the median was **13.54 seconds**. The published physical JiffyDOS result for the same payload size is **12.0 seconds**. [Measurements, disk hashes and cycle profiles](evidence/benchmark.md) · [Published hardware benchmark](https://www.obliterator918.com/dtb/)

## Build and verify the standalone 0.2 console

Use Python 3.10 or later and the `ca65` assembler and `ld65` linker from cc65. Put both tools on your PATH, or pass their directory to `tools/build.py` with `--cc65-bin`. The build uses the Python standard library and runs offline. On systems where Python 3 is named `python3`, use that command in place of `python`. [cc65 toolchain](https://cc65.github.io/)

```sh
git clone https://github.com/mmethodz/IffyDOS.git
cd IffyDOS
python tools/build.py
python tools/verify.py dist/iffydos-0.2.0-dev.2.zip
```

The clone requires an account with access to the private repository. The build writes the ZIP and its unpacked files to `dist/`. The verifier checks the 19 artifacts, their sizes and hashes, the regional ROM pairs, the setup guide, the notice and the license. The preset and artifact metadata are in `dist/manifest.json`.

## Try a load on the standalone console

Start a fresh C64 session with your existing emulator system files. Choose a matching IffyDOS KERNAL and character ROM, select a 1541 or 1541-II for unit 8, install `iffydos-1541.rom` in that model's drive ROM slot, enable True Drive Emulation and disable device 8 KERNAL traps. Mount `iffydos-test.d64`.

For standalone VICE, run this example from the unpacked bundle directory or from `dist/`. It selects the US/UK keyboard pair and a 1541.

```sh
x64sc -default -kernal iffydos-kernal-standard.rom -chargen iffydos-chargen-standard.rom -drive8type 1541 -drive8truedrive +trapdevice8 -dos1541 iffydos-1541.rom -8 iffydos-test.d64
```

At the IffyDOS prompt, enter these lines. The directory should list `HELLO`, pairing should print `IFFYDOS PEER`, and the example should turn the border yellow.

```text
@$
!PAIR 8
%HELLO
SYS51200
```

Use `!VISIBLE 8` to keep the picture on during paired loads, `!OFF` for standard IEC, `HELP` for commands and `ABOUT` for the short provenance statement. To keep the stock C64 KERNAL and BASIC V2, load `IFFYBOOT` from the test disk and follow the RAM utility instructions. [Stock BASIC setup](USAGE.md#use-stock-basic-v2) · [Emulator and C64U instructions](USAGE.md)

## Keyboard ROMs

Use the same profile ID in `iffydos-kernal-<id>.rom` and `iffydos-chargen-<id>.rom`. The chosen pair defines guest characters and glyphs. The emulator's host key binding selects which C64 switch a PC key presses.

| Profile ID | Guest layout |
| --- | --- |
| `standard` | US and UK English |
| `fi-sv` | Finnish and Swedish Scandic, including Å, Ä and Ö |
| `da` | Danish, including Æ, Ø and Å |
| `no` | Norwegian, including Ø, Æ and Å |
| `de` | German QWERTZ |
| `pl` | Polish Programmers |
| `fr` | French AZERTY |

The usage guide gives tested physical positions and modifier combinations for each IffyDOS layout. [Keyboard mappings](USAGE.md#choose-a-keyboard)

## Compatibility and tests

The drive ROM reads PRGs and directories from 35-track D64 media and reports write protection. The host can use ordinary SAVE and VERIFY with a stock emulated drive. Acceleration requires an IffyDOS peer. The package targets emulated 1541 and 1541-II drives. A 1571 or 1581 ROM, full replacement-KERNAL BASIC compatibility, and physical C64U timing are still development targets. [Tested configurations](evidence/native-checks.json) · [C64U hardware notes](USAGE.md#physical-commodore-64-ultimate)

After building, install the pinned test dependency into the repository's ignored test directory and run the firmware tests.

```sh
python -m pip install --target .work/testdeps -r tests/requirements.txt
python -m unittest discover -s tests -v
```

To reproduce the timed LOAD, supply X64 IDE's native `x64sc` helper and its VICE data directory to `tests/compare.py`. The runner creates fresh sessions and disk copies. The benchmark report includes the commands for the 20-run gate and for profiling both processors. [Benchmark reproduction](evidence/benchmark.md#reproduction)

## Source and design

The C64 firmware is in [src/kernal](src/kernal), the drive firmware in [src/drive/1541](src/drive/1541), and the BASIC utility in [src/wedge](src/wedge). The [build tools](tools) generate the regional maps, character sets, disk images and ROM bundle. The [manifest schema](contracts/manifest-v1.schema.json) describes the optional emulator preset. The [engineering plan](governance/engineering-plan.md) records the release targets, clean-room boundaries and hardware qualification criteria.

## License

Copyright Siteledger Solutions, 2026

IffyDOS is source-available for noncommercial use, modification and distribution. The **IffyDOS Noncommercial License 1.0** reserves distribution with X64 IDE exclusively to **Siteledger Solutions Oy**, including paid IDE bundles. Contributors retain copyright and explicitly grant the bundle right. Earlier versions retain the terms issued with them. [License](LICENSE) · [Contributor acceptance](CONTRIBUTING.md)

Commodore BASIC and the other stock ROMs retain their original copyrights. The patch kit uses the installed BASIC ROM byte for byte. The Siteledger notice covers original IffyDOS materials. [Required notices](NOTICE.txt)
