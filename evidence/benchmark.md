# IffyDOS disk transfer benchmark

This report preserves the historical standalone IffyDOS 0.2 measurements. It is separate from the current 0.3 project build and its [X64U measurements](../X64U.md#repeat-the-native-checks). Build the current firmware by opening the repository's [x64/IffyDOS.x64proj](../x64/IffyDOS.x64proj) in X64 IDE and following the [build and patch instructions](../X64-IDE.md).

IffyDOS 0.2 loaded and verified **44,956 bytes in 11.9325 seconds** on X64 IDE's emulated NTSC 1541-II. All **20 fresh paired sessions** met the 13.20-second ceiling. The slowest took 11.9335 seconds. Every run committed 177 frames with zero retries. The published physical JiffyDOS result is 12.0 seconds at one-decisecond resolution. The measured difference of 0.07 seconds is smaller than that resolution. [Run records and hashes](benchmark-runs.json) · [CBM Disk Transfer Benchmark](https://www.obliterator918.com/dtb/)

## LOAD comparison

| Configuration | Sessions | Median or published time | Range | Payload B/s |
| --- | ---: | ---: | ---: | ---: |
| IffyDOS 0.2, paired foreground (`!PAIR 8`) | 20 | **11.9325 s** | 11.9173–11.9335 s | 3,767.5 |
| IffyDOS 0.2, picture visible (`!VISIBLE 8`) | 3 | 13.5448 s | 13.5406–13.5451 s | 3,319.1 |
| IffyDOS 0.2, ordinary IEC | 3 | 124.5753 s | 124.5752–124.5758 s | 360.9 |
| Stock C64 and 1541-II in X64 IDE | 3 | 110.1785 s | 109.7853–110.3780 s | 408.0 |
| IffyDOS 0.1, original paired release | 3 | 88.940 s | | 505.5 |
| JiffyDOS 1541-II, published physical NTSC result | | 12.0 s | | 3,746 |
| Stock 1541, published physical NTSC result | | 111.5 s | | 403 |

The 0.2 foreground path delivered **7.45× the throughput of IffyDOS 0.1** on the unchanged disk and 9.23× that of the local stock system. It temporarily blanks the display during LOAD and restores it on return. The visible path keeps the picture on and is 12.9% above the physical reference. The 10% acceptance gate applied to every foreground run in this series. The two physical rows come from the benchmark author's hardware. [Original 0.1 measurements](benchmark-0.1.json) · [Archived 0.2 measurements](benchmark-runs.json) · [Physical measurements](https://www.obliterator918.com/dtb/)

## What was timed

Each launch used the shipped X64 IDE native runtime, NTSC at 1,022,730 Hz, True Drive Emulation, a 1541-II, device 8 traps disabled, and a fresh copy of the same uncompressed disk image. Its SHA-256 is `af44b08ed78412586ca513b8208d015d50c55e443179f77ad2d380388dccd9a1`. The timing program itself loads from disk. Two cascaded CIA2 counters bracket the public KERNAL LOAD call at $FFD5. The interval includes directory lookup, disk rotation, GCR decode, IEC transfer, frame CRC, placement, final receipt and return. Boot and the once-per-session pairing command precede the timer. Host warp changes how long the test takes to run on the PC. All reported seconds use guest cycles. [Guest code](../tests/bench.s) · [Disk generator](../tools/disk.py) · [Benchmark runner](../tests/compare.py)

Every run returned carry clear and end address $BF9C. After stopping the counters the guest exposed RAM under BASIC and compared every destination byte against an independently computed pattern. A second fixture loads 16,385 pseudorandom bytes through a shuffled chain that repeatedly revisits tracks. It also checks the previous VIC display state after success and failure, a previously blank display, a two-byte-header-only PRG, and rejection of an invalid on-disk successor after one valid sector. [Native checks](native-checks.json) · [Fragmented fixture](../tests/media_cases.py)

The physical benchmark saved its own file on a fresh disk, used the CIA time-of-day clock and did not publish its sector chain. The local fixture's fixed allocation uses interleave 10. The JiffyDOS manual lists 6 as its usual 1541 PRG interleave and 10 for stock DOS. The local test matches payload size, video standard, timed API and nominal drive model. Disk layout, apparatus and timer resolution limit a physical speed ranking. CMD's separate 202-block example records 12 seconds under different timing conditions. Physical IffyDOS and C64 Ultimate timing remain unmeasured. [Physical benchmark procedure](https://www.obliterator918.com/dtb/) · [CMD interleave table](https://www.jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=22) · [CMD performance table](https://www.jiffydos.com/docs/JiffyDOS_V6_User_Manual_%28searchable%29.pdf#page=8)

## X64 profiler nodes

The native X64 profiling runtime captured one video frame per window and grouped execution addresses using each IffyDOS build's own symbols. The 0.1 sample contains 757 windows and 12,940,915 C64 cycles. The 0.2 sample contains 93 windows and 1,589,835 cycles. The windows are intermittent. Their shares describe the sampled cycles, and the guest timer independently measured the entire LOAD. [Original C64 profile](profile-original.json) · [0.2 C64 profile](profile-current.json)

| C64 node | 0.1 sample | 0.2 foreground sample |
| --- | ---: | ---: |
| Waiting for the drive to prepare a frame | 39.8% | 43.4% |
| IEC symbols and raster pacing | 45.5% | 19.0% |
| CRC | 1.6% | 10.5% |
| Placement and transfer control | 1.8% | 10.0% |
| Frame reception | 1.2% | 7.4% |
| Conventional IEC | 0.3% | 1.8% |
| Interrupt service | 0.3% | 0.5% |
| Frame validation outside CRC | 1.0% | 0.2% |
| VIC bus stalls | 6.3% | 0.0% |
| Other C64 execution | 2.2% | 7.3% |

On the 1541, a diagnostic build used its serial VIA timer to count eight stages from the grant to the final receipt. It returned the counters to the C64 only at the end. The table subtracts nested raw capture from sector search. The C64 and drive run concurrently, so adding their two totals would double-count time. The instrumented LOAD took 11.990 seconds. The acceptance measurements use the production ROMs. [Drive counters and diagnostic build hashes](profile-drive.json)

| 1541 stage | Counted cycles | Share |
| --- | ---: | ---: |
| IEC transmission | 2,932,818 | 25.4% |
| GCR decoding and sector checksum | 2,017,727 | 17.5% |
| Track indexing | 1,771,422 | 15.3% |
| Sector search and headers | 1,678,419 | 14.5% |
| Raw GCR capture | 1,567,895 | 13.6% |
| Frame construction and CRC | 1,544,042 | 13.4% |
| Waiting for the C64 | 28,902 | 0.3% |
| Control | 9,578 | 0.1% |

The 0.2 drive identified useful sectors in physical arrival order, decoded part of the GCR data between disk-byte arrivals, and prepared the next sector while the C64 checked the previous one. The paired KERNAL received two bits per IEC cell in eight-byte words, validated a whole sector, and placed it at its logical offset. The published X64 hardware-loader contract informed the separation of reception and placement. All comparisons used raw PRGs. [Wire and media implementation](../governance/references.md#implemented-wire-and-media-behavior-in-02) · [Public fastloader design discussion](https://www.pagetable.com/111) · [VIC-II DMA and display timing](https://www.cebix.net/VIC-Article.txt)

## Reproduction

To reproduce a historical row, use the matching 0.2 artifacts, symbol files, disk hash and native VICE runtime recorded in the linked evidence. The archived results do not describe the current project output. Retain the same guest clock, drive model, media layout, paired mode and timing interval when comparing a new result.

For the current 0.3 firmware, open [x64/IffyDOS.x64proj](../x64/IffyDOS.x64proj) from the checkout. Its Firmware target uses X64 Native, and the KickAssembler 5 packing target consumes **Payload bytes**. Follow the [current build and patch instructions](../X64-IDE.md) to export and apply the package. Run the [X64U checks](../X64U.md#repeat-the-native-checks) against those generated ROMs and record the saved project revision and IDE build with the new measurements.

No JiffyDOS ROM was disassembled, inspected, copied, or used to build IffyDOS. The project was written from scratch using publicly available documentation as its sole technical reference. JiffyDOS timing comes from published reports. [Clean-room notice](../NOTICE.txt)
