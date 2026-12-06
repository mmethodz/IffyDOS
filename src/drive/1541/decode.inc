; Decode a complete captured sector. The ten-bit alphabet contains only 256
; legal pairs. Zero entries share a rare check with the real encoding of $00.
.macro gcr_store target, table, page, index
    .local valid, invalid
    bne valid
    cpy #index
    bne invalid
    lda rawptr+1
    cmp #(>table)+page
    beq :+
invalid:
    sec
    rts
:   lda #0
valid:
    ldy gcr_output
    sta target,y
.endmacro

gcr_output = $9a
decode_sector:
    lda #0
    sta rawptr
    sta gcr_output
    tax
gcr_next:
    lda lane_a,x
    bne @a
    lda lane0,x
    cmp #$52
    jne gcr_invalid
    lda lane1,x
    and #$c0
    cmp #$80
    jne gcr_invalid
    lda #0
@a:
    ldy gcr_output
    sta decoded,y
    .repeat 2,I
        ldy lane1+65*I,x
        .if I = 0
            lda gcr_page_b,y
            sta rawptr+1
            lda gcr_l4,y
        .else
            lda gcr_page_c,y
            sta rawptr+1
            lda gcr_l6,y
        .endif
        sta group
        ldy lane2+65*I,x
        .if I = 0
            lda gcr_r4,y
        .else
            lda gcr_r2,y
        .endif
        ora group
        tay
        lda (rawptr),y
        gcr_store decoded+1+I,gcr_pairs,1,$4a
    .endrepeat
    lda lane_d,x
    bne gcr_d
    lda lane4,x
    cmp #$4a
    bne gcr_invalid
    lda lane3,x
    and #3
    cmp #1
    bne gcr_invalid
    lda #0
gcr_d:
    ldy gcr_output
    sta decoded+3,y
    inx
    cpx #64
    beq gcr_last
    tya
    clc
    adc #4
    sta gcr_output
    jmp gcr_next
gcr_invalid:
    sec
    rts
gcr_last:
    ; Group 64 supplies byte 255, the sector checksum and the two padding
    ; bytes. Reuse the generic group decoder for this single non-wrapping tail.
    lda lane0+64
    sta scan_data
    lda lane1+64
    sta scan_data+1
    lda lane2+64
    sta scan_data+2
    lda lane3+64
    sta scan_data+3
    lda lane4+64
    sta scan_data+4
    lda #<scan_data
    sta rawptr
    lda #>scan_data
    sta rawptr+1
    lda #<(decoded+256)
    sta destptr
    lda #>(decoded+256)
    sta destptr+1
    lda #1
    sta remain
    jmp decode
; A public disk header is two five-byte GCR groups. Check every symbol,
; including the two padding bytes, using the same ten-bit alphabet as data.
unpack_header:
    lda #0
    sta rawptr
    ldx #0
    sta gcr_output
unpack_header_group:
    ldy rawheader+1,x
    lda gcr_page_a,y
    sta rawptr+1
    ldy rawheader,x
    lda (rawptr),y
    gcr_store header,gcr_left,2,$52
    .repeat 2,I
        ldy rawheader+1+I,x
        .if I = 0
            lda gcr_page_b,y
            sta rawptr+1
            lda gcr_l4,y
        .else
            lda gcr_page_c,y
            sta rawptr+1
            lda gcr_l6,y
        .endif
        sta group
        ldy rawheader+2+I,x
        .if I = 0
            lda gcr_r4,y
        .else
            lda gcr_r2,y
        .endif
        ora group
        tay
        lda (rawptr),y
        gcr_store header+1+I,gcr_pairs,1,$4a
    .endrepeat
    ldy rawheader+3,x
    lda gcr_page_d,y
    sta rawptr+1
    ldy rawheader+4,x
    lda (rawptr),y
    gcr_store header+3,gcr_pairs,1,$4a
    cpx #5
    beq @done
    ldx #5
    lda #4
    sta gcr_output
    jmp unpack_header_group
@done:
    clc
    rts
.include "gcr_tables.inc"
