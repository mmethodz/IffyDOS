# IffyDOS

IffyDOS is an independently written C64 KERNAL and read-only 1541 drive ROM for faster PRG loads over the standard Commodore serial cable. Install the two ROMs in an X64 IDE or VICE session and type `!PAIR 8` to enable fast reads. A companion RAM utility adds DOS commands and a fast LOAD hook to a machine running stock BASIC V2.

The current private standalone package and stock-based X64 IDE patch kit are **0.2.0-dev.2**. With the paired patch ROMs, the `IFFYDOS PEER` banner and disk commands return automatically after a reset or power cycle. Physical Commodore 64 Ultimate (C64U) qualification is pending.

For X64 IDE, the distribution plan keeps the stock ROMs in its VICE fork and adds an **IffyDOS patch kit**. Stock is the default. Checking **Use IffyDOS** will generate the patched KERNAL and 1541-II images in the user's cache and reuse the installed BASIC and character ROMs directly. The selection takes effect on a fresh boot. The patcher is ready for testing. The IDE checkbox is planned for after compatibility qualification. [Build the kit and integrate the checkbox](PATCHING.md)

At BASIC `READY.`, **F1** lists the directory. **F3** asks which BASIC program to load, **F5** asks which program to load and run, and **F7** asks which machine-code file to load at its saved address. Type a name and press RETURN, or press the function key on a PRG directory row and confirm the displayed filename. Normal `LOAD"GAME",8,1` also uses the fast loader. The blue BASIC screen returns when the foreground transfer finishes. Running programs receive the original C64 function-key codes. [Prompt commands](PATCHING.md#at-the-c64)

With the BASIC shortcuts enabled, the current patch kit loaded 177 blocks in **12.54 seconds** (median of 20 NTSC runs in X64 IDE's native VICE). Every run verified all 44,956 bytes with zero retries. The published JiffyDOS result on a physical NTSC C64 and 1541-II is **12.0 seconds**, a **4.5%** difference. [Prompt, reset, video and timing checks](evidence/prompt-load-fix.json) · [Previous prompt kit](evidence/basic-prompt.json) · [Published hardware benchmark](https://www.obliterator918.com/dtb/)

## Clean-room disclaimer

No JiffyDOS ROM was disassembled, inspected or copied, and no existing JiffyDOS disassembly was used. IffyDOS was written from scratch using publicly available documentation as its sole technical reference. IffyDOS 0.2 applies an insight from the original Web64/X64 hardware loader documentation. The C64 receives a sector into a buffer, checks its CRC, and then places the verified bytes at their destination. The firmware and serial protocol are original. [Packaged notice](NOTICE.txt) · [Design references](governance/references.md)

On the same 177-block disk image in X64 IDE, the median paired LOAD improved from **88.94 seconds in IffyDOS 0.1 to 11.93 seconds in 0.2**. The test used an emulated NTSC C64 and 1541-II with True Drive Emulation. All 20 foreground runs verified all 44,956 bytes with zero frame retries. This mode temporarily blanks the screen. With the picture visible, the median was **13.54 seconds**. The published physical JiffyDOS result for the same payload size is **12.0 seconds**. [Measurements, disk hashes and cycle profiles](evidence/benchmark.md) · [Published hardware benchmark](https://www.obliterator918.com/dtb/)

## Build and verify

Use Python 3.10 or later and the `ca65` assembler and `ld65` linker from cc65. Put both tools on your PATH, or pass their directory to `tools/build.py` with `--cc65-bin`. The build uses the Python standard library and runs offline. On systems where Python 3 is named `python3`, use that command in place of `python`. [cc65 toolchain](https://cc65.github.io/)

```sh
git clone https://github.com/mmethodz/IffyDOS.git
cd IffyDOS
python tools/build.py
python tools/verify.py dist/iffydos-0.2.0-dev.2.zip
```

The clone requires an account with access to the private repository. The build writes the ZIP and its unpacked files to `dist/`. The verifier checks the 19 artifacts, their sizes and hashes, the regional ROM pairs, the setup guide, the notice and the license. The preset and artifact metadata are in `dist/manifest.json`.

## Try a load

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
