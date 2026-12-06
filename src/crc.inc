; CRC-16/CCITT-FALSE. seed $ffff, polynomial $1021, no reflection or XOR.
; Input A. The caller supplies crc_lo and crc_hi workspace.
crc_init:
    lda #$ff
    sta crc_lo
    sta crc_hi
    rts
crc_byte:
.if .defined(PROMPT_CRC)
    sty crc_keep_y
    jsr crc_indexed
    ldy crc_keep_y
    rts
crc_keep_y: .byte 0
crc_indexed:
    eor crc_hi
    tay
    and #15
    tax
    tya
    lsr
    lsr
    lsr
    lsr
    tay
    lda crc_lo
    eor crc_low_hi,x
    eor crc_high_hi,y
    sta crc_hi
    lda crc_low_lo,x
    eor crc_high_lo,y
    sta crc_lo
    rts
.elseif .defined(WEDGE)
    ; The stock-BASIC utility shares one 4 KiB RAM window with its workspace.
    eor crc_hi
    sta crc_hi
    jsr crc_nibble
crc_nibble:
    lda crc_hi
    lsr
    lsr
    lsr
    lsr
    tax
    .repeat 4
        asl crc_lo
        rol crc_hi
    .endrepeat
    lda crc_lo
    eor crc_table_lo,x
    sta crc_lo
    lda crc_hi
    eor crc_table_hi,x
    sta crc_hi
    rts
.else
    eor crc_hi
    tax
    lda crc_lo
    eor crc_table_hi,x
    sta crc_hi
    lda crc_table_lo,x
    sta crc_lo
    rts
.endif
.macro crc_table high, upper_nibble
    .local value
.if .defined(PROMPT_CRC)
    .local tc_count,tc_shift,tc_steps
    tc_count=16
    tc_shift=8+4*upper_nibble
    tc_steps=8
.elseif .defined(WEDGE)
    .local tc_count,tc_shift,tc_steps
    tc_count=16
    tc_shift=12
    tc_steps=4
.else
    .local tc_count,tc_shift,tc_steps
    tc_count=256
    tc_shift=8
    tc_steps=8
.endif
    .repeat tc_count,I
        value .set I << tc_shift
        .repeat tc_steps
            .if value & $8000
                value .set ((value << 1) ^ $1021) & $ffff
            .else
                value .set (value << 1) & $ffff
            .endif
        .endrepeat
        .if high
            .byte >value
        .else
            .byte <value
        .endif
    .endrepeat
.endmacro
.ifdef PROMPT_CRC
crc_low_lo:  crc_table 0,0
crc_low_hi:  crc_table 1,0
crc_high_lo: crc_table 0,1
crc_high_hi: crc_table 1,1
.else
crc_table_lo: crc_table 0,0
crc_table_hi: crc_table 1,0
.endif
