; Eight bytes between receiver-paced word boundaries. DATA held low means ready.
; The C64 requests the word on CLK. Raising DATA establishes the timing origin.
fast_group_send:
    jsr delay_28
    lda #34
    sta word_count
    lda #0
    sta word_spill
    tay
@word:
    lda #2
    sta port
    lda #4
    ldx #0
@request:
    bit port
    jmi fast_aborted
    bne @start
    dex
    bne @request
    jmp fast_aborted
@start:
    lda #0
    sta port
    ldx frame,y
    .repeat 4
        nop
    .endrepeat
    .repeat 8, B
        .repeat 4, P
            lda dibits+P*256,x
            sta port
            .if (P = 3) .and (B < 7)
                ldx frame+B+1,y
            .elseif P = 3
                nop
                nop
            .else
                nop
            .endif
        .endrepeat
    .endrepeat
    ; Hold the last symbol past the last receiver sample.
    nop
    nop
    nop
    nop
    lda #0
    sta port
    dec word_count
    beq @done
    tya
    clc
    adc #8
    tay
    jne @word
    jsr swap_spill
    inc word_spill
    jmp @word
@done:
    lda word_spill
    beq :+
    jsr swap_spill
:   jmp fast_frame_sent
swap_spill:
    ldx #15
@swap:
    lda frame,x
    pha
    lda frame+256,x
    sta frame,x
    pla
    sta frame+256,x
    dex
    bpl @swap
    rts
