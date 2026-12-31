; Copyright Siteledger Solutions, 2026
; Original receiver-paced bootstrap with four two-bit symbols per byte.
; Both processors use 15-cycle symbol cells after the ready/request handshake.
crc = $fb
latch = $fd
latch_xor = $fe
finish = $e4a4               ; the patched KERNAL's existing CLRCHN/CLOSE helper
.segment "CODE"
    .byte "M-R",$00,$bf,$fa
    jsr finish
    php
    lda $d011
    and #$7f                 ; bit 7 reads raster position, not the compare latch
    pha
    and #$ef
    sta $d011
@dma_finished:
    bit $d011                ; finish this frame's latched display DMA first
    bpl @dma_finished
    lda #6
    ldx #<read_command
    ldy #>read_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs open_failed
    ldx #15
    jsr $ffc6
    bcs open_failed
    sei
    lda $dd00
    and #7
    sta latch
    sta $dd00
    lsr
    lsr
    eor latch
    sta latch_xor
    lda $02a6
    beq :+
    lda #$a9
    sta sample_gap
:
    lda #$ff
    sta crc
    sta crc+1
next:
    ldx #0
@ready:
    bit $dd00
    bpl request_byte
    dex
    bne @ready
open_failed:
    jmp failed
request_byte:
    lda latch
    ora #$10
    sta $dd00
@ack:
    bit $dd00
    bmi @sample
    dex
    bne @ack
    beq failed
@sample:
    lda latch
    sta $dd00
    bit $ea                  ; zero-page latch load saves one cycle above
    nop
sample_gap:
    nop
    nop
    lda $dd00
    .repeat 3
        lsr
        lsr
        pha
        pla
        eor $dd00
    .endrepeat
    eor latch_xor
destination:
    sta $c000
    eor crc+1
    sta crc+1
    .repeat 4
        lsr
    .endrepeat
    eor crc+1
    sta crc+1               ; x = (old high XOR byte) XOR its high nibble
    .repeat 5
        asl
    .endrepeat
    eor crc+1
    tax                     ; new low = x XOR (x << 5)
    lda crc+1
    lsr
    lsr
    lsr
    eor crc                 ; old low XOR (x >> 3)
    sta crc
    lda crc+1
    .repeat 4
        asl
    .endrepeat
    eor crc                 ; new high also includes (x << 4)
    sta crc+1
    stx crc
    inc destination+1
    bne next
    inc destination+2
    lda destination+2
    cmp #$cf
    bne next
    lda crc
    cmp #<RESIDENT_CRC
    bne failed
    lda crc+1
    cmp #>RESIDENT_CRC
    bne failed
    pla
    sta $d011
    plp
    jsr finish
    jmp $c000
failed:
    pla
    sta $d011
    plp
    jmp finish
read_command: .byte "M-R",$00,$b0,$ff
