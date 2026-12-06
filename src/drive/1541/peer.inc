; SA14 read-only identification and sequenced read grants.
reply = $0680
frame = $0700
token = $34
sequence = $36
requested = $38
session = $3b
crc_lo = $3c
crc_hi = $3d
resp_len = $3e
framepos = $3f
last_done = $41
nonce = $0420           ; temporary only during identify, before any sector I/O
.include "crc.inc"
control_open:
    lda rxlen
    cmp #7
    jcc @regular
    lda rxname
    cmp #'I'
    jne @regular
    lda rxname+1
    cmp #'F'
    jne @regular
    ldx rxlen
    lda rxname-4,x
    cmp #','
    jne @regular
    lda rxname-3,x
    cmp #'P'
    jne @regular
    lda rxname-2,x
    cmp #','
    jne @regular
    lda rxname-1,x
    cmp #'R'
    jne @regular
    lda rxname+2
    cmp #'Q'
    bne @token
    cpx #15
    bne @bad
    ldx #3
@validate:
    jsr hex_digit
    bcs @bad
    cpx #11
    bne @validate
    inc session
    lda session
    eor rxname+8
    sta token
    lda rxname+5
    eor #$ab
    sta token+1
    lda #0
    sta grant
    sta last_done
    lda #1
    bne @kind
@token:
    lda session
    beq @bad
    ldx #3
    jsr hex_byte
    bcs @bad
    cmp token+1
    bne @bad
    jsr hex_byte
    bcs @bad
    cmp token
    bne @bad
    lda rxname+2
    cmp #'G'
    bne @block
    lda rxlen
    cmp #11
    bne @bad
    lda #2
    bne @kind
@block:
    lda rxlen
    cmp #15
    bne @bad
    jsr hex_byte
    bcs @bad
    sta requested+1
    jsr hex_byte
    bcs @bad
    sta requested
    lda rxname+2
    cmp #'B'
    bne @done
    lda #3
    bne @kind
@done:
    cmp #'D'
    bne @bad
    lda #4
    bne @kind
@bad:
    lda #6
@kind:
    sta control_kind
    clc
    rts
@regular:
    lda #0
    sta control_kind
    sec
    rts
hex_digit:
    lda rxname,x
    inx
    cmp #'0'
    bcc @bad
    cmp #('9'+1)
    bcc @digit
    cmp #'A'
    bcc @bad
    cmp #('F'+1)
    bcs @bad
    sbc #6               ; carry clear from CMP above, subtract seven
@digit:
    and #15
    clc
    rts
@bad:
    sec
    rts
hex_byte:
    jsr hex_digit
    bcs @ret
    asl
    asl
    asl
    asl
    sta framepos
    jsr hex_digit
    bcs @ret
    ora framepos
    clc
@ret:
    rts
control_talk:
    lda control_kind
    cmp #5
    jeq fast_transmit
    cmp #1
    bne @grant
    ldx #7
@echo:
    lda rxname+3,x
    sta reply+4,x
    dex
    bpl @echo
    lda #'I'
    sta reply
    lda #'F'
    sta reply+1
    lda #'Q'
    sta reply+2
    lda #1
    sta reply+3
    lda token
    sta reply+12
    lda token+1
    sta reply+13
    lda #128
    sta reply+14
    lda #3
    sta reply+15
    ldy #16
    jmp @seal
@grant:
    cmp #2
    bne @block
    lda active
    jne @invalid
    lda stream
    cmp #1
    jne @invalid
    lda filename
    cmp #'$'
    jeq @invalid
    jsr prepare_stream
    jcs @invalid
    lda #1
    sta grant
    lda #0
    sta last_done
    sta cached
    sta sequence
    sta sequence+1
    sta frame+6
    sta frame+7
    sta frame+8
    lda #'G'
    bne @receipt
@block:
    cmp #3
    bne @done
    lda grant
    beq @invalid
    jsr fetch_frame
    bcs @invalid
    lda #'B'
    bne @receipt
@done:
    cmp #4
    bne @invalid
    lda requested
    cmp sequence
    bne @invalid
    lda requested+1
    cmp sequence+1
    bne @invalid
    lda last_done
    bne @confirm
    lda grant
    beq @invalid
    lda frame+1
    and #1
    beq @invalid
    lda #0
    sta grant
    inc last_done
@confirm:
    lda #'D'
    bne @receipt
@invalid:
    lda #6
    sta control_kind
    lda #'?'
@receipt:
    sta reply+1
    lda #'I'
    sta reply
    lda #1
    sta reply+2
    lda token
    sta reply+3
    lda token+1
    sta reply+4
    lda sequence
    sta reply+5
    lda sequence+1
    sta reply+6
    lda #128
    sta reply+7
    ldy #8
