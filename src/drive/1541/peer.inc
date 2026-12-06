; SA14 read-only identification and sequenced read grants.
reply = $06a0
.export frame, previous_frame, previous_extra, shadow_valid, replaying
.export sequence, requested, grant_command, cached, decoded, lane0, lane_a, lane_d
previous_frame = $0610
shadow_valid = $ab
replaying = $ac
frame = $0500
previous_extra = $0450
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
    beq @mode
    cmp #'T'
    bne @block
@mode:
    sta grant_command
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
    lda #2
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
    .ifdef DRIVE_PROFILE
        jsr profile_begin
    .endif
    node 0
    jsr prepare_stream
    jcs @invalid
    jsr burst_start
    jcs @invalid
    lda #1
    sta grant
    lda #0
    sta last_done
    sta cached
    sta shadow_valid
    sta replaying
    sta sequence
    sta sequence+1
    sta frame+6
    sta frame+7
    sta frame+8
    lda grant_command
    bne @receipt
@block:
    cmp #3
    bne @done
    lda grant
    beq @invalid
    jsr requested_frame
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
    node 0
    .ifdef DRIVE_PROFILE
        lda #0
        sta profile_active
    .endif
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
    ldx sequence
    lda sequence+1
    ldy control_kind
    cpy #3
    bne :+
    ldx requested
    lda requested+1
:   stx reply+5
    sta reply+6
    lda #128
    sta reply+7
    ldy #8
@seal:
.ifdef DRIVE_PROFILE
    lda control_kind
    cmp #4
    bne :+
    ldx #0
@stats:
    lda profile_totals,x
    sta reply+8,x
    inx
    cpx #32
    bne @stats
    ldy #40
:
.endif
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
requested_frame:
    lda replaying
    beq :+
    jsr swap_frames
    dec replaying
:   lda shadow_valid
    beq fetch_frame
    lda requested
    cmp previous_frame+4
    bne fetch_frame
    lda requested+1
    cmp previous_frame+5
    bne fetch_frame
    jsr swap_frames
    inc replaying
    clc
    rts
swap_frames:
    ldx #139
@swap:
    lda frame,x
    ldy previous_frame,x
    sta previous_frame,x
    tya
    sta frame,x
    dex
    cpx #$ff
    bne @swap
    lda grant_command
    cmp #'T'
    bne @exit
    ldx #125
@more:
    lda frame+140,x
    ldy previous_extra,x
    sta previous_extra,x
    tya
    sta frame+140,x
    dex
    bpl @more
@exit:
    rts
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
    lda grant_command
    cmp #'T'
    beq @sector
    lda piece
    bne @sector
    lda sector_bytes
    cmp #129
    bcc @sector
    inc piece
    bne @fill
@sector:
    jsr burst_next_sector
    jcs frame_media_error
@fill:
    lda #0
    sta frame+1
    sta frame+7
    lda ordinal_now
    sta frame+6
    lda piece
    sta frame+8
    ldx #0
    lda sector_bytes
    ldy grant_command
    cpy #'T'
    beq @final_piece
    ldy piece
    beq @first
    ldx #128
    sec
    sbc #128
    bne @final_piece
@first:
    cmp #129
    bcc @final_piece
    lda #128
    bne @copy
@final_piece:
    ldy batch_left
    bne @copy
    ldy batch_track
    bne @copy
    inc frame+1
@copy:
    node 4
    sta framepos
    ldy grant_command
    cpy #'T'
    beq @header
    and #$f8
    sta wirebits
    ldy #0
    beq @group_test
@copy_eight:
    .repeat 8,I
        lda legacy_data+I,x
        sta frame+10+I,y
    .endrepeat
    txa
    clc
    adc #8
    tax
    tya
    clc
    adc #8
    tay
@group_test:
    cpy wirebits
    bne @copy_eight
@byte:
    cpy framepos
    beq @header
    lda legacy_data,x
    sta frame+10,y
    inx
    iny
    bne @byte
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
    ; Common sector lengths stay in a straight-line CRC loop; no lookup or
    ; padding assumption depends on file contents.
    lda #$ff
    ldx #$ff
    .repeat 10,I
        eor frame+I
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    ldy #0
    cpy framepos
    jeq @seal_crc
.ifdef STOCK_PATCH
    ; This bank also carries the host receiver. Reuse an eight-byte CRC loop
    ; for each group and the common tail for the last zero to seven bytes.
    sty wirebits
    sta crc_hi
    lda framepos
    and #$f8
    sta stock_crc_limit
    lda crc_hi
    cpy stock_crc_limit
    beq @tail
