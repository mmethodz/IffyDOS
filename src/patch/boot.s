; Stage one runs in the 192-byte cassette buffer after drive identification.
; Stock DOS supplies the C64 receiver through its ordinary M-R command.
.setcpu "6502"
.ifdef X64U
.include "bootfast.inc"
.else
.segment "CODE"
    .byte "M-R",$00,$bf,$c0
    jsr finish
    lda $98                  ; do not change drive mode with open logical files
    beq :+
    rts
:
    lda $0331                ; a LOAD hook already owns this RAM window
    cmp #$c0
    bcc :+
    cmp #$d0
    bcs :+
    rts
:
    lda #$ff
    sta crc
    sta crc+1
next:
    lda #6
    ldx #<read_command
    ldy #>read_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs done
    ldx #15
    jsr $ffc6
    bcs finish
    ldy #0
read:
    jsr $ffcf
destination:
    sta $c000,y
    eor crc+1
    sta crc+1
    ldx #8
bitloop:
    asl crc
    rol crc+1
    bcc :+
    lda crc
    eor #$21
    sta crc
    lda crc+1
    eor #$10
    sta crc+1
:   dex
    bne bitloop
    iny
    cpy #32
    beq advance
    lda $90
    beq read
    bne finish
advance:
    jsr finish
    lda destination+1
    clc
    adc #32
    sta destination+1
    sta read_command+3
    bcc next
    inc read_command+4
    inc destination+2
    lda destination+2
    cmp #$cf
    bne next
    lda crc
    cmp #<RESIDENT_CRC
    bne done
    lda crc+1
    cmp #>RESIDENT_CRC
    bne done
    jmp $c000
finish:
    jsr $ffcc
    lda #15
    jmp $ffc3
done:
    rts
read_command: .byte "M-R",$00,$b0,32
crc: .word 0
.endif