@seal:
    sty resp_len
    jsr crc_init
    ldy #0
@sum:
    lda reply,y
    jsr crc_byte
    iny
    cpy resp_len
    bne @sum
    lda crc_lo
    sta reply,y
    iny
    lda crc_hi
    sta reply,y
    sty resp_len
    lda #0
    sta replypos
    sta last
@send:
    ldx replypos
    cpx resp_len
    bne :+
    inc last
:   lda reply,x
    jsr transmit
    inc replypos
    lda last
    beq @send
    lda control_kind
    cmp #3
    bne @finished
    lda #5
    sta control_kind
@finished:
    jmp talk_finished
fetch_frame:
    lda requested
    cmp sequence
    bne @advance
    lda requested+1
    cmp sequence+1
    bne @advance
    lda cached
    beq @fill
    clc
    rts
@advance:
    lda cached
    jeq @bad
    lda frame+1
    jne @bad
    lda sequence
    clc
    adc #1
    cmp requested
    jne @bad
    ldx sequence+1
    cmp #0
    bne :+
    inx
:   cpx requested+1
    jne @bad
    sta sequence
    stx sequence+1
    lda frame+6
    clc
    adc frame+9
    sta frame+6
    bcc @fill
    inc frame+7
    bne @fill
    inc frame+8
@fill:
    lda #0
    sta framepos
    sta frame+1
    sta last
@byte:
    jsr next_stream_byte
    bcs @bad
    ldx framepos
    sta frame+10,x
    inc framepos
    lda last
    bne @eof
    lda framepos
    cmp #128
    bne @byte
    beq @header
@eof:
    lda #1
    sta frame+1
@header:
    lda #1
    sta frame
    lda token
    sta frame+2
    lda token+1
    sta frame+3
    lda sequence
    sta frame+4
    lda sequence+1
    sta frame+5
    lda framepos
    sta frame+9
    clc
    adc #10
    sta framepos
    jsr crc_init
    ldy #0
@crc:
    lda frame,y
    jsr crc_byte
    iny
    cpy framepos
    bne @crc
    lda crc_lo
    sta frame,y
    iny
    lda crc_hi
    sta frame,y
    lda #1
    sta cached
    clc
    rts
@bad:
    sec
    rts
; Receiver holds CLK while it gives up DATA from the ordinary TALK turnaround.
; A DATA acknowledgement and a released CLK form the private handover.
fast_transmit:
    drive_wait 1,0
fast_offer:
    lda #2
    sta port
    drive_wait 4,0
    lda #0
    sta port
    jsr delay_80
    ldy #0
fast_tx_byte:
    lda frame,y
    sta wirevalue
    lda #8
    sta wirebits
fast_tx_bit:
    lsr wirevalue
    bcs fast_one
    lda #8
    sta port
    ldx #0
fast_zero_ack:
    lda port
    jmi fast_aborted
    and #1
    bne fast_zero_release
    dex
    bne fast_zero_ack
    jeq fast_aborted
fast_zero_release:
    lda #0
    sta port
    ldx #0
fast_zero_idle:
    lda port
    bmi fast_aborted
    and #1
    beq fast_next
    dex
    bne fast_zero_idle
    beq fast_aborted
fast_one:
    lda #2
    sta port
    ldx #0
fast_one_ack:
    lda port
    bmi fast_aborted
    and #4
    bne fast_one_release
    dex
    bne fast_one_ack
    beq fast_aborted
fast_one_release:
    lda #0
    sta port
    ldx #0
fast_one_idle:
    lda port
    bmi fast_aborted
    and #4
    beq fast_next
    dex
    bne fast_one_idle
    beq fast_aborted
fast_next:
    dec wirebits
    bne fast_tx_bit
    iny
    tya
    sec
    sbc #12
    bcc fast_tx_byte
    cmp frame+9
    bcc fast_tx_byte
    ; A validated non-final frame can authorize its successor with one held
    ; CLK request. ATN always returns to ordinary IEC and permits exact replay.
    lda frame+1
    bne fast_aborted
    ldy #0
    ldx #0
fast_request:
    lda port
    jmi attention
    and #4
    bne fast_prepare
    dex
    bne fast_request
    dey
    bne fast_request
    beq fast_aborted
fast_prepare:
    lda sequence
    clc
    adc #1
    sta requested
    lda sequence+1
    adc #0
    sta requested+1
    jsr fetch_frame
    bcs fast_aborted
    jmp fast_offer
fast_aborted:
    lda #0
    sta port
    sta outbits
    lda #3
    sta control_kind
    jmp wait_attention