@eight:
    .repeat 8,I
        ldy wirebits
        eor frame+10+I,y
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    sta crc_hi
    lda wirebits
    clc
    adc #8
    tay
    sty wirebits
    lda crc_hi
    cpy stock_crc_limit
    bne @eight
.else
    ldy framepos
    cpy #126
    jcc @from_zero
    .repeat 126,I
        eor frame+10+I
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    ldy framepos
    cpy #254
    jne @from_half
    .repeat 128,I
        eor frame+136+I
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    ldy #254
    bne @seal_crc
@from_zero:
    ldy #0
    beq @tail
@from_half:
    ldy #126
.endif
@tail:
    cpy framepos
    beq @seal_crc
    sty wirebits
    eor frame+10,y
    tay
    txa
    eor crc_table_hi,y
    ldx crc_table_lo,y
    ldy wirebits
    iny
    bne @tail
@seal_crc:
    sta frame+11,y
    txa
    sta frame+10,y
    lda grant_command
    cmp #'T'
    bne @sealed
    ; The last word has a fixed wire size. Clear every unused byte.
    lda #0
@pad:
    sta frame+12,y
    iny
    bne @pad
    sta frame+268
    sta frame+269
    sta frame+270
    sta frame+271
@sealed:
    lda #1
    sta cached
    clc
    rts
@bad:
    sec
    rts
frame_media_error:
    ; Prefetch may already have changed the sequence and the staging buffer.
    ; End the grant before a retry can mistake those bytes for a frame.
    lda #0
    sta grant
    sta cached
    sec
    rts
; Receiver holds CLK while it gives up DATA from the ordinary TALK turnaround.
; A DATA acknowledgement and a released CLK form the private handover.
fast_transmit:
    drive_wait 1,0
fast_offer:
    node 5
    lda #2
    sta port
    drive_wait 4,0
    lda #0
    sta port
    lda grant_command
    cmp #'T'
    jeq fast_group_send
    ldy #0
fast_tx_byte:
    ldx frame,y
    ; The receiver asserts CLK to request a byte. Acknowledge on DATA, then
    ; use its release of CLK as the timing reference for four two-bit symbols.
    lda #4
    stx wirevalue
    ldx #0
@request:
    bit port
    jmi fast_aborted
    bne @ack
    dex
    bne @request
    jeq fast_aborted
@ack:
    ldx wirevalue
    lda #2
    sta port
    lda #4
    ; A bounded wait also permits a receiver to postpone a byte across VIC DMA.
    sty wirebits
    ldy #0
@edge:
    .repeat 8
        bit port
        beq @start
    .endrepeat
    jmi fast_aborted
    dey
    bne @edge
    jeq fast_aborted
@start:
    .repeat 4, I
        lda dibits+I*256,x
        sta port
        .repeat 8
            nop
        .endrepeat
    .endrepeat
    lda #0
    sta port
    ldy wirebits
    iny
    tya
    sec
    sbc #12
    jcc fast_tx_byte
    cmp frame+9
    jcc fast_tx_byte
fast_frame_sent:
    lda replaying
    beq @new
    jsr swap_frames
    dec replaying
    jmp fast_request
@new:
    lda frame+1
    jne fast_aborted
    ; Keep the transmitted frame until the receiver has accepted it. Prepare
    ; the next physical sector/fragment while the C64 verifies and places it.
    node 4
    ldx #34
@remember:
    .repeat 4,I
        lda frame+I*35,x
        sta previous_frame+I*35,x
    .endrepeat
    dex
    bpl @remember
    lda grant_command
    cmp #'T'
    bne @remembered
    ldx #41
@more:
    .repeat 3,I
        lda frame+140+I*42,x
        sta previous_extra+I*42,x
    .endrepeat
    dex
    bpl @more
@remembered:
    lda #1
    sta shadow_valid
    lda sequence
    clc
    adc #1
    sta requested
    lda sequence+1
    adc #0
    sta requested+1
    jsr fetch_frame
    bcs fast_aborted
fast_request:
    node 6
    ldy #0
    ldx #0
@held:
    lda port
    jmi attention
    and #4
    jne fast_offer
    dex
    bne @held
    dey
    bne @held
fast_aborted:
    lda #0
    sta port
    sta outbits
    lda #3
    sta control_kind
    jmp wait_attention

; Original line patterns for the four successive two-bit fields of a byte.
.align $100
dibits:
    .repeat 4, P
        .repeat 256, V
            .byte ((((V ^ $ff) >> (2*P)) & 1) << 3) | (((V ^ $ff) >> (2*P)) & 2)
        .endrepeat
    .endrepeat

.include "group.inc"
