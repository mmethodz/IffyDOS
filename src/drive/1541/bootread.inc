; Copyright Siteledger Solutions, 2026
; A host-only reset can leave the drive running IffyDOS. Serve the same
; immutable bootstrap and receiver that stock DOS reads from this expansion.
closing_channel:
    lda cur_sa
    cmp #15
    bne :+
    ldx #0
    stx boot_length          ; discard any unfinished command-channel reply
:   rts

boot_command:
    lda #0
    sta boot_length
    lda rxname
    cmp #'M'
    bne @other
    lda rxname+1
    cmp #'-'
    bne @other
    lda rxlen
    cmp #5
    bne @read
    lda rxname+2
    cmp #'E'
    bne @other
    lda rxname+3
    bne @other
    lda rxname+4
    cmp #$80
    beq @restart
@other:
    sec
    rts
@restart:
    jmp reset                ; the sole entry is our own drive cold start
@read:
    cmp #6
    bne @other
    lda rxname+2
    cmp #'R'
    bne @other
.ifdef X64U
    ; Only the stage and the framed transfer request have a zero low byte.
    lda rxname+3
    bne @other
    ldx rxname+4
    lda #$fa
    cpx #$bf
    beq @length
    cpx #$b0
    bne @other
    lda #$ff
.else
    lda rxname+4
    cmp #$bf
    beq @stage
    bcs @other
    cmp #$b0
    bcc @other
    lda rxname+3
    and #31
    bne @other
    lda #32                  ; aligned receiver chunks in $B000..$BEFF
    bne @length
@stage:
    lda rxname+3
    bne @other
    lda #$c0                 ; the 192-byte stage at $BF00
.endif
@length:
    cmp rxname+5
    bne @other
    sta boot_length
    lda rxname+3
    sta boot_pointer
    lda rxname+4
    sta boot_pointer+1
    clc
    rts

talk_boot_rom:
.ifdef X64U
    lda boot_length
    cmp #$ff
    beq boot_fast_send
.endif
    ldy replypos
    iny
    cpy boot_length
    bne :+
    inc last
:   dey
    lda (boot_pointer),y
    jsr transmit
    inc replypos
    lda last
    beq talk_boot_rom
    lda #0
    sta boot_length
    jmp talk_finished
.ifdef X64U
boot_fast_send:
    lda #0
    sta boot_pointer
    tay
    lda #$b0
    sta boot_pointer+1
@byte:
    lda (boot_pointer),y
    sta frame
    lda #2
    sta port
    lda #4
    ldx #0
@request:
    bit port
    bmi @abort
    bne @start
    dex
    bne @request
@abort:
    jmp idle
@start:
    lda #0
    sta port
    ldx frame
    .repeat 4
        nop
    .endrepeat
    .repeat 4,P
        lda dibits+P*256,x
        sta port
        pha
        pla
    .endrepeat
    nop
    nop
    nop
    nop
    lda #0
    sta port
    inc boot_pointer
    bne @byte
    inc boot_pointer+1
    lda boot_pointer+1
    cmp #$bf
    bne @byte
    jmp idle                 ; leave CLK released until the host's next ATN
.endif
