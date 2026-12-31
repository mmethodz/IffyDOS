.setcpu "6502"
.include "branches.inc"
port = $1800
outbits = $00
phase = $01
role = $02               ; 1 addressed listener, 2 addressed talker
action = $03             ; high nibble OPEN, DATA or CLOSE
cur_sa = $04
driveunit = $05
wirevalue = $06
wirebits = $07
wireeoi = $08
timeout = $09
last = $0a
first_talk = $0b
rxlen = $0c
rxoverflow = $0d
active = $0e
stream = $0f             ; 0 absent, 1 not prepared, 2 PRG, 3 directory
dirslot = $10
dirtrack = $11
dirsector = $12
filepos = $13
fileend = $14
nexttrack = $15
nextsector = $16
walking = $17
statusid = $19
replypos = $1a
linelen = $1b
linepos = $1c
dirstate = $1d
wildpos = $1e
fname_len = $1f
; $20..$31 reserved for the mechanism.
gcr_bytes = $44
stepdir = $31
wanted = $49
dtype = $32
control_kind = $33
cached = $3a
grant_command = $9b
word_count = $ae
word_spill = $af
.ifdef STOCK_PATCH
stock_crc_limit = $9c
boot_pointer = $b1
boot_length = $b3
.endif
grant = $40
free_blocks = $4c
basic_next = $4e
rxname = $0200
filename = $0240
linebuf = $0280
statusbuf = $02c0
.segment "CODE"
.include "profile.inc"
reset:
.ifdef X64U
    .assert reset = $8000, lderror, "X64U ROM vectors require reset at $8000"
.endif
    sei
    cld
    ldx #$ff
    txs
    lda #$7f
    sta $180e
    sta $1c0e
    ldx #0
    txa
reset_clear:
    sta $00,x
    inx
    bne reset_clear
    lda #$1a
    sta $1802
    lda #0
    sta port
    lda port
    and #$60
    lsr
    lsr
    lsr
    lsr
    lsr
    clc
    adc #8
    sta driveunit
    lda #$ff
    sta active
    lda #1
    sta statusid
    jsr media_init
idle:
    ldx #$ff
    txs
    lda #0
    sta outbits
    sta port
idle_wait:
    bit port
    bpl idle_wait
attention:
    ldx #$ff
    txs
    lda #$80
    sta phase
    lda #$12              ; track ATN with ATNA, acknowledge with DATA
    sta outbits
    sta port
.ifdef STOCK_PATCH
    ; ATN can arrive while CLK still shows idle. Keep DATA acknowledged
    ; until the talker's first low clock, so its ready signal is not bit 0.
    ; If we entered after that edge, the talker is already waiting for DATA.
    ldx #48
@first_clock:
    lda port
    bpl idle
    and #4
    bne attention_command
    dex
    bne @first_clock
.endif
attention_command:
    jsr receive
    sta wirevalue
    cmp #$3f
    beq attention_unaddress
    cmp #$5f
    beq attention_unaddress
    and #$e0
    cmp #$20
    beq attention_listen
    cmp #$40
    beq attention_talk
    lda role
    beq attention_command
    lda wirevalue
    and #$0f
    sta cur_sa
    lda wirevalue
    and #$f0
    sta action
    cmp #$f0
    bne :+
    lda #0
    sta rxlen
    sta rxoverflow
:   lda action
    cmp #$e0
    bne attention_command
.ifdef STOCK_PATCH
    jsr closing_channel
.else
    lda cur_sa
.endif
    cmp #14
    bne attention_close_file
    lda #0
    sta control_kind
    lda cur_sa
attention_close_file:
    cmp active
    bne attention_command
    lda #$ff
    sta active
    lda #0
    sta stream
    sta grant
    sta cached
    jsr media_stop
    jmp attention_command
attention_listen:
    lda #1
    bne attention_address
attention_talk:
    lda #2
attention_address:
    sta role
    lda wirevalue
    and #31
    cmp driveunit
    beq attention_command
.ifdef STOCK_PATCH
    ; All drives acknowledge ATN. Only the addressed drive may acknowledge
    ; its secondary address or take the bus during the subsequent data phase.
    lda #0
    sta role
@acked:
    bit port
    bpl @released
    lda port
    and #4
    bne @acked
    lda #$10
    sta port
@passive:
    bit port
    bmi @passive
@released:
    jmp idle
.endif
attention_unaddress:
    lda #0
    sta role
    jmp attention_command
; All phase interruptions unwind back to the bus dispatcher. File position
; advances only after the IEC receiver acknowledges the data.
phase_change:
    bit port
    jmi attention
    ldx #$ff
    txs
    lda #0
    sta phase
    ldx role
    jeq idle
    cpx #2
    beq drive_talk
    lda #2
    sta outbits
    sta port
phase_change_listen:
    jsr receive
    ldx rxlen
    cpx #63
    bcs phase_change_overflow
    sta rxname,x
    inc rxlen
    jmp phase_change_received
phase_change_overflow:
    lda #1
    sta rxoverflow
phase_change_received:
    lda wireeoi
    beq phase_change_listen
    jsr accept_name
    jmp phase_change_listen
