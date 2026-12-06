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
    bit group_tv
    bmi receive_ntsc
    jmp receive_pal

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
    .repeat 3 + ntsc
        nop
    .endrepeat
    .repeat 8,B
        lda $dd00
        .repeat 3
            lsr
            lsr
            nop
            eor $dd00
        .endrepeat
        sta hdr+B,y
        .if ntsc
            nop
            nop
        .elseif B = 1 .or B = 4 .or B = 6
            bit $ea             ; spread three extra PAL cycles over the word
        .else
            nop
        .endif
    .endrepeat
    clc
    rts
.endmacro
receive_ntsc: receive_word 1
receive_pal: receive_word 0
group_receive_end:
