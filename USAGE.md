# Trying IffyDOS 0.2

IffyDOS is a development build for an emulated C64 and 1541. Its C64 ROM boots into the IffyDOS command prompt. For Commodore BASIC V2, use the stock-based X64 IDE patch kit or the RAM utility on the supplied disk. The patch kit adds F1 directory browsing and LOAD shortcuts directly to the BASIC prompt. [Stock-based patch guide in the source checkout](https://github.com/mmethodz/IffyDOS/blob/main/PATCHING.md)

No JiffyDOS ROM was disassembled, inspected, copied, or used to build IffyDOS. IffyDOS was written from scratch using publicly available documentation as its sole technical reference. Version 0.2 draws on the staging and validation described in the original Web64/X64 hardware loader documentation. On the same 177-block image in X64 IDE's NTSC 1541-II, the median paired LOAD fell from 88.94 seconds in 0.1 to 11.93 seconds in 0.2. Type `ABOUT` for the on-machine provenance summary. The full disclaimer and the IffyDOS Noncommercial License 1.0 accompany the ROMs. [Packaged notice](NOTICE.txt) · [License](LICENSE)

Copyright Siteledger Solutions, 2026 applies to IffyDOS. Commodore BASIC retains its original copyright.

## Start the paired ROMs

Extract the ZIP. Give a fresh C64 emulator session the following settings. In X64 IDE the consumer contract is in `manifest.json`. The shipped native emulator accepts these settings at launch. A one-click preset in the IDE interface is a separate integration.

| Setting | Value |
| --- | --- |
| C64 KERNAL | `iffydos-kernal-standard.rom` or the KERNAL for your keyboard |
| C64 character ROM | The matching `iffydos-chargen-*.rom` for national characters. The standard KERNAL can also use your existing C64 character ROM. |
| Unit 8 | 1541 or 1541-II, True Drive Emulation enabled, device 8 KERNAL traps disabled |
| Drive DOS ROM | `iffydos-1541.rom` in the slot for the selected model |
| Disk in unit 8 | `iffydos-test.d64` |

For standalone VICE, this example boots the Finnish/Swedish pair from the extracted directory. It applies the settings to this invocation.

```text
x64sc -default -kernal iffydos-kernal-fi-sv.rom -chargen iffydos-chargen-fi-sv.rom -drive8type 1541 -drive8truedrive +trapdevice8 -dos1541 iffydos-1541.rom -8 iffydos-test.d64
```

For a 1541-II, use `-drive8type 1542` and `-dos1541II iffydos-1541.rom` in that command. If `!PAIR 8` prints `STANDARD IEC`, check the drive model, its matching ROM slot, and the true-drive and trap settings. A stock drive ROM uses ordinary IEC.

At the prompt, type the following lines. The directory comes from the mounted disk. The last line executes the six-byte example and turns the border yellow.

```text
@$
!PAIR 8
%HELLO
SYS51200
```

`!PAIR 8` prints `IFFYDOS PEER` for a verified peer. The paired replacement KERNAL temporarily blanks the display during a foreground LOAD and restores it when the operation returns. Use `!VISIBLE 8` to keep the picture on during paired transfers. Active sprites or raster interrupts select ordinary IEC. Foreground blanking assumes the standard KERNAL raster-compare high bit. Applications that program their own raster compare while its interrupt is masked can use `!VISIBLE 8`. The BASIC RAM utility keeps the display on and uses its own smaller frame receiver. An unpaired unit uses conventional IEC. `!OFF` returns the session to conventional reads. `@` reads the last drive status. `@#8` selects a verified default device. `!DOS 8,"I"` and `@I` send the literal initialize command. `/NAME` loads at the BASIC program start and `%NAME` uses the address in the PRG header. In the DOS prompt, F1 lists the directory and F3 starts a `/filename` command.

## Use stock BASIC V2

Keep the existing C64 KERNAL, BASIC ROM and character ROM. Select the IffyDOS drive image and attach the test disk as above. Start at a fresh BASIC prompt.

```text
LOAD"IFFYBOOT",8
RUN
!PAIR 8
EXIT
LOAD"IFFYTEST",8,1
```

`RUN` starts the utility. `EXIT` returns to BASIC with the negotiated LOAD hook installed. The last line is an ordinary BASIC statement and loads the verified 16 KiB test pattern at $2000. To remove the hook, enter `SYS49152`, then `!OFF` and `EXIT`. The launcher occupies BASIC program space when loaded. The utility uses the $C000–$CFFF machine-code area. Cold boot restores the original vectors. The replacement KERNAL has its own DOS prompt and uses $CE00–$CFFF for its workspace.

## Choose a keyboard

Select one of the guest ROM pairs. The host keyboard binding selects the physical C64 switch that a PC key presses. X64 IDE's native input API and a real C64 keyboard both reach the guest's keyboard matrix. The ROMs define the resulting bytes and glyphs.

| Guest profile | Tested switch positions or combinations |
| --- | --- |
| `fi-sv`, Finnish / Swedish Scandic | The standard C64 positions labelled `@`, `;`, `:` produce Å, Ä, Ö. Commodore + the Ä position produces Ø. Shift produces the lowercase national letter, including with Commodore held. |
| `da`, Danish | The `:`, `;`, `@` positions produce Æ, Ø, Å. |
| `no`, Norwegian | The same three positions produce Ø, Æ, Å. |
| `de`, German | QWERTZ, with Ö, Ä, Ü on the three punctuation positions. Commodore + S gives ß. |
| `pl`, Polish Programmers | Commodore + A/C/E/L/N/O/S/X/Z gives Ą/Ć/Ę/Ł/Ń/Ó/Ś/Ź/Ż. Add Shift for lowercase. |
| `fr`, French (France) | AZERTY, shifted digits, É/È/Ç/À on the number row and Commodore + U for Ù. |
| `standard`, US / UK English | Shared C64 guest key positions, including the dedicated pound-sign position. Select a host binding to suit the physical PC keyboard. |

These are IffyDOS layouts. Exact historical national ROM byte values and individual keycap revisions remain unqualified. The national glyphs occupy otherwise graphical positions in both character banks. Disk filenames preserve the bytes supplied by the host. A different character ROM may show different symbols for the same bytes.

## Current support

The replacement drive reads 35-track D64 media through its 1541 controller, serves PRGs and directories, and reports write protection. Standard SAVE and VERIFY were tested against a stock emulated 1541 on a disposable disk. SAVE in the command prompt saves the last program loaded at the BASIC start address. The drive provides one ordinary file stream at a time plus its control and status channels.

The full BASIC V2 replacement-KERNAL compatibility suite, SEQ/REL writing, cassette services, arbitrary third-party loaders, and 1571/1581 drive ROMs remain future work. VICE's emulated 1541 and 1541-II were exercised. Real C64 Ultimate ROM slots, PAL/NTSC timing on physical hardware and multi-device cable timing await hardware qualification.

## Physical Commodore 64 Ultimate

The supplied ROMs are candidates for an owner-selected hardware trial. Record the board edition, installed firmware and current ROM selections first. Use the manual for that edition to identify its recovery procedure and the host and drive selectors. Choose a full emulated 1541 drive for the paired protocol, assign one device to address 8, and use a disposable image. The family documentation describes a temporary drive ROM load and also a menu action that copies a drive ROM into internal flash. The host KERNAL's installation and recovery route must be confirmed on the particular board before installing it. A temporary drive selection and a permanent host installation are separate owner decisions. [Commodore manuals](https://commodore.net/downloads/) · [Drive ROM selection](https://1541u-documentation.readthedocs.io/en/latest/howto/mm_drive.html#selecting-drive-roms) · [Ultimate REST API](https://1541u-documentation.readthedocs.io/en/master/api/api_calls.html)