drive_talk:
    lda #8
    sta outbits
    sta port
    lda #0
    sta last
    sta replypos
    lda cur_sa
    cmp #15
    beq drive_talk_status
    cmp #14
    bne drive_talk_disk
    lda control_kind
    jne control_talk
drive_talk_disk:
    lda cur_sa
    cmp active
    bne drive_empty
    lda stream
    beq drive_empty
    cmp #1
    bne drive_talk_loop
    jsr prepare_stream
    bcs drive_empty
drive_talk_loop:
    jsr next_stream_byte
    bcs drive_empty
    jsr transmit
    lda last
    beq drive_talk_loop
    jmp talk_finished
drive_talk_status:
.ifdef STOCK_PATCH
    lda boot_length
    jne talk_boot_rom
.endif
    jsr status_text
drive_talk_message:
    ldx replypos
    lda statusbuf,x
    cmp #13
    bne drive_talk_send
    inc last
drive_talk_send:
    jsr transmit
    inc replypos
    lda last
    beq drive_talk_message
    lda #0
    sta statusid
    jmp talk_finished
drive_empty:
    ; Withhold clock for a missing file. The host can terminate via ATN.
    ; Stock KERNALs also recognize both lines released as "file not found".
    lda #0
    sta outbits
    sta port
    jmp wait_attention
talk_finished:
    lda #8
    sta outbits
    sta port
wait_attention:
    bit port
    bpl wait_attention
    jmp attention
.macro validate_phase
    lda port
    eor phase
    jmi phase_change
.endmacro
.macro drive_wait mask, asserted
    .local repeat, found
    ldx #0
    ldy #0
repeat:
    validate_phase
    lda port
    and #mask
    .if asserted
        bne found
    .else
        beq found
    .endif
    dey
    bne repeat
    dex
    bne repeat
    jmp idle
found:
.endmacro
.macro drive_set bits
    lda outbits
    ora #bits
    sta outbits
    sta port
.endmacro
.macro drive_clear bits
    lda outbits
    and #($ff-bits)
    sta outbits
    sta port
.endmacro
receive:
    lda #0
    sta wireeoi
    drive_wait 4,0       ; talker releases CLK, listener signals ready
    drive_clear 2
.ifdef STOCK_PATCH
    ; Under ATN the other drives also handshake. Their hold-off can exceed
    ; 200 us. EOI marks the final data byte after the address phase.
    bit phase
    bmi receive_wait_clock
.endif
    ldx #12
receive_eoi:
    validate_phase
    lda port
    and #4
    bne receive_begin
    dex
    bne receive_eoi
    drive_set 2
    jsr delay_80
    drive_clear 2
    inc wireeoi
receive_wait_clock:
    drive_wait 4,1
receive_begin:
    lda #8
    sta wirebits

receive_bit:
    ldx #0
receive_rise:
    lda port
.ifdef STOCK_PATCH
    eor phase
    bmi receive_phase_changed
    lsr                  ; save DATA from the same VIA sample as the CLK edge
    and #2
.else
    and #4
.endif
    beq receive_sample
    dex
    bne receive_rise
    validate_phase
    jmp idle
receive_sample:
.ifndef STOCK_PATCH
    lda port
    lsr
.endif
    ror wirevalue
    ldx #0
receive_fall:
    lda port
.ifdef STOCK_PATCH
    eor phase
    bmi receive_phase_changed
.endif
    and #4
    bne receive_nextbit
    dex
    bne receive_fall
    validate_phase
    jmp idle
receive_nextbit:
    dec wirebits
    bne receive_bit
    drive_set 2
    lda wirevalue
    eor #$ff
    rts
.ifdef STOCK_PATCH
receive_phase_changed:
    jmp phase_change
.endif
transmit:
    sta wirevalue
    drive_clear $0a
.ifdef STOCK_PATCH
    ; A listing paused by CTRL-S may hold DATA indefinitely between bytes.
    ; ATN still ends this wait immediately on STOP, close or machine reset.
@listener_busy:
    validate_phase
    lda port
    and #1
    bne @listener_busy
.else
    drive_wait 1,0
.endif
    lda last
    beq transmit_send
    drive_wait 1,1
    drive_wait 1,0
transmit_send:
    drive_set 8
    lda #8
    sta wirebits
transmit_bit:
    jsr delay_28
    lsr wirevalue
    bcs transmit_one
    drive_set 2
    jmp transmit_hold
transmit_one:
    drive_clear 2
transmit_hold:
    jsr delay_28
    drive_clear 8
    jsr delay_80
    drive_set 8
    dec wirebits
    bne transmit_bit
    drive_clear 2
    drive_wait 1,1
    rts
delay_28:
    ldx #5
delay_28_d:
    dex
    bne delay_28_d
    rts
delay_80:
    ldx #15
delay_80_d:
    dex
    bne delay_80_d
    rts
.include "media.inc"
.include "dos.inc"
.include "track.inc"
.include "peer.inc"
.include "decode.inc"
.ifdef STOCK_PATCH
.include "bootread.inc"
.endif
.ifndef X64U
.segment "VECTORS"
    .word reset,reset,reset
.endif
