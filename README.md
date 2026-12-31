# IffyDOS

IffyDOS is an independently written C64 fast loader with BASIC prompt commands and read-only 1541 firmware. It works in **VICE and X64U**. Other emulators that accept raw ROM images may also work if they support the same drive memory map and IEC timing. **0.3 is the current private development build.**

The paired build uses your own C64 KERNAL, BASIC V2 and character ROMs. The drive supplies the loader on each cold boot, CPU reset and power cycle. No pairing command is needed. ROM layout and installation depend on the target emulator. [VICE setup](PATCHING.md) · [X64U setup](X64U.md)

## Build and apply the patch

1. Open [x64/IffyDOS.x64proj](x64/IffyDOS.x64proj) in **X64 IDE**. Keep the adjacent assembly files together. No project generation or stock ROMs are needed to compile.
2. Select the target below in **Build Targets**, build it and export its PRG. The IDE assembles the firmware and packs it automatically. Use the export as input for the patcher.
3. Apply the patch locally using Python 3.10 or later and your own stock ROMs. The patcher leaves the originals in place.

| Emulator | Build target | Export path | Apply the patch |
| --- | --- | --- | --- |
| X64U or compatible mirrored 16 KiB drive | **IffyDOS** | `build/iffydos.prg` | [Create a private ROM folder](X64-IDE.md#apply-the-x64u-patch) |
| VICE with expanded 32 KiB drive mapping | **VICE** | `build/vice.prg` | [Create and apply the VICE kit](X64-IDE.md#apply-the-vice-patch) |

Both PRGs contain patch data. Boot the emulator with the resulting ROMs. [Full X64 IDE instructions](X64-IDE.md) · [VICE settings and commands](PATCHING.md) · [Portable X64U setup](X64U.md)

## Use the paired ROMs

Install the matching host and drive images for your emulator and attach a D64 to drive 8. Wait for the IffyDOS banner, BASIC memory count and `READY.` on the blue C64 screen.

1. Press **F1** for the directory. Your BASIC program and variables stay in memory.
2. Move the cursor anywhere on a program row. Press **F3** to load, **F5** to load and run, or **F7** to load machine code at its saved address.
3. Edit the command on that row if needed, then press **RETURN**. On a blank line the same keys insert `/`, `↑` or `%` before the filename you type.

**F2** lists BASIC from disk and **F4** displays text. Normal `LOAD"GAME",8,1` uses the fast reader. Running programs receive ordinary function-key codes. [All current commands and limitations](PATCHING.md#at-the-c64)

On X64U, the median 177-block LOAD took **11.94 seconds** on both PAL and NTSC. Each of the six runs verified all 44,956 bytes with zero retries. The [published physical NTSC 1541-II result with JiffyDOS](https://www.obliterator918.com/dtb/) is 12.0 seconds. The tests used different systems. [X64U measurements and reset checks](X64U.md#repeat-the-native-checks)

The V6 manual is a reference for the user interface. Accelerated writes, full command compatibility and physical Commodore 64 Ultimate testing remain open. The standalone replacement-ROM package below is the older **0.2.0-dev.2** console. It has a separate boot process.

## Clean-room disclaimer

No JiffyDOS ROM was disassembled, inspected or copied, and no existing JiffyDOS disassembly was used. IffyDOS was written from scratch using publicly available documentation as its sole technical reference. IffyDOS 0.2 applies an insight from the original Web64/X64 hardware loader documentation. The C64 receives a sector into a buffer, checks its CRC, and then places the verified bytes at their destination. The firmware and serial protocol are original. [Packaged notice](NOTICE.txt) · [Design references](governance/references.md)

On the same 177-block disk image in X64 IDE, the median paired LOAD improved from **88.94 seconds in IffyDOS 0.1 to 11.93 seconds in 0.2**. The test used an emulated NTSC C64 and 1541-II with True Drive Emulation. All 20 foreground runs verified all 44,956 bytes with zero frame retries. This mode temporarily blanks the screen. With the picture visible, the median was **13.54 seconds**. The published physical JiffyDOS result for the same payload size is **12.0 seconds**. [Measurements, disk hashes and cycle profiles](evidence/benchmark.md) · [Published hardware benchmark](https://www.obliterator918.com/dtb/)

## Earlier releases

The [standalone 0.2 console guide](USAGE.md) covers the original replacement ROMs, pairing command and regional keyboard selection. Those instructions apply to the earlier bundle.

## Keyboard ROMs

The standalone 0.2 console supplies regional replacement ROMs. Use the same profile ID in `iffydos-kernal-<id>.rom` and `iffydos-chargen-<id>.rom`. The chosen pair defines guest characters and glyphs. The paired 0.3 build preserves the installed character ROM. The emulator's host key binding selects which C64 switch a PC key presses.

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

The drive firmware reads files and directories from 35-track D64 media and reports write protection. Acceleration requires an IffyDOS peer and drive emulation that reproduces the serial bus and drive timing. VICE and X64U use different ROM layouts, so select the build made for your emulator.

The paired build retains stock BASIC V2. The host can use ordinary SAVE and VERIFY with a stock emulated drive. A 1571 or 1581 ROM, full replacement-KERNAL BASIC compatibility for the standalone console, and physical C64U timing are still development targets. [VICE test results](evidence/native-checks.json) · [X64U tests](X64U.md#repeat-the-native-checks) · [C64U hardware notes](USAGE.md#physical-commodore-64-ultimate)

The optional [Benchmark target](X64-IDE.md#check-a-build) produces the timing program for a reproducible 177-block LOAD. [Historical test results and cycle profiles](evidence/benchmark.md)

## Source and design

The [X64 IDE project](x64) contains the editable C64 and 1541-II assembly and both packing targets. The [build tools](tools) validate exported packages, apply the patches and generate test disks. The [manifest schema](contracts/manifest-v1.schema.json) describes the optional emulator preset. The [engineering plan](governance/engineering-plan.md) records the release targets, clean-room boundaries and hardware qualification criteria.

## License

Copyright Siteledger Solutions, 2026

IffyDOS is source-available for noncommercial use, modification and distribution. The **IffyDOS Noncommercial License 1.0** reserves distribution with X64 IDE exclusively to **Siteledger Solutions Oy**, including paid IDE bundles. Contributors retain copyright and explicitly grant the bundle right. Earlier versions retain the terms issued with them. [License](LICENSE) · [Contributor acceptance](CONTRIBUTING.md)

Commodore BASIC and the other stock ROMs retain their original copyrights. The patch kit uses the installed BASIC ROM byte for byte. The Siteledger notice covers original IffyDOS materials. [Required notices](NOTICE.txt)
