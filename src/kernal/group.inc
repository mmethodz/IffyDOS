spill_header = $cfe0
; Each sample's low six bits reflect the same CIA port latch. XOR lets
; the next two disk bits be merged directly into the running byte.
display_saved = $cff0          ; previous VIC control, valid only if DEN was cleared
visible_requested = $cff1
blank_transfer = $cff2
group_xor = peerstate+248
group_limit = peerstate+249
group_cursor = peerstate+250
group_tv = peerstate+251
pal_extra_cycles = %01010010  ; one extra delay cycle after bytes 1, 4 and 6
group_video_standard:
    lda #0
    sta display_saved
    sta blank_transfer
    sta group_tv
    lda $d011
    and #$7f                  ; firmware's raster compare is below line 256
    tax
    and #$10
    beq @blank
    lda visible_requested
    bne @low
    stx display_saved
    txa
    and #$ef
    sta $d011
@blank:
    inc blank_transfer
@low:
    bit $d011
    bmi @low
@high:
    bit $d011
    bpl @high
@tail:
    lda $d012
    cmp #16
    bcs @pal
    bit $d011
    bmi @tail
    dec group_tv
@pal:
.ifdef STOCK_PATCH
    ; The resident runs from RAM. Select the delays once per LOAD so PAL and
    ; NTSC share one receiver and always sample at the original cycle offsets.
    ldx #8
@delay:
    ldy word_gap_offsets,x
    lda #$ea                 ; two NOPs: four cycles on NTSC
    bit group_tv
    bmi :+
    lda pal_gap_opcodes,x    ; LDA #$ea: two cycles, BIT $ea: three
:   sta word_first_gap,y
    dex
    bpl @delay
.endif
    rts
group_receive:
    ; The drive holds READY across a video DMA row with a bounded timeout.
    ldx #0
@wait:
    bit $dd00
    bpl @ready
    dex
    bne @wait
    sec
    rts
@ready:
    lda blank_transfer
    bne @go
    bit $d011
    bmi @go
    lda $d012
    cmp #38
    bcc @go
    cmp #249
    bcs @go
    sec
    sbc $d011
    and #7
    bne @ready
    ; The raster read and following control decisions cost more than the
    ; pre-DMA portion of this line. On a bad line the VIC stalls the C64
    ; before the request can be issued. Keep the original line observation.
@go:
.ifdef STOCK_PATCH
    jmp receive_word_ram
.else
    bit group_tv
    bmi receive_ntsc
    jmp receive_pal
.endif

.macro receive_word ntsc
    .local wait_sync, start
    lda wire_latch
    ora #$10
    sta $dd00
    ldx #0
wait_sync:
    .repeat 10
        bit $dd00
        bmi start
    .endrepeat
    dex
    bne wait_sync
    sec
    rts
start:
    lda wire_latch
    sta $dd00
.ifdef STOCK_PATCH
    nop
    nop
word_first_gap:
    nop
    nop
.else
    .repeat 3 + ntsc
        nop
    .endrepeat
.endif
    .repeat 8,B
        lda $dd00
        .repeat 3
            lsr
            lsr
            nop
            eor $dd00
        .endrepeat
        sta hdr+B,y
        .if .defined(STOCK_PATCH)
.ident(.sprintf("word_gap_%u", B)):
            nop
            nop
        .elseif ntsc
            nop
            nop
        .elseif pal_extra_cycles & (1 << B)
            bit $ea             ; spread three extra PAL cycles over the word
        .else
            nop
        .endif
    .endrepeat
    clc
    rts
.endmacro
.ifdef STOCK_PATCH
receive_word_ram: receive_word 0
word_gap_offsets:
    .byte 0
    .repeat 8,B
        .byte .ident(.sprintf("word_gap_%u", B)) - word_first_gap
    .endrepeat
pal_gap_opcodes:
    .byte $a9                ; initial LDA immediate
    .repeat 8,B
        .if pal_extra_cycles & (1 << B)
            .byte $24        ; BIT zero page
        .else
            .byte $a9        ; LDA immediate
        .endif
    .endrepeat
.else
receive_ntsc: receive_word 1
receive_pal: receive_word 0
.endif
group_receive_end:
