# IffyDOS disk transfer benchmark

On 6 December 2026 the paired IffyDOS 0.1.0 development ROMs loaded a 44,956-byte PRG in **88.940 seconds** in X64 IDE’s native emulator. The stock ROMs took **110.168 seconds** on the same emulated 1541-II and disk image. The published JiffyDOS measurement for this payload size is **12.0 seconds** on a physical 1541-II. All JiffyDOS figures below come from public reports. [Original measurements and hashes](benchmark-runs.json) · [CBM Disk Transfer Benchmark](https://www.obliterator918.com/dtb/)

## Measurements

| Configuration | Environment | LOAD time | Payload throughput |
| --- | --- | ---: | ---: |
| Stock C64 and 1541-II | X64 IDE, local median of 3 | 110.168 s | 408.1 B/s |
| IffyDOS host and drive, standard IEC | X64 IDE, local median of 3 | 124.576 s | 360.9 B/s |
| IffyDOS host and drive, paired | X64 IDE, local median of 3 | 88.940 s | 505.5 B/s |
| Stock 1541 | Physical NTSC C64, published by Obliterator918 | 111.5 s | 403 B/s |
| JiffyDOS 1541-II | Physical NTSC C64, published by Obliterator918 | 12.0 s | 3,746 B/s |

Pairing increased IffyDOS throughput by **1.40×** over its own standard IEC path and **1.24×** over the stock emulated system. The paired load took **7.41×** the published JiffyDOS time. The comparison matches payload size, video standard, timed KERNAL call and nominal drive model for the paired systems. Physical media, file placement and timer implementation differ. The measurements cover LOAD only. [Published physical measurements and method](https://www.obliterator918.com/dtb/)

Creative Micro Designs separately reported **124 seconds stock and 12 seconds with JiffyDOS** for a **202-block** PRG on a 1541. Its table rounds to whole seconds and excludes spin-up and directory search. That experiment uses a different workload from the 177-block comparison above. [JiffyDOS v6 User Manual, Table 1](https://www.jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=8)

## Local method

Each run started a fresh native NTSC C64 and 1541-II with True Drive Emulation enabled and device 8 traps disabled. All nine sessions used a fresh copy of the same original 35-track disk image. Its deterministic sector allocator uses an interleave setting of 10. The PRG occupies 177 full data blocks, including its two-byte load address. The published hardware test first saved its file to a freshly formatted disk. The JiffyDOS manual lists default 1541 PRG interleaves of 6 for JiffyDOS and 10 for stock DOS. The physical report does not give its actual sector chain. [Disk generator](../tools/disk.py) · [Published procedure](https://www.obliterator918.com/dtb/) · [JiffyDOS v6 User Manual, Table 3](https://www.jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=22)

The test program was itself loaded from disk. For paired runs the operator command `!PAIR 8` completed before timing began. The program called the public KERNAL `LOAD` entry at `$FFD5`, using CIA2 timers to count emulated cycles at 1,022,730 Hz. Timing includes directory lookup, disk access, on-wire transfer, any in-transfer frame checks and return to the caller. Boot, pairing and subsequent independent verification are outside the interval. VICE warp mode reduces time spent waiting on the test PC. Reported seconds come from the guest timers. [Guest benchmark](../tests/bench.s) · [Runner](../tests/compare.py)

Every run returned carry clear and the expected end address `$BF9C`. The guest then banked out BASIC and checked all 44,956 destination bytes against the generated pattern. Each paired run also acknowledged 352 IffyDOS frames. The raw record includes all nine cycle counts, the runtime SHA-256 and the hashes of both IffyDOS ROMs and the disk. [Raw results](benchmark-runs.json)

## Reproduce the comparison

Build in the repository root with ca65 and ld65 available. Supply the executable and data directory from the X64 IDE native VICE runtime, including your existing stock configuration. The runner creates temporary sessions and disk copies.

```text
python tools/build.py
python tools/verify.py dist/iffydos-0.1.0-dev.zip
python tests/compare.py "PATH_TO_X64SC" "PATH_TO_VICE_DATA" --repeats 3 --output benchmark-local.json
```

This is a three-run development measurement. The release plan calls for larger samples, a fragmented-file test and physical qualification. The measured 1.24× gain over stock falls short of the proposed 2× target on this workload. [Release plan](../README.md) · [Clean-room technical references](../governance/references.md)
