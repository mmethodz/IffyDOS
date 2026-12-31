// Copyright Siteledger Solutions, 2026
// IffyDOS - KickAssembler 5 packing target
// Input is the Firmware target's Payload bytes, assembled at execution addresses.
// Both models share one resident. Only the drive, bootstrap and KERNAL spans vary.
.const BASE = $033c
.var blob = LoadBinary("payload.bin")

// CRC-16/CCITT over the resident in storage order, including all padding.
// The installer runs at $033c but is stored at resident offset $0e00.
.var crc = $ffff
.for (var index=0; index<$0f00; index++) {
    .var address = $c000+index
    .if (index >= $0e00 && index < $0ec0) {
        .eval address = $033c+index-$0e00
    }
    .if (index >= $0ec0) {
        .eval address = $cec0+index-$0ec0
    }
    .var value = (crc >> 8) ^ blob.getData(address-BASE)
    .eval value = value ^ (value >> 4)
    .eval crc = ((crc << 8) ^ (value << 12) ^ (value << 5) ^ value) & $ffff
}
// The firmware puts operand addresses in the spare bytes after the bootstrap.
.var crcLowOperand = layout.getData($cffa-BASE) + 256*layout.getData($cffb-BASE)
.var crcHighOperand = layout.getData($cffc-BASE) + 256*layout.getData($cffd-BASE)

// SYS 2061 returns immediately. The PRG transports the package for the writer.
*=$0801
.byte $0b,$08,$0a,$00,$9e,$32,$30,$36,$31,$00,$00,$00
*=$080d
start:
    rts
package:
// IFFY, format (1 mirrored, 2 expanded), three KERNAL spans, then a 16 KiB bank.
.byte $49,$46,$46,$59,formatId
kernal_spans:
.fill 7, layout.getData(i+$e429-BASE)
.fill 57, layout.getData(i+$e473-BASE)
.fill 28, layout.getData(i+$e4b7-BASE)
drive_bank:
.fill $3000, layout.getData(i+$8000-BASE)
resident:
.fill $0e00, blob.getData(i+$c000-BASE)
tape:
.fill $00c0, blob.getData(i+$033c-BASE)
welcome:
.fill $0040, blob.getData(i+$cec0-BASE)
bootstrap:
.for (var index=0; index<stageSize; index++) {
    .var value = layout.getData(index+stageBase-BASE)
    .if (stageBase+index == crcLowOperand) {
        .eval value = crc & $ff
    }
    .if (stageBase+index == crcHighOperand) {
        .eval value = crc >> 8
    }
    .byte value
}
.if (formatId == 1) {
    .word $8000,$8000,$8000
} else {
    .fill $100-stageSize, $ff
}
