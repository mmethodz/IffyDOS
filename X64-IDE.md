# Build and patch IffyDOS in X64 IDE

The repository includes a complete [X64 IDE project](x64/IffyDOS.x64proj). Open it directly. The assembly sources live beside the project file. Keep the whole `x64` directory together. Building the project requires no Commodore ROMs. Applying the patch requires your own stock ROM files and Python 3.10 or later with its standard library.

## Build and export

1. Open `x64/IffyDOS.x64proj` in X64 IDE. Use an installation that supports PRG export.
2. Open **Build Targets**. Double-click **IffyDOS** for X64U or **VICE** for a VICE 1541-II with expanded ROM support. Confirm the target is active.
3. Choose **Build** and check the Build Output panel. The dependencies compile automatically.
4. Choose **File → Export → Program (PRG)…**. Create a `build` directory in the checkout if needed. Save the active target with the filename below.
5. Apply the matching patch from the repository root. Keep the PRG header intact. The patcher checks the target, file size, bootstrap and resident CRC before writing the ROMs.

| Active target | Export filename | What it produces |
| --- | --- | --- |
| **IffyDOS** | `build/iffydos.prg` | KERNAL changes and a complete 16 KiB drive bank for X64U |
| **VICE** | `build/vice.prg` | KERNAL changes and a 16 KiB expansion for the original 1541-II DOS |
| **Benchmark** | `build/benchmark.prg` | Optional timing program for a test disk |

Both firmware exports are 16,496 bytes. Their contents differ. **Run** on either export returns to BASIC. The firmware takes effect when the emulator boots from the patched ROMs. **Firmware** and **DriveVICE** are intermediate targets used by the packer.

## Apply the X64U patch

Use the folder containing the stock `C64` directory. This Windows example uses the ROMs already imported into X64U.

```powershell
$roms = Join-Path $env:LOCALAPPDATA 'X64U\X64U\roms'
python tools/build_x64u.py --ide-prg build/iffydos.prg --roms "$roms" --output build/roms
```

The writer checks the revision-3 KERNAL, applies 92 bytes across three ranges and copies BASIC and the character ROM unchanged. It writes the patched KERNAL and the 16 KiB drive ROM under `build/roms/C64` and `build/roms/DRIVES`. Use a new destination when the contents change.

For a new portable X64U copy, follow the [portable setup](X64U.md#make-a-private-portable-copy). It writes those folders directly into the copy's `runtime/data` directory. The original installation remains available for stock operation.

## Apply the VICE patch

First make the local patch kit. Then supply the VICE data directory containing both `C64` and `DRIVES`. Replace the example path with your installation.

```powershell
python tools/build_patches.py --ide-prg build/vice.prg
if ($LASTEXITCODE -ne 0) { throw 'Patch kit build failed' }
$kit = '.\dist\iffydos-x64-patch-0.3.0-dev.pyz'
$viceData = 'C:\path\to\VICE\data'
python $kit enable --vice-data "$viceData" --cache build/vice-cache
```

The patcher validates the stock KERNAL and 1541-II ROM, then creates a patched KERNAL and a 32 KiB drive image in the cache. The upper 16 KiB remains the original DOS. Use the printed `viceArguments` for a fresh emulator session. [Launch VICE with the returned arguments and switch back to stock](PATCHING.md#build-and-run).

Keep patched ROMs and the ROM cache private. The source project and exported patches contain original IffyDOS material only. [Clean-room notice](NOTICE.txt)

## Check a build

Mount a D64 in drive 8. Check for the IffyDOS banner, BASIC free memory and `READY.`. Press **F1** for a directory, select a PRG with **F5** and press **RETURN**. After resetting, verify the banner and **F1** again.

To make the optional benchmark disk, export **Benchmark** and run the following command.

```powershell
python tools/benchmark_disk.py build/benchmark.prg
```

Mount `dist/iffydos-benchmark.d64`, type `LOAD"BENCH",8,1` and run `SYS3075`. The timing program stores its result at `$0F00`. The [X64U board checks](X64U.md#repeat-the-native-checks) and [VICE checks](PATCHING.md#qualification) verify the transfer and report the time.

## Automate a saved build

With an `x64-build` executable that supports native `.x64proj` files, each writer can build the saved project and use the fresh export directly. Use `--x64-build "path\to\x64-build.exe"` if the executable is outside PATH. Save editor changes before running these commands.

```powershell
python tools/build_x64u.py --ide-project x64/IffyDOS.x64proj --roms "$roms" --output build/roms
python tools/build_patches.py --ide-project x64/IffyDOS.x64proj
```

The writers run after compilation. The IDE's external Build Steps run before the targets that consume their outputs. The X64 Native assembler compiles the firmware, and the KickAssembler 5 [packer](x64/packer.asm) reads **Payload bytes**. It arranges the resident in drive storage order and calculates its CRC on each build. No stock ROM enters either target.

For regression testing, the following commands build both layouts, compare the patch payloads and benchmark disk with their reference hashes, then check CRC recalculation after an edit in a temporary project copy.

```powershell
$env:X64_BUILD = (Get-Command x64-build).Source
python -m unittest discover -s tests -p test_x64_native.py -v
```

Copyright Siteledger Solutions, 2026
