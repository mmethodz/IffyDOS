drive_port = $1800
drive_outbits = $00
drive_phase = $01
drive_role = $02  ; 1 addressed listener, 2 addressed talker
drive_action = $03  ; high nibble OPEN, DATA or CLOSE
drive_cur_sa = $04
drive_driveunit = $05
drive_wirevalue = $06
drive_wirebits = $07
drive_wireeoi = $08
drive_timeout = $09
drive_last = $0a
drive_first_talk = $0b
drive_rxlen = $0c
drive_rxoverflow = $0d
drive_active = $0e
drive_stream = $0f  ; 0 absent, 1 not prepared, 2 PRG, 3 directory
drive_dirslot = $10
drive_dirtrack = $11
drive_dirsector = $12
drive_filepos = $13
drive_fileend = $14
drive_nexttrack = $15
drive_nextsector = $16
drive_walking = $17
drive_statusid = $19
drive_replypos = $1a
drive_linelen = $1b
drive_linepos = $1c
drive_dirstate = $1d
drive_wildpos = $1e
drive_fname_len = $1f
; $20..$31 reserved for the mechanism.
drive_gcr_bytes = $44
drive_stepdir = $31
drive_wanted = $49
drive_dtype = $32
drive_control_kind = $33
drive_cached = $3a
drive_grant_command = $9b
drive_word_count = $ae
drive_word_spill = $af
drive_stock_crc_limit = $9c
drive_boot_pointer = $b1
drive_boot_length = $b3
drive_grant = $40
drive_free_blocks = $4c
drive_basic_next = $4e
drive_rxname = $0200
drive_filename = $0240
drive_linebuf = $0280
drive_statusbuf = $02c0
.org $8000
; Diagnostic build only. A free-running serial VIA Timer 2 timestamps coarse
; stages. Header and word boundaries keep the sample interval under one wrap.
drive_profile_totals = $0100
drive_profile_clock = $a0
drive_profile_now = $a2
drive_profile_node = $a4
drive_profile_delta = $a5
drive_profile_new = $a7
drive_profile_active = $a8
drive_reset:
    sei
    cld
    ldx #$ff
    txs
    lda #$7f
    sta $180e
    sta $1c0e
    ldx #0
    txa
drive_reset_clear:
    sta $00,x
    inx
    bne drive_reset_clear
    lda #$1a
    sta $1802
    lda #0
    sta drive_port
    lda drive_port
    and #$60
    lsr
    lsr
    lsr
    lsr
    lsr
    clc
    adc #8
    sta drive_driveunit
    lda #$ff
    sta drive_active
    lda #1
    sta drive_statusid
    jsr drive_media_init
drive_idle:
    ldx #$ff
    txs
    lda #0
    sta drive_outbits
    sta drive_port
drive_idle_wait:
    bit drive_port
    bpl drive_idle_wait
drive_attention:
    ldx #$ff
    txs
    lda #$80
    sta drive_phase
    lda #$12  ; track ATN with ATNA, acknowledge with DATA
    sta drive_outbits
    sta drive_port
; ATN can arrive while CLK still shows idle. Keep DATA acknowledged
; until the talker's first low clock, so its ready signal is not bit 0.
; If we entered after that edge, the talker is already waiting for DATA.
    ldx #48
drive_attention_local_first_clock:
    lda drive_port
    bpl drive_idle
    and #4
    bne drive_attention_command
    dex
    bne drive_attention_local_first_clock
drive_attention_command:
    jsr drive_receive
    sta drive_wirevalue
    cmp #$3f
    beq drive_attention_unaddress
    cmp #$5f
    beq drive_attention_unaddress
    and #$e0
    cmp #$20
    beq drive_attention_listen
    cmp #$40
    beq drive_attention_talk
    lda drive_role
    beq drive_attention_command
    lda drive_wirevalue
    and #$0f
    sta drive_cur_sa
    lda drive_wirevalue
    and #$f0
    sta drive_action
    cmp #$f0
    bne drive_anon_1
    lda #0
    sta drive_rxlen
    sta drive_rxoverflow
drive_anon_1:
    lda drive_action
    cmp #$e0
    bne drive_attention_command
    jsr drive_closing_channel
    cmp #14
    bne drive_attention_close_file
    lda #0
    sta drive_control_kind
    lda drive_cur_sa
drive_attention_close_file:
    cmp drive_active
    bne drive_attention_command
    lda #$ff
    sta drive_active
    lda #0
    sta drive_stream
    sta drive_grant
    sta drive_cached
    jsr drive_media_stop
    jmp drive_attention_command
drive_attention_listen:
    lda #1
    bne drive_attention_address
drive_attention_talk:
    lda #2
drive_attention_address:
    sta drive_role
    lda drive_wirevalue
    and #31
    cmp drive_driveunit
    beq drive_attention_command
; All drives acknowledge ATN. Only the addressed drive may acknowledge
; its secondary address or take the bus during the subsequent data phase.
    lda #0
    sta drive_role
drive_attention_address_local_acked:
    bit drive_port
    bpl drive_attention_address_local_released
    lda drive_port
    and #4
    bne drive_attention_address_local_acked
    lda #$10
    sta drive_port
drive_attention_address_local_passive:
    bit drive_port
    bmi drive_attention_address_local_passive
drive_attention_address_local_released:
    jmp drive_idle
drive_attention_unaddress:
    lda #0
    sta drive_role
    jmp drive_attention_command
; All phase interruptions unwind back to the bus dispatcher. File position
; advances only after the IEC receiver acknowledges the data.
drive_phase_change:
    bit drive_port
    bpl drive_anon_2
    jmp drive_attention
drive_anon_2:
    ldx #$ff
    txs
    lda #0
    sta drive_phase
    ldx drive_role
    bne drive_anon_3
    jmp drive_idle
drive_anon_3:
    cpx #2
    beq drive_drive_talk
    lda #2
    sta drive_outbits
    sta drive_port
drive_phase_change_listen:
    jsr drive_receive
    ldx drive_rxlen
    cpx #63
    bcs drive_phase_change_overflow
    sta drive_rxname,x
    inc drive_rxlen
    jmp drive_phase_change_received
drive_phase_change_overflow:
    lda #1
    sta drive_rxoverflow
drive_phase_change_received:
    lda drive_wireeoi
    beq drive_phase_change_listen
    jsr drive_accept_name
    jmp drive_phase_change_listen
drive_drive_talk:
    lda #8
    sta drive_outbits
    sta drive_port
    lda #0
    sta drive_last
    sta drive_replypos
    lda drive_cur_sa
    cmp #15
    beq drive_drive_talk_status
    cmp #14
    bne drive_drive_talk_disk
    lda drive_control_kind
    beq drive_anon_4
    jmp drive_control_talk
drive_anon_4:
drive_drive_talk_disk:
    lda drive_cur_sa
    cmp drive_active
    bne drive_drive_empty
    lda drive_stream
    beq drive_drive_empty
    cmp #1
    bne drive_drive_talk_loop
    jsr drive_prepare_stream
    bcs drive_drive_empty
drive_drive_talk_loop:
    jsr drive_next_stream_byte
    bcs drive_drive_empty
    jsr drive_transmit
    lda drive_last
    beq drive_drive_talk_loop
    jmp drive_talk_finished
drive_drive_talk_status:
    lda drive_boot_length
    beq drive_anon_5
    jmp drive_talk_boot_rom
drive_anon_5:
    jsr drive_status_text
drive_drive_talk_message:
    ldx drive_replypos
    lda drive_statusbuf,x
    cmp #13
    bne drive_drive_talk_send
    inc drive_last
drive_drive_talk_send:
    jsr drive_transmit
    inc drive_replypos
    lda drive_last
    beq drive_drive_talk_message
    lda #0
    sta drive_statusid
    jmp drive_talk_finished
drive_drive_empty:
; Withhold clock for a missing file. The host can terminate via ATN.
; Stock KERNALs also recognize both lines released as "file not found".
    lda #0
    sta drive_outbits
    sta drive_port
    jmp drive_wait_attention
drive_talk_finished:
    lda #8
    sta drive_outbits
    sta drive_port
drive_wait_attention:
    bit drive_port
    bpl drive_wait_attention
    jmp drive_attention
drive_receive:
    lda #0
    sta drive_wireeoi
; talker releases CLK, listener signals ready
    ldx #0
    ldy #0
drive___exp_5_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_6
    jmp drive_phase_change
drive_anon_6:
    lda drive_port
    and #4
    beq drive___exp_5_found
    dey
    bne drive___exp_5_repeat
    dex
    bne drive___exp_5_repeat
    jmp drive_idle
drive___exp_5_found:
    lda drive_outbits
    and #($ff-2)
    sta drive_outbits
    sta drive_port
; Under ATN the other drives also handshake. Their hold-off can exceed
; 200 us. EOI marks the final data byte after the address phase.
    bit drive_phase
    bmi drive_receive_wait_clock
    ldx #12
drive_receive_eoi:
    lda drive_port
    eor drive_phase
    bpl drive_anon_7
    jmp drive_phase_change
drive_anon_7:
    lda drive_port
    and #4
    bne drive_receive_begin
    dex
    bne drive_receive_eoi
    lda drive_outbits
    ora #2
    sta drive_outbits
    sta drive_port
    jsr drive_delay_80
    lda drive_outbits
    and #($ff-2)
    sta drive_outbits
    sta drive_port
    inc drive_wireeoi
drive_receive_wait_clock:
    ldx #0
    ldy #0
drive___exp_13_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_8
    jmp drive_phase_change
drive_anon_8:
    lda drive_port
    and #4
    bne drive___exp_13_found
    dey
    bne drive___exp_13_repeat
    dex
    bne drive___exp_13_repeat
    jmp drive_idle
drive___exp_13_found:
drive_receive_begin:
    lda #8
    sta drive_wirebits

drive_receive_bit:
    ldx #0
drive_receive_rise:
    lda drive_port
    eor drive_phase
    bmi drive_receive_phase_changed
    lsr  ; save DATA from the same VIA sample as the CLK edge
    and #2
    beq drive_receive_sample
    dex
    bne drive_receive_rise
    lda drive_port
    eor drive_phase
    bpl drive_anon_9
    jmp drive_phase_change
drive_anon_9:
    jmp drive_idle
drive_receive_sample:
    ror drive_wirevalue
    ldx #0
drive_receive_fall:
    lda drive_port
    eor drive_phase
    bmi drive_receive_phase_changed
    and #4
    bne drive_receive_nextbit
    dex
    bne drive_receive_fall
    lda drive_port
    eor drive_phase
    bpl drive_anon_10
    jmp drive_phase_change
drive_anon_10:
    jmp drive_idle
drive_receive_nextbit:
    dec drive_wirebits
    bne drive_receive_bit
    lda drive_outbits
    ora #2
    sta drive_outbits
    sta drive_port
    lda drive_wirevalue
    eor #$ff
    rts
drive_receive_phase_changed:
    jmp drive_phase_change
drive_transmit:
    sta drive_wirevalue
    lda drive_outbits
    and #($ff-$0a)
    sta drive_outbits
    sta drive_port
; A listing paused by CTRL-S may hold DATA indefinitely between bytes.
; ATN still ends this wait immediately on STOP, close or machine reset.
drive_transmit_local_listener_busy:
    lda drive_port
    eor drive_phase
    bpl drive_anon_11
    jmp drive_phase_change
drive_anon_11:
    lda drive_port
    and #1
    bne drive_transmit_local_listener_busy
    lda drive_last
    beq drive_transmit_send
    ldx #0
    ldy #0
drive___exp_24_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_12
    jmp drive_phase_change
drive_anon_12:
    lda drive_port
    and #1
    bne drive___exp_24_found
    dey
    bne drive___exp_24_repeat
    dex
    bne drive___exp_24_repeat
    jmp drive_idle
drive___exp_24_found:
    ldx #0
    ldy #0
drive___exp_27_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_13
    jmp drive_phase_change
drive_anon_13:
    lda drive_port
    and #1
    beq drive___exp_27_found
    dey
    bne drive___exp_27_repeat
    dex
    bne drive___exp_27_repeat
    jmp drive_idle
drive___exp_27_found:
drive_transmit_send:
    lda drive_outbits
    ora #8
    sta drive_outbits
    sta drive_port
    lda #8
    sta drive_wirebits
drive_transmit_bit:
    jsr drive_delay_28
    lsr drive_wirevalue
    bcs drive_transmit_one
    lda drive_outbits
    ora #2
    sta drive_outbits
    sta drive_port
    jmp drive_transmit_hold
drive_transmit_one:
    lda drive_outbits
    and #($ff-2)
    sta drive_outbits
    sta drive_port
drive_transmit_hold:
    jsr drive_delay_28
    lda drive_outbits
    and #($ff-8)
    sta drive_outbits
    sta drive_port
    jsr drive_delay_80
    lda drive_outbits
    ora #8
    sta drive_outbits
    sta drive_port
    dec drive_wirebits
    bne drive_transmit_bit
    lda drive_outbits
    and #($ff-2)
    sta drive_outbits
    sta drive_port
    ldx #0
    ldy #0
drive___exp_36_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_14
    jmp drive_phase_change
drive_anon_14:
    lda drive_port
    and #1
    bne drive___exp_36_found
    dey
    bne drive___exp_36_repeat
    dex
    bne drive___exp_36_repeat
    jmp drive_idle
drive___exp_36_found:
    rts
drive_delay_28:
    ldx #5
drive_delay_28_d:
    dex
    bne drive_delay_28_d
    rts
drive_delay_80:
    ldx #15
drive_delay_80_d:
    dex
    bne drive_delay_80_d
    rts
; Public 1541 mechanism signals and Commodore GCR on-disk encoding.
drive_diskpb = $1c00
drive_diskpa = $1c01
drive_dt1lo = $1c04
drive_dt1hi = $1c05
drive_difr = $1c0d
drive_raw = $0300
drive_rawheader = $04d0
drive_decoded = $0507  ; sector payload lands at frame+10
drive_legacy_data = $06f0
drive_header = $04e0
drive_rawptr = $20
drive_destptr = $22
drive_codes = $24
drive_bitbuf = $25
drive_bitsleft = $26
drive_pairs = $27
drive_group = $28
drive_track = $29
drive_sector = $2a
drive_head = $2b
drive_motor = $2c
drive_zones = $2d
drive_searches = $2e
drive_remain = $2f
drive_attempt = $30
drive_media_init:
; Read driven stepper outputs. On power-up an input-configured VIA
; returns pull-ups here, which would move the head onto a half-track.
    lda #$6f
    sta $1c02
; Stock DOS may have left the head at any track. Keep the two stepper
; outputs stable across M-E so the next header is on a whole track.
    lda drive_diskpb
    and #3
    pha
    lda #0
    sta $1c03
    sta $1c0b
    sta drive_head
    lda #$ee
    sta $1c0c
    pla
    ora #$40
    sta drive_motor
    sta drive_diskpb
    rts
drive_media_stop:
    lda drive_motor
    and #$f3
    sta drive_motor
    sta drive_diskpb
    rts
drive_spin:
    lda drive_motor
    ora #$0c
    sta drive_motor
    sta drive_diskpb
    rts
drive_density:
    lda #$60
    cpx #18
    bcc drive_density_set
    lda #$40
    cpx #25
    bcc drive_density_set
    lda #$20
    cpx #31
    bcc drive_density_set
    lda #0
drive_density_set:
    sta drive_zones
    lda drive_motor
    and #$9f
    ora drive_zones
    sta drive_motor
    sta drive_diskpb
    rts
; Catch the trailing edge of the current or next SYNC. Timer 1 bounds the wait even on no disk.
drive_next_sync:
    lda #$ff
    sta drive_dt1lo
    sta drive_dt1hi
drive_next_sync_enter:
    lda drive_difr
    and #$40
    bne drive_media_fail
    lda drive_diskpb
    bmi drive_next_sync_enter
drive_next_sync_edge:
    clv
    lda drive_difr
    and #$40
    bne drive_media_fail
    lda drive_diskpb
    bpl drive_next_sync_edge
    clc
    rts
drive_media_fail:
    sec
    rts
; Preserve X as the five-byte GCR group index. Frequent V tests make byte
; sampling cheap; the VIA deadline still bounds a lost disk clock.
drive_capture_first = $b0
drive_lane0 = drive_raw
drive_lane1 = drive_raw+65
drive_lane2 = drive_raw+130
drive_lane3 = drive_raw+195
drive_lane4 = drive_raw+260
drive_lane_a = $0250
drive_lane_d = drive_lane_a+65
drive_capture_header:
    jsr drive_next_sync
    bcs drive_capture_header_ret
drive___exp_39_wait:
    bvs drive___exp_39_ready
    lda drive_difr
    and #$40
    beq drive___exp_39_wait
    jmp drive_media_fail
drive___exp_39_ready:
    clv
    lda drive_diskpa
    cmp #$52  ; first eight encoded bits of the public $08 block ID
    bne drive_media_fail
    sta drive_rawheader
    ldx #1
drive_capture_header_byte:
drive___exp_40_wait:
    bvs drive___exp_40_ready
    lda drive_difr
    and #$40
    beq drive___exp_40_wait
    jmp drive_media_fail
drive___exp_40_ready:
    clv
    lda drive_diskpa
    sta drive_rawheader,x
    inx
    cpx #10
    bne drive_capture_header_byte
    clc
drive_capture_header_ret:
    rts
drive_capture_data:
    jsr drive_next_sync
    bcc drive_anon_15
    jmp drive_capture_data_ret
drive_anon_15:
    lda #0
    sta drive_rawptr
    ldx #$ff
drive_capture_group:
drive___exp_42_wait:
    bvs drive___exp_42_ready
    bvs drive___exp_42_ready
    bvs drive___exp_42_ready
    bvs drive___exp_42_ready
    lda drive_difr
    and #$40
    beq drive___exp_42_wait
    jmp drive_media_fail
drive___exp_42_ready:
    clv
    lda drive_diskpa
    inx
    cpx #65
    bne drive_anon_16
    jmp drive_capture_last
drive_anon_16:
    sta drive_capture_first
    sta drive_lane0,x
drive___exp_44_wait:
    bvs drive___exp_44_ready
    bvs drive___exp_44_ready
    bvs drive___exp_44_ready
    bvs drive___exp_44_ready
    lda drive_difr
    and #$40
    beq drive___exp_44_wait
    jmp drive_media_fail
drive___exp_44_ready:
    clv
    lda drive_diskpa
    sta drive_lane1,x
    tay
    lda drive_gcr_page_a,y
    sta drive_rawptr+1
drive___exp_45_wait:
    bvs drive___exp_45_ready
    bvs drive___exp_45_ready
    bvs drive___exp_45_ready
    bvs drive___exp_45_ready
    lda drive_difr
    and #$40
    beq drive___exp_45_wait
    jmp drive_media_fail
drive___exp_45_ready:
    clv
    lda drive_diskpa
    sta drive_lane2,x
    ldy drive_capture_first
    lda (drive_rawptr),y
    sta drive_lane_a,x
drive___exp_46_wait:
    bvs drive___exp_46_ready
    bvs drive___exp_46_ready
    bvs drive___exp_46_ready
    bvs drive___exp_46_ready
    lda drive_difr
    and #$40
    beq drive___exp_46_wait
    jmp drive_media_fail
drive___exp_46_ready:
    clv
    lda drive_diskpa
    sta drive_lane3,x
    tay
    lda drive_gcr_page_d,y
    sta drive_rawptr+1
drive___exp_47_wait:
    bvs drive___exp_47_ready
    bvs drive___exp_47_ready
    bvs drive___exp_47_ready
    bvs drive___exp_47_ready
    lda drive_difr
    and #$40
    beq drive___exp_47_wait
    jmp drive_media_fail
drive___exp_47_ready:
    clv
    lda drive_diskpa
    sta drive_lane4,x
    tay
    lda (drive_rawptr),y
    sta drive_lane_d,x
    jmp drive_capture_group
drive_capture_last:
    clc
drive_capture_data_ret:
    rts

; Each group of five disk bytes contains eight five-bit symbols. Direct bit
; extraction keeps decoding comfortably below a revolution per sector.
drive_decode:
    ldy #0
drive_decode_local_next_group:
    lda (drive_rawptr),y
    sta drive_gcr_bytes+0
    iny
    lda (drive_rawptr),y
    sta drive_gcr_bytes+1
    iny
    lda (drive_rawptr),y
    sta drive_gcr_bytes+2
    iny
    lda (drive_rawptr),y
    sta drive_gcr_bytes+3
    iny
    lda (drive_rawptr),y
    sta drive_gcr_bytes+4
    iny
    ldy #0
    lda drive_gcr_bytes
    lsr
    lsr
    lsr
    tax
    lda drive_gcr_inverse,x
    cmp #$ff
    bne drive_anon_17
    jmp drive_decode_local_bad
drive_anon_17:
    asl
    asl
    asl
    asl
    sta drive_group
    lda drive_gcr_bytes+1
    rol
    rol
    rol
    and #3
    sta drive_codes
    lda drive_gcr_bytes
    and #7
    asl
    asl
    ora drive_codes
    jsr drive_put_low
    bcc drive_anon_18
    jmp drive_decode_local_bad
drive_anon_18:
    lda drive_gcr_bytes+1
    lsr
    and #31
    jsr drive_put_high
    bcc drive_anon_19
    jmp drive_decode_local_bad
drive_anon_19:
    lda drive_gcr_bytes+1
    lsr
    lda drive_gcr_bytes+2
    ror
    lsr
    lsr
    lsr
    and #31
    jsr drive_put_low
    bcc drive_anon_20
    jmp drive_decode_local_bad
drive_anon_20:
    lda drive_gcr_bytes+3
    asl
    lda drive_gcr_bytes+2
    rol
    and #31
    jsr drive_put_high
    bcc drive_anon_21
    jmp drive_decode_local_bad
drive_anon_21:
    lda drive_gcr_bytes+3
    lsr
    lsr
    and #31
    jsr drive_put_low
    bcc drive_anon_22
    jmp drive_decode_local_bad
drive_anon_22:
    lda drive_gcr_bytes+4
    rol
    rol
    rol
    rol
    and #7
    sta drive_codes
    lda drive_gcr_bytes+3
    and #3
    asl
    asl
    asl
    ora drive_codes
    jsr drive_put_high
    bcc drive_anon_23
    jmp drive_decode_local_bad
drive_anon_23:
    lda drive_gcr_bytes+4
    and #31
    jsr drive_put_low
    bcs drive_decode_local_bad
    clc
    lda drive_rawptr
    adc #5
    sta drive_rawptr
    bcc drive_anon_24
    inc drive_rawptr+1
drive_anon_24:
    clc
    lda drive_destptr
    adc #4
    sta drive_destptr
    bcc drive_anon_25
    inc drive_destptr+1
drive_anon_25:
    ldy #0
    dec drive_remain
    beq drive_anon_26
    jmp drive_decode_local_next_group
drive_anon_26:
    clc
drive_decode_local_bad:
    rts
drive_put_high:
    tax
    lda drive_gcr_inverse,x
    cmp #$ff
    beq drive_put_high_local_bad
    asl
    asl
    asl
    asl
    sta drive_group
    clc
    rts
drive_put_high_local_bad:
    sec
    rts
drive_put_low:
    tax
    lda drive_gcr_inverse,x
    cmp #$ff
    beq drive_put_low_local_bad
    ora drive_group
    sta (drive_destptr),y
    iny
    clc
    rts
drive_put_low_local_bad:
    sec
    rts
drive_gcr_inverse:
    .byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 8, 0, 1, 255, 12, 4, 5
    .byte 255, 255, 2, 3, 255, 15, 6, 7, 255, 9, 10, 11, 255, 13, 14, 255
drive_decode_header:
    jsr drive_unpack_header
    bcs drive_decode_header_ret
    lda drive_header+2
    eor drive_header+3
    eor drive_header+4
    eor drive_header+5
    cmp drive_header+1
    bne drive_decode_header_bad
    lda drive_header
    cmp #8
    bne drive_decode_header_bad
    lda drive_header+3
    beq drive_decode_header_bad
    cmp #36
    bcs drive_decode_header_bad
    clc
drive_decode_header_ret:
    rts
drive_decode_header_bad:
    sec
    rts
drive_seek:
    jsr drive_spin
    lda drive_head
    bne drive_seek_move
; Identify the current track from a valid on-disk header at its density.
    lda #80
    sta drive_searches
drive_seek_discover:
    jsr drive_capture_header
    bcs drive_seek_another
    jsr drive_decode_header
    bcs drive_seek_another
    lda drive_header+3
    sta drive_head
; A controller reset can clear the phase latch while the physical head
; stays put. A verified whole-track header identifies the coil phase.
; Restore that phase before issuing relative half-step movements.
    lsr
    lda drive_motor
    and #$fc
    bcs drive_anon_27
    ora #2
drive_anon_27:
    sta drive_motor
    sta drive_diskpb
    bne drive_seek_move
drive_seek_another:
    dec drive_searches
    beq drive_seek_bad
    lda drive_searches
    and #3
    bne drive_seek_discover
    lda drive_motor
    clc
    adc #$20
    and #$7f
    sta drive_motor
    sta drive_diskpb
    jmp drive_seek_discover
drive_seek_move:
    lda drive_head
    cmp drive_track
    beq drive_seek_zone
    bcc drive_seek_out
    ldx #$ff
    dec drive_head
    jmp drive_seek_two
drive_seek_out:
    ldx #1
    inc drive_head
drive_seek_two:
    stx drive_stepdir
    jsr drive_halfstep
    jsr drive_halfstep
    jmp drive_seek_move
drive_seek_zone:
    ldx drive_track
    jsr drive_density
    clc
    rts
drive_seek_bad:
    sec
    rts
drive_halfstep:
    lda drive_motor
    clc
    adc drive_stepdir
    and #3
    sta drive_zones
    lda drive_motor
    and #$fc
    ora drive_zones
    sta drive_motor
    sta drive_diskpb
    ldy #6
drive_halfstep_ms:
    ldx #0
drive_halfstep_wait:
    dex
    bne drive_halfstep_wait
    dey
    bne drive_halfstep_ms
    rts
; On success decoded+1..decoded+256 contains one checksum-verified sector.
drive_read_sector:
    lda drive_track
    beq drive_read_sector_bad
    cmp #36
    bcs drive_read_sector_bad
    tax
    lda drive_sector
    cmp drive_sectors_per_track-1,x
    bcs drive_read_sector_bad
    jsr drive_seek
    bcs drive_read_sector_bad
    jsr drive_wanted_header
    lda #90
    sta drive_searches
drive_read_sector_search:
    jsr drive_capture_header
    bcs drive_read_sector_again
    lda drive_rawheader+2
    and #15
    cmp drive_wanted
    bne drive_read_sector_again
    lda drive_rawheader+3
    cmp drive_wanted+1
    bne drive_read_sector_again
    lda drive_rawheader+4
    cmp drive_wanted+2
    bne drive_read_sector_again
; Decode only on the following revolution if necessary. Capture the paired
; data before decoding so no software decoding deadline depends on rotation.
    jsr drive_capture_data
    bcs drive_read_sector_again
    jsr drive_decode_header
    bcs drive_read_sector_again
    lda drive_header+3
    cmp drive_track
    bne drive_read_sector_again
    lda drive_header+2
    cmp drive_sector
    beq drive_read_sector_body
drive_read_sector_again:
    dec drive_searches
    bne drive_read_sector_search
drive_read_sector_bad:
    sec
    rts
drive_read_sector_body:
    jsr drive_decode_sector
    bcs drive_read_sector_bad
    lda drive_decoded
    cmp #7
    bne drive_read_sector_bad
    ldx #0
    lda #0
drive_read_sector_xor:
    eor drive_decoded+1+0*16,x
    eor drive_decoded+1+1*16,x
    eor drive_decoded+1+2*16,x
    eor drive_decoded+1+3*16,x
    eor drive_decoded+1+4*16,x
    eor drive_decoded+1+5*16,x
    eor drive_decoded+1+6*16,x
    eor drive_decoded+1+7*16,x
    eor drive_decoded+1+8*16,x
    eor drive_decoded+1+9*16,x
    eor drive_decoded+1+10*16,x
    eor drive_decoded+1+11*16,x
    eor drive_decoded+1+12*16,x
    eor drive_decoded+1+13*16,x
    eor drive_decoded+1+14*16,x
    eor drive_decoded+1+15*16,x
    inx
    cpx #16
    bne drive_read_sector_xor
    cmp drive_decoded+257
    bne drive_read_sector_bad
    clc
    rts
drive_sectors_per_track:
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 21
    .byte 19
    .byte 19
    .byte 19
    .byte 19
    .byte 19
    .byte 19
    .byte 19
    .byte 18
    .byte 18
    .byte 18
    .byte 18
    .byte 18
    .byte 18
    .byte 17
    .byte 17
    .byte 17
    .byte 17
    .byte 17

; The last twenty bits of each header's first GCR group encode sector and
; track. Match those before capturing an entire data block. This also keeps
; the acquisition loop fast enough to visit every header in one revolution.
drive_wanted_header:
    lda drive_sector
    lsr
    lsr
    lsr
    lsr
    tax
    lda drive_disk_code,x
    lsr
    sta drive_wanted
    lda #0
    ror
    sta drive_wanted+1
    lda drive_sector
    and #15
    tax
    lda drive_disk_code,x
    asl
    asl
    ora drive_wanted+1
    sta drive_wanted+1
    lda drive_track
    lsr
    lsr
    lsr
    lsr
    tax
    lda drive_disk_code,x
    lsr
    lsr
    lsr
    ora drive_wanted+1
    sta drive_wanted+1
    lda drive_disk_code,x
    asl
    asl
    asl
    asl
    asl
    sta drive_wanted+2
    lda drive_track
    and #15
    tax
    lda drive_disk_code,x
    ora drive_wanted+2
    sta drive_wanted+2
    rts
drive_disk_code:
    .byte 10, 11, 18, 19, 14, 15, 22, 23, 9, 25, 26, 27, 13, 29, 30, 21
drive_accept_name:
    lda drive_cur_sa
    cmp #15
    bne drive_anon_28
    jmp drive_accept_name_local_cmd
drive_anon_28:
    lda drive_action
    cmp #$f0
    beq drive_anon_29
    jmp drive_accept_name_local_readonly
drive_anon_29:
    lda drive_rxoverflow
    beq drive_anon_30
    jmp drive_accept_name_local_invalid
drive_anon_30:
    lda drive_cur_sa
    cmp #14
    bne drive_accept_name_local_disk
    jsr drive_control_open
    bcc drive_accept_name_local_ret
drive_accept_name_local_disk:
    lda drive_cur_sa
    cmp #1
    beq drive_accept_name_local_readonly
    lda drive_active
    cmp #$ff
    beq drive_accept_name_local_take
    cmp drive_cur_sa
    bne drive_accept_name_local_busy
drive_accept_name_local_take:
    lda drive_cur_sa
    sta drive_active
    lda #0
    sta drive_statusid
    sta drive_grant
    sta drive_cached
    ldx #0
    ldy #0
    lda drive_rxname
    cmp #$30
    bne drive_accept_name_local_copy
    lda drive_rxname+1
    cmp #$3a
    bne drive_accept_name_local_copy
    ldx #2
drive_accept_name_local_copy:
    cpx drive_rxlen
    beq drive_accept_name_local_end
    lda drive_rxname,x
    cmp #$2c
    beq drive_accept_name_local_suffix
    cpy #19
    bcs drive_accept_name_local_invalid
    sta drive_filename,y
    iny
    inx
    bne drive_accept_name_local_copy
drive_accept_name_local_suffix:
; Only read access. Reject write/append requests even on a data channel.
    inx
    cpx drive_rxlen
    beq drive_accept_name_local_end
    lda drive_rxname,x
    cmp #$57
    beq drive_accept_name_local_readonly
    cmp #$41
    beq drive_accept_name_local_readonly
    jmp drive_accept_name_local_suffix
drive_accept_name_local_end:
    sty drive_fname_len
    cpy #17
    bcc drive_anon_31
    lda drive_filename
    cmp #$24
    bne drive_accept_name_local_invalid
drive_anon_31:
    cpy #0
    beq drive_accept_name_local_invalid
    lda #1
    sta drive_stream
drive_accept_name_local_ret:
    rts
drive_accept_name_local_invalid:
    lda #4
    bne drive_accept_name_local_error
drive_accept_name_local_readonly:
    lda #3
    bne drive_accept_name_local_error
drive_accept_name_local_busy:
    lda #5
drive_accept_name_local_error:
    sta drive_statusid
    rts
drive_accept_name_local_cmd:
    jsr drive_boot_command
    bcc drive_accept_name_local_ret
    lda drive_rxlen
    cmp #5
    bne drive_accept_name_local_help
    ldx #4
drive_accept_name_local_about:
    lda drive_rxname,x
    cmp drive_about_command,x
    bne drive_accept_name_local_writes
    dex
    bpl drive_accept_name_local_about
    lda #8
    bne drive_accept_name_local_error
drive_accept_name_local_help:
    cmp #1
    bne drive_accept_name_local_writes
    lda drive_rxname
    cmp #$3f
    bne drive_accept_name_local_writes
    lda #7
    bne drive_accept_name_local_error
drive_accept_name_local_writes:
    ldx #4
drive_accept_name_local_mutating:
    lda drive_rxname
    cmp drive_write_commands,x
    beq drive_accept_name_local_readonly
    dex
    bpl drive_accept_name_local_mutating
    lda drive_rxlen
    cmp #1
    bne drive_accept_name_local_invalid
    lda drive_rxname
    cmp #$49
    bne drive_accept_name_local_invalid
    lda #0
    sta drive_statusid
    sta drive_head
    sta drive_stream
    sta drive_control_kind
    lda #$ff
    sta drive_active
    rts
drive_write_commands:
    .byte $53, $52, $43, $4e, $56  ; .byte "SRCNV"
drive_about_command:
    .byte $41, $42, $4f, $55, $54  ; .byte "ABOUT"
drive_status_text:
    ldx drive_statusid
    lda drive_statuslo,x
    sta drive_rawptr
    lda drive_statushi,x
    sta drive_rawptr+1
    ldy #0
drive_status_text_local_copy:
    lda (drive_rawptr),y
    sta drive_statusbuf,y
    cmp #13
    beq drive_status_text_local_done
    iny
    bne drive_status_text_local_copy
drive_status_text_local_done:
    rts
drive_statuslo:
    .byte <drive_msgok, <drive_msgboot, <drive_msgnofile, <drive_msgprotect, <drive_msgsyntax, <drive_msgbusy, <drive_msgread
    .byte <drive_msghelp, <drive_msgabout
drive_statushi:
    .byte >drive_msgok, >drive_msgboot, >drive_msgnofile, >drive_msgprotect, >drive_msgsyntax, >drive_msgbusy, >drive_msgread
    .byte >drive_msghelp, >drive_msgabout
drive_msghelp:
    .byte $46, $31, $20, $44, $49, $52, $20, $20, $46, $33, $20, $4c, $4f, $41, $44, $20, $20, $46, $35, $20, $4c, $4f, $41, $44, $2f, $52, $55, $4e, $20, $20, $46, $37, $20, $4d, $4c, 13  ; .byte "F1 DIR  F3 LOAD  F5 LOAD/RUN  F7 ML", 13
drive_msgabout:
    .byte $43, $4f, $50, $59, $52, $49, $47, $48, $54, $20, $53, $49, $54, $45, $4c, $45, $44, $47, $45, $52, $20, $53, $4f, $4c, $55, $54, $49, $4f, $4e, $53, $2c, $20, $32, $30, $32, $36, 13  ; .byte "COPYRIGHT SITELEDGER SOLUTIONS, 2026", 13
drive_msgok:
    .byte $30, $30, $2c, $4f, $4b, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "00,OK,00,00", 13
drive_msgboot:
    .byte $37, $33, $2c, $49, $46, $46, $59, $44, $4f, $53, $20, $31, $35, $34, $31, $20, $30, $2e, $33, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "73,IFFYDOS 1541 0.3,00,00", 13
drive_msgnofile:
    .byte $36, $32, $2c, $46, $49, $4c, $45, $20, $4e, $4f, $54, $20, $46, $4f, $55, $4e, $44, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "62,FILE NOT FOUND,00,00", 13
drive_msgprotect:
    .byte $32, $36, $2c, $57, $52, $49, $54, $45, $20, $50, $52, $4f, $54, $45, $43, $54, $20, $4f, $4e, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "26,WRITE PROTECT ON,00,00", 13
drive_msgsyntax:
    .byte $33, $30, $2c, $53, $59, $4e, $54, $41, $58, $20, $45, $52, $52, $4f, $52, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "30,SYNTAX ERROR,00,00", 13
drive_msgbusy:
    .byte $37, $30, $2c, $4e, $4f, $20, $43, $48, $41, $4e, $4e, $45, $4c, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "70,NO CHANNEL,00,00", 13
drive_msgread:
    .byte $32, $30, $2c, $52, $45, $41, $44, $20, $45, $52, $52, $4f, $52, $2c, $30, $30, $2c, $30, $30, 13  ; .byte "20,READ ERROR,00,00", 13
drive_prepare_stream:
    lda #18
    sta drive_track
    lda #0
    sta drive_sector
    sta drive_last
    sta drive_walking
    lda #3
    sta drive_walking+1  ; Hard upper limit for a 35-track file chain.
    jsr drive_read_sector
    bcc drive_anon_32
    jmp drive_disk_read_bad
drive_anon_32:
    lda drive_decoded+1
    sta drive_dirtrack
    lda drive_decoded+2
    sta drive_dirsector
    lda drive_filename
    cmp #$24
    beq drive_prepare_stream_local_listing
drive_prepare_stream_local_directory:
    jsr drive_read_directory
    bcc drive_anon_33
    jmp drive_disk_read_bad
drive_anon_33:
drive_prepare_stream_local_entry:
    ldx drive_dirslot
    lda drive_decoded+3,x
    and #$87
    cmp #$82
    beq drive_prepare_stream_local_check_name
    cmp #$81  ; @T may also open a closed SEQ on channel 2
    bne drive_prepare_stream_local_next
    lda drive_active
    cmp #2
    bne drive_prepare_stream_local_next
drive_prepare_stream_local_check_name:
    jsr drive_match_name
    bcs drive_prepare_stream_local_next
    ldx drive_dirslot
    lda drive_decoded+4,x
    sta drive_track
    lda drive_decoded+5,x
    sta drive_sector
    lda #2
    sta drive_stream
    jmp drive_read_file_sector
drive_prepare_stream_local_next:
    jsr drive_adv_directory
    bcc drive_prepare_stream_local_entry
    lda drive_dirtrack
    bne drive_prepare_stream_local_directory
    lda #2
    sta drive_statusid
    sec
    rts
drive_prepare_stream_local_listing:
; Normalize $, $:pattern and $0:pattern before filtering each entry.
    ldx #1
    cpx drive_fname_len
    beq drive_prepare_stream_local_pattern
    lda drive_filename,x
    cmp #$30
    bne drive_anon_34
    inx
drive_anon_34:
    cpx drive_fname_len
    beq drive_prepare_stream_local_pattern
    lda drive_filename,x
    cmp #$3a
    bne drive_prepare_stream_local_pattern
    inx
drive_prepare_stream_local_pattern:
    ldy #0
drive_prepare_stream_local_character:
    cpx drive_fname_len
    beq drive_prepare_stream_local_pattern_done
    lda drive_filename,x
    sta drive_filename,y
    iny
    inx
    bne drive_prepare_stream_local_character
drive_prepare_stream_local_pattern_done:
    sty drive_fname_len
    lda #0
    sta drive_free_blocks
    sta drive_free_blocks+1
    ldx #4
drive_prepare_stream_local_free:
    cpx #72  ; exclude the directory track
    beq drive_prepare_stream_local_skip_track
    lda drive_free_blocks
    clc
    adc drive_decoded+1,x
    sta drive_free_blocks
    bcc drive_prepare_stream_local_skip_track
    inc drive_free_blocks+1
drive_prepare_stream_local_skip_track:
    txa
    clc
    adc #4
    tax
    cpx #144
    bne drive_prepare_stream_local_free
    lda #1
    sta drive_basic_next
    lda #8
    sta drive_basic_next+1
    lda #3
    sta drive_stream
    lda #0
    sta drive_dirstate
    sta drive_linepos
    lda #1
    sta drive_linebuf
    lda #8
    sta drive_linebuf+1
; A nonzero BASIC link, block count and the disk title.
    lda #30  ; bytes in the header line, excluding PRG address
    jsr drive_dir_link
    sta drive_linebuf+2
    stx drive_linebuf+3
    lda #0
    sta drive_linebuf+4
    sta drive_linebuf+5
    lda #18  ; reverse-video header, reset by the following CR
    sta drive_linebuf+6
    lda #34
    sta drive_linebuf+7
    ldx #0
drive_prepare_stream_local_title:
    lda drive_decoded+1+$90,x
    cmp #$a0
    bne drive_anon_35
    lda #32
drive_anon_35:
    sta drive_linebuf+8,x
    inx
    cpx #16
    bne drive_prepare_stream_local_title
    lda #34
    sta drive_linebuf+24
    lda #32
    sta drive_linebuf+25
    sta drive_linebuf+28
    lda drive_decoded+1+$a2
    sta drive_linebuf+26
    lda drive_decoded+1+$a3
    sta drive_linebuf+27
    lda drive_decoded+1+$a5
    sta drive_linebuf+29
    lda drive_decoded+1+$a6
    sta drive_linebuf+30
    lda #0
    sta drive_linebuf+31
    lda #32
    sta drive_linelen
    lda #$ff
    sta drive_dirslot
    clc
    rts
drive_read_directory:
    jsr drive_count_sector
    bcs drive_disk_read_bad
    lda drive_dirtrack
    sta drive_track
    lda drive_dirsector
    sta drive_sector
    jsr drive_read_sector
    bcs drive_disk_read_bad
    lda drive_decoded+1
    sta drive_dirtrack
    lda drive_decoded+2
    sta drive_dirsector
    lda #0
    sta drive_dirslot
    clc
    rts
drive_adv_directory:
    lda drive_dirslot
    clc
    adc #32
    sta drive_dirslot
    rts
drive_count_sector:
    lda drive_walking
    bne drive_anon_36
    lda drive_walking+1
    beq drive_count_sector_local_end
    dec drive_walking+1
drive_anon_36:
    dec drive_walking
    clc
    rts
drive_count_sector_local_end:
    sec
    rts
drive_disk_read_bad:
    lda #6
    sta drive_statusid
    lda #0
    sta drive_head
    sec
    rts
drive_match_name:
    ldy #0
drive_match_name_local_cmp:
    cpy drive_fname_len
    beq drive_match_name_local_length
    lda drive_filename,y
    cmp #$2a
    beq drive_match_name_local_yes
    cmp #$3f
    bne drive_match_name_local_literal
    lda drive_decoded+6,x
    cmp #$a0
    beq drive_match_name_local_no
    jmp drive_match_name_local_next
drive_match_name_local_literal:
    cmp drive_decoded+6,x
    bne drive_match_name_local_no
drive_match_name_local_next:
    inx
    iny
    bne drive_match_name_local_cmp
drive_match_name_local_length:
    cpy #16
    beq drive_match_name_local_yes
    lda drive_decoded+6,x
    cmp #$a0
    bne drive_match_name_local_no
drive_match_name_local_yes:
    clc
    rts
drive_match_name_local_no:
    sec
    rts
drive_read_file_sector:
    jsr drive_count_sector
    bcs drive_disk_read_bad
    jsr drive_read_sector
    bcs drive_disk_read_bad
    lda drive_decoded+1
    sta drive_nexttrack
    lda drive_decoded+2
    sta drive_nextsector
    lda #2
    sta drive_filepos
    lda drive_nexttrack
    bne drive_read_file_sector_local_full
    lda drive_nextsector
    cmp #2
    bcc drive_disk_read_bad
    sta drive_fileend  ; final sector last used index
    clc
    rts
drive_read_file_sector_local_full:
    lda #$ff
    sta drive_fileend
    clc
    rts
drive_next_stream_byte:
    lda drive_stream
    cmp #3
    beq drive_next_dir_byte
    lda drive_filepos
    bne drive_next_stream_byte_local_have
    lda drive_nexttrack
    beq drive_next_stream_byte_local_bad
    sta drive_track
    lda drive_nextsector
    sta drive_sector
    jsr drive_read_file_sector
    bcs drive_next_stream_byte_local_bad
drive_next_stream_byte_local_have:
    ldx drive_filepos
    inc drive_filepos
    lda drive_nexttrack
    bne drive_next_stream_byte_local_byte
    cpx drive_fileend
    bne drive_next_stream_byte_local_byte
    lda #1
    sta drive_last
drive_next_stream_byte_local_byte:
    lda drive_decoded+1,x
    clc
    rts
drive_next_stream_byte_local_bad:
    sec
    rts
drive_next_dir_byte:
    ldx drive_linepos
    cpx drive_linelen
    beq drive_anon_37
    jmp drive_next_dir_byte_local_emit
drive_anon_37:
    lda drive_dirstate
    cmp #1
    bne drive_anon_38
    jmp drive_next_dir_byte_local_terminal
drive_anon_38:
    cmp #2
    bne drive_anon_39
    jmp drive_next_dir_byte_local_bad
drive_anon_39:
drive_next_dir_byte_local_find:
    lda drive_dirslot
    cmp #$ff
    bne drive_next_dir_byte_local_inspect
    lda drive_dirtrack
    bne drive_anon_40
    jmp drive_next_dir_byte_local_end
drive_anon_40:
    jsr drive_read_directory
    bcc drive_anon_41
    jmp drive_next_dir_byte_local_bad
drive_anon_41:
drive_next_dir_byte_local_inspect:
    ldx drive_dirslot
    lda drive_decoded+3,x
    bne drive_anon_42
    jmp drive_next_dir_byte_local_skip
drive_anon_42:
    sta drive_dtype
    lda drive_fname_len
    beq drive_next_dir_byte_local_matched
    jsr drive_match_name
    bcc drive_anon_43
    jmp drive_next_dir_byte_local_skip
drive_anon_43:
    ldx drive_dirslot
drive_next_dir_byte_local_matched:
    lda drive_decoded+31,x
    sta drive_linebuf+2
    lda drive_decoded+32,x
    sta drive_linebuf+3
; LINPRT prints the block count and one space. Pad small counts so the
; opening quote stays in column four throughout a normal 1541 directory.
    ldy #4
    lda drive_linebuf+3
    bne drive_next_dir_byte_local_quote
    lda drive_linebuf+2
    cmp #100
    bcs drive_next_dir_byte_local_quote
    pha
    lda #32
    sta drive_linebuf,y
    iny
    pla
    cmp #10
    bcs drive_next_dir_byte_local_quote
    lda #32
    sta drive_linebuf,y
    iny
drive_next_dir_byte_local_quote:
    lda #34
    sta drive_linebuf,y
    iny
    lda #16
    sta drive_wildpos  ; remaining filename cells, including name padding
drive_next_dir_byte_local_name:
    lda drive_decoded+6,x
    cmp #$a0
    beq drive_next_dir_byte_local_close_quote
    sta drive_linebuf,y
    inx
    iny
    dec drive_wildpos
    bne drive_next_dir_byte_local_name
drive_next_dir_byte_local_close_quote:
    lda #34
    sta drive_linebuf,y
    iny
    lda #32
drive_next_dir_byte_local_padding:
    ldx drive_wildpos
    beq drive_next_dir_byte_local_flags
    sta drive_linebuf,y
    iny
    dec drive_wildpos
    bne drive_next_dir_byte_local_padding
drive_next_dir_byte_local_flags:
    lda #32
    bit drive_dtype
    bmi drive_anon_44
    lda #$2a  ; bit 7 clear denotes an unclosed file
drive_anon_44:
    sta drive_linebuf,y
    iny
    lda drive_dtype
    and #7
    tax
    lda drive_typ1,x
    sta drive_linebuf,y
    lda drive_typ2,x
    sta drive_linebuf+1,y
    lda drive_typ3,x
    sta drive_linebuf+2,y
; The drive's byte-ready signal can set V asynchronously. Test bit 6
; using the accumulator so an ordinary file never gains a spurious '<'.
    lda drive_dtype
    and #$40
    tax
    lda #32
    cpx #0
    beq drive_anon_45
    lda #$3c
drive_anon_45:
    sta drive_linebuf+3,y
    lda #0
    sta drive_linebuf+4,y
    tya
    clc
    adc #5
    sta drive_linelen
    jsr drive_dir_link
    sta drive_linebuf
    stx drive_linebuf+1
    jsr drive_next_slot
    jmp drive_next_dir_byte_local_restart
drive_next_dir_byte_local_skip:
    jsr drive_next_slot
    jmp drive_next_dir_byte_local_find
drive_next_dir_byte_local_end:
    lda #17
    sta drive_linelen
    jsr drive_dir_link
    sta drive_linebuf
    stx drive_linebuf+1
    lda drive_free_blocks
    sta drive_linebuf+2
    lda drive_free_blocks+1
    sta drive_linebuf+3
    ldx #12
drive_next_dir_byte_local_free_msg:
    lda drive_free_msg,x
    sta drive_linebuf+4,x
    dex
    bpl drive_next_dir_byte_local_free_msg
    inc drive_dirstate
    jmp drive_next_dir_byte_local_restart
drive_next_dir_byte_local_terminal:
    lda #0
    sta drive_linebuf
    sta drive_linebuf+1
    inc drive_dirstate
    lda #2
    sta drive_linelen
drive_next_dir_byte_local_restart:
    ldx #0
    stx drive_linepos
drive_next_dir_byte_local_emit:
    inc drive_linepos
    lda drive_dirstate
    cmp #2
    bne drive_next_dir_byte_local_out
    lda drive_linepos
    cmp drive_linelen
    bne drive_next_dir_byte_local_out
    inc drive_last
drive_next_dir_byte_local_out:
    lda drive_linebuf,x
    clc
    rts
drive_next_dir_byte_local_bad:
    sec
    rts
drive_next_slot:
    jsr drive_adv_directory
    bcc drive_anon_46
    lda #$ff
    sta drive_dirslot
drive_anon_46:
    rts
drive_typ1:
    .byte $44, $53, $50, $55, $52, $3f, $3f, $3f  ; .byte "DSPUR???"
drive_typ2:
    .byte $45, $45, $52, $53, $45, $3f, $3f, $3f  ; .byte "EERSE???"
drive_typ3:
    .byte $4c, $51, $47, $52, $4c, $3f, $3f, $3f  ; .byte "LQGRL???"
drive_free_msg:
    .byte $42, $4c, $4f, $43, $4b, $53, $20, $46, $52, $45, $45, $2e, 0  ; .byte "BLOCKS FREE.", 0
drive_dir_link:
    clc
    adc drive_basic_next
    sta drive_basic_next
    bcc drive_anon_47
    inc drive_basic_next+1
drive_anon_47:
    ldx drive_basic_next+1
    rts
; Build a one-track map from actual GCR block links. The planner assigns
; logical file ordinals; capture then takes the next useful physical sector.
drive_link_track = $50  ; one byte per legal sector, up to 21
drive_link_sector = $65
drive_ordinals = $7a
drive_batch_track = $8f
drive_batch_sector = $90
drive_batch_left = $91
drive_ordinal_next = $92
drive_ordinal_now = $93
drive_piece = $94
drive_sector_bytes = $95
drive_scan_left = $96
drive_scan_budget = $97
drive_observed = $98
drive_track_count = $99
drive_scan_data = $04e8
drive_scan_plain = $04f0
drive_burst_start:
    lda #0
    sta drive_batch_left
    sta drive_ordinal_now
    sta drive_piece
    lda #1
    sta drive_ordinal_next
    lda drive_nexttrack
    sta drive_batch_track
    lda drive_nextsector
    sta drive_batch_sector
drive_burst_length:
    lda drive_decoded+1
    beq drive_burst_length_local_tail
    lda #254
    bne drive_burst_length_local_save
drive_burst_length_local_tail:
    lda drive_decoded+2
    cmp #2
    bcc drive_burst_bad
    sec
    sbc #1
drive_burst_length_local_save:
    sta drive_sector_bytes
    lda drive_grant_command
    cmp #$47
    bne drive_burst_length_local_ready
    ldx #31
drive_burst_length_local_legacy:
    lda drive_decoded+3+32*0,x
    sta drive_legacy_data+32*0,x
    lda drive_decoded+3+32*1,x
    sta drive_legacy_data+32*1,x
    lda drive_decoded+3+32*2,x
    sta drive_legacy_data+32*2,x
    lda drive_decoded+3+32*3,x
    sta drive_legacy_data+32*3,x
    lda drive_decoded+3+32*4,x
    sta drive_legacy_data+32*4,x
    lda drive_decoded+3+32*5,x
    sta drive_legacy_data+32*5,x
    lda drive_decoded+3+32*6,x
    sta drive_legacy_data+32*6,x
    lda drive_decoded+3+32*7,x
    sta drive_legacy_data+32*7,x
    dex
    bpl drive_burst_length_local_legacy
drive_burst_length_local_ready:
    clc
    rts
drive_burst_bad:
    sec
    rts

drive_burst_next_sector:
    lda #0
    sta drive_piece
    lda drive_batch_left
    bne drive_select_sector
    lda drive_batch_track
    beq drive_burst_bad
    sta drive_track
    cmp #36
    bcs drive_burst_bad
    jsr drive_seek
    bcs drive_burst_bad
    ldx drive_track
    lda drive_sectors_per_track-1,x
    sta drive_track_count
    jsr drive_index_track
    bcs drive_burst_bad
drive_burst_next_sector_local_chain:
    ldx drive_batch_sector
    cpx drive_track_count
    bcs drive_burst_bad
    lda drive_ordinals,x
    cmp #$ff
    bne drive_burst_bad  ; repeated link within this track
    lda drive_link_track,x
    cmp #$ff
    bne drive_burst_next_sector_local_known
; An unreadable unrelated block may leave the map incomplete. Resolve
; only a missing link that the actual file chain needs.
    stx drive_sector
    jsr drive_read_sector
    bcc drive_anon_48
    jmp drive_burst_bad
drive_anon_48:
    ldx drive_sector
    lda drive_decoded+1
    sta drive_link_track,x
    lda drive_decoded+2
    sta drive_link_sector,x
drive_burst_next_sector_local_known:
    lda drive_ordinal_next
    cmp #$ff
    beq drive_burst_bad  ; exceeds the addressable LOAD span
    sta drive_ordinals,x
    inc drive_ordinal_next
    inc drive_batch_left
    lda drive_link_sector,x
    sta drive_batch_sector
    lda drive_link_track,x
    sta drive_batch_track
    cmp drive_track
    beq drive_burst_next_sector_local_chain
drive_select_sector:
    lda #92
    sta drive_scan_budget
drive_select_sector_local_find:
    jsr drive_capture_header
    bcs drive_select_sector_local_again
    jsr drive_sector_from_header
    bcs drive_select_sector_local_again
    ldx drive_observed
    lda drive_ordinals,x
    cmp #$ff
    beq drive_select_sector_local_again
    jsr drive_capture_data
    bcs drive_select_sector_local_again
    jsr drive_decode_header
    bcs drive_select_sector_local_again
    lda drive_header+3
    cmp drive_track
    bne drive_select_sector_local_again
    lda drive_header+2
    cmp drive_observed
    bne drive_select_sector_local_again
    jsr drive_read_sector_body
    bcs drive_select_sector_local_again
    ldx drive_observed
    lda drive_decoded+1
    cmp drive_link_track,x
    beq drive_anon_49
    jmp drive_burst_bad
drive_anon_49:
    lda drive_decoded+2
    cmp drive_link_sector,x
    beq drive_anon_50
    jmp drive_burst_bad
drive_anon_50:
    lda drive_ordinals,x
    sta drive_ordinal_now
    lda #$ff
    sta drive_ordinals,x
    dec drive_batch_left
    jmp drive_burst_length
drive_select_sector_local_again:
    dec drive_scan_budget
    bne drive_select_sector_local_find
    sec
    rts

; The third decoded header byte straddles the third and fourth raw bytes.
drive_sector_from_header:
    lda drive_rawheader+3
    asl
    lda drive_rawheader+2
    rol
    and #31
    tax
    lda drive_gcr_inverse,x
    asl
    asl
    asl
    asl
    sta drive_observed
    lda drive_rawheader+3
    lsr
    lsr
    and #31
    tax
    lda drive_gcr_inverse,x
    ora drive_observed
    sta drive_observed
    cmp drive_track_count
    rts

drive_index_track:
    ldx #20
    lda #$ff
drive_index_clear:
    sta drive_link_track,x
    sta drive_ordinals,x
    dex
    bpl drive_index_clear
    lda drive_track_count
    sta drive_scan_left
    lda #92
    sta drive_scan_budget
drive_index_header:
    jsr drive_capture_header
    bcs drive_index_again
; Keep the data prefix before spending time validating the header.
    jsr drive_next_sync
    bcs drive_index_again
    ldx #0
drive_index_prefix:
drive___exp_76_wait:
    bvs drive___exp_76_ready
    lda drive_difr
    and #$40
    beq drive___exp_76_wait
    jmp drive_media_fail
drive___exp_76_ready:
    clv
    lda drive_diskpa
    sta drive_scan_data,x
    inx
    cpx #5
    bne drive_index_prefix
    jsr drive_decode_header
    bcs drive_index_again
    lda drive_header+3
    cmp drive_track
    bne drive_index_again
    ldx drive_header+2
    cpx drive_track_count
    bcs drive_index_again
    lda drive_link_track,x
    cmp #$ff
    bne drive_index_again
    lda #<drive_scan_data
    sta drive_rawptr
    lda #>drive_scan_data
    sta drive_rawptr+1
    lda #<drive_scan_plain
    sta drive_destptr
    lda #>drive_scan_plain
    sta drive_destptr+1
    lda #1
    sta drive_remain
    jsr drive_decode
    bcs drive_index_again
    lda drive_scan_plain
    cmp #7
    bne drive_index_again
    ldx drive_header+2
    lda drive_scan_plain+1
    sta drive_link_track,x
    lda drive_scan_plain+2
    sta drive_link_sector,x
    dec drive_scan_left
    beq drive_index_done
drive_index_again:
    dec drive_scan_budget
    bne drive_index_header
drive_index_done:
    clc
    rts
; SA14 read-only identification and sequenced read grants.
drive_reply = $06a0
drive_previous_frame = $0610
drive_shadow_valid = $ab
drive_replaying = $ac
drive_frame = $0500
drive_previous_extra = $0450
drive_token = $34
drive_sequence = $36
drive_requested = $38
drive_session = $3b
drive_crc_lo = $3c
drive_crc_hi = $3d
drive_resp_len = $3e
drive_framepos = $3f
drive_last_done = $41
drive_nonce = $0420  ; temporary only during identify, before any sector I/O
; CRC-16/CCITT-FALSE. seed $ffff, polynomial $1021, no reflection or XOR.
; Input A. The caller supplies crc_lo and crc_hi workspace.
drive_crc_init:
    lda #$ff
    sta drive_crc_lo
    sta drive_crc_hi
    rts
drive_crc_byte:
    eor drive_crc_hi
    tax
    lda drive_crc_lo
    eor drive_crc_table_hi,x
    sta drive_crc_hi
    lda drive_crc_table_lo,x
    sta drive_crc_lo
    rts
drive_crc_table_lo:
drive___exp_77_tc_count=256
drive___exp_77_tc_shift=8
drive___exp_77_tc_steps=8
    .byte 0
    .byte 33
    .byte 66
    .byte 99
    .byte 132
    .byte 165
    .byte 198
    .byte 231
    .byte 8
    .byte 41
    .byte 74
    .byte 107
    .byte 140
    .byte 173
    .byte 206
    .byte 239
    .byte 49
    .byte 16
    .byte 115
    .byte 82
    .byte 181
    .byte 148
    .byte 247
    .byte 214
    .byte 57
    .byte 24
    .byte 123
    .byte 90
    .byte 189
    .byte 156
    .byte 255
    .byte 222
    .byte 98
    .byte 67
    .byte 32
    .byte 1
    .byte 230
    .byte 199
    .byte 164
    .byte 133
    .byte 106
    .byte 75
    .byte 40
    .byte 9
    .byte 238
    .byte 207
    .byte 172
    .byte 141
    .byte 83
    .byte 114
    .byte 17
    .byte 48
    .byte 215
    .byte 246
    .byte 149
    .byte 180
    .byte 91
    .byte 122
    .byte 25
    .byte 56
    .byte 223
    .byte 254
    .byte 157
    .byte 188
    .byte 196
    .byte 229
    .byte 134
    .byte 167
    .byte 64
    .byte 97
    .byte 2
    .byte 35
    .byte 204
    .byte 237
    .byte 142
    .byte 175
    .byte 72
    .byte 105
    .byte 10
    .byte 43
    .byte 245
    .byte 212
    .byte 183
    .byte 150
    .byte 113
    .byte 80
    .byte 51
    .byte 18
    .byte 253
    .byte 220
    .byte 191
    .byte 158
    .byte 121
    .byte 88
    .byte 59
    .byte 26
    .byte 166
    .byte 135
    .byte 228
    .byte 197
    .byte 34
    .byte 3
    .byte 96
    .byte 65
    .byte 174
    .byte 143
    .byte 236
    .byte 205
    .byte 42
    .byte 11
    .byte 104
    .byte 73
    .byte 151
    .byte 182
    .byte 213
    .byte 244
    .byte 19
    .byte 50
    .byte 81
    .byte 112
    .byte 159
    .byte 190
    .byte 221
    .byte 252
    .byte 27
    .byte 58
    .byte 89
    .byte 120
    .byte 136
    .byte 169
    .byte 202
    .byte 235
    .byte 12
    .byte 45
    .byte 78
    .byte 111
    .byte 128
    .byte 161
    .byte 194
    .byte 227
    .byte 4
    .byte 37
    .byte 70
    .byte 103
    .byte 185
    .byte 152
    .byte 251
    .byte 218
    .byte 61
    .byte 28
    .byte 127
    .byte 94
    .byte 177
    .byte 144
    .byte 243
    .byte 210
    .byte 53
    .byte 20
    .byte 119
    .byte 86
    .byte 234
    .byte 203
    .byte 168
    .byte 137
    .byte 110
    .byte 79
    .byte 44
    .byte 13
    .byte 226
    .byte 195
    .byte 160
    .byte 129
    .byte 102
    .byte 71
    .byte 36
    .byte 5
    .byte 219
    .byte 250
    .byte 153
    .byte 184
    .byte 95
    .byte 126
    .byte 29
    .byte 60
    .byte 211
    .byte 242
    .byte 145
    .byte 176
    .byte 87
    .byte 118
    .byte 21
    .byte 52
    .byte 76
    .byte 109
    .byte 14
    .byte 47
    .byte 200
    .byte 233
    .byte 138
    .byte 171
    .byte 68
    .byte 101
    .byte 6
    .byte 39
    .byte 192
    .byte 225
    .byte 130
    .byte 163
    .byte 125
    .byte 92
    .byte 63
    .byte 30
    .byte 249
    .byte 216
    .byte 187
    .byte 154
    .byte 117
    .byte 84
    .byte 55
    .byte 22
    .byte 241
    .byte 208
    .byte 179
    .byte 146
    .byte 46
    .byte 15
    .byte 108
    .byte 77
    .byte 170
    .byte 139
    .byte 232
    .byte 201
    .byte 38
    .byte 7
    .byte 100
    .byte 69
    .byte 162
    .byte 131
    .byte 224
    .byte 193
    .byte 31
    .byte 62
    .byte 93
    .byte 124
    .byte 155
    .byte 186
    .byte 217
    .byte 248
    .byte 23
    .byte 54
    .byte 85
    .byte 116
    .byte 147
    .byte 178
    .byte 209
    .byte 240
drive_crc_table_hi:
drive___exp_78_tc_count=256
drive___exp_78_tc_shift=8
drive___exp_78_tc_steps=8
    .byte 0
    .byte 16
    .byte 32
    .byte 48
    .byte 64
    .byte 80
    .byte 96
    .byte 112
    .byte 129
    .byte 145
    .byte 161
    .byte 177
    .byte 193
    .byte 209
    .byte 225
    .byte 241
    .byte 18
    .byte 2
    .byte 50
    .byte 34
    .byte 82
    .byte 66
    .byte 114
    .byte 98
    .byte 147
    .byte 131
    .byte 179
    .byte 163
    .byte 211
    .byte 195
    .byte 243
    .byte 227
    .byte 36
    .byte 52
    .byte 4
    .byte 20
    .byte 100
    .byte 116
    .byte 68
    .byte 84
    .byte 165
    .byte 181
    .byte 133
    .byte 149
    .byte 229
    .byte 245
    .byte 197
    .byte 213
    .byte 54
    .byte 38
    .byte 22
    .byte 6
    .byte 118
    .byte 102
    .byte 86
    .byte 70
    .byte 183
    .byte 167
    .byte 151
    .byte 135
    .byte 247
    .byte 231
    .byte 215
    .byte 199
    .byte 72
    .byte 88
    .byte 104
    .byte 120
    .byte 8
    .byte 24
    .byte 40
    .byte 56
    .byte 201
    .byte 217
    .byte 233
    .byte 249
    .byte 137
    .byte 153
    .byte 169
    .byte 185
    .byte 90
    .byte 74
    .byte 122
    .byte 106
    .byte 26
    .byte 10
    .byte 58
    .byte 42
    .byte 219
    .byte 203
    .byte 251
    .byte 235
    .byte 155
    .byte 139
    .byte 187
    .byte 171
    .byte 108
    .byte 124
    .byte 76
    .byte 92
    .byte 44
    .byte 60
    .byte 12
    .byte 28
    .byte 237
    .byte 253
    .byte 205
    .byte 221
    .byte 173
    .byte 189
    .byte 141
    .byte 157
    .byte 126
    .byte 110
    .byte 94
    .byte 78
    .byte 62
    .byte 46
    .byte 30
    .byte 14
    .byte 255
    .byte 239
    .byte 223
    .byte 207
    .byte 191
    .byte 175
    .byte 159
    .byte 143
    .byte 145
    .byte 129
    .byte 177
    .byte 161
    .byte 209
    .byte 193
    .byte 241
    .byte 225
    .byte 16
    .byte 0
    .byte 48
    .byte 32
    .byte 80
    .byte 64
    .byte 112
    .byte 96
    .byte 131
    .byte 147
    .byte 163
    .byte 179
    .byte 195
    .byte 211
    .byte 227
    .byte 243
    .byte 2
    .byte 18
    .byte 34
    .byte 50
    .byte 66
    .byte 82
    .byte 98
    .byte 114
    .byte 181
    .byte 165
    .byte 149
    .byte 133
    .byte 245
    .byte 229
    .byte 213
    .byte 197
    .byte 52
    .byte 36
    .byte 20
    .byte 4
    .byte 116
    .byte 100
    .byte 84
    .byte 68
    .byte 167
    .byte 183
    .byte 135
    .byte 151
    .byte 231
    .byte 247
    .byte 199
    .byte 215
    .byte 38
    .byte 54
    .byte 6
    .byte 22
    .byte 102
    .byte 118
    .byte 70
    .byte 86
    .byte 217
    .byte 201
    .byte 249
    .byte 233
    .byte 153
    .byte 137
    .byte 185
    .byte 169
    .byte 88
    .byte 72
    .byte 120
    .byte 104
    .byte 24
    .byte 8
    .byte 56
    .byte 40
    .byte 203
    .byte 219
    .byte 235
    .byte 251
    .byte 139
    .byte 155
    .byte 171
    .byte 187
    .byte 74
    .byte 90
    .byte 106
    .byte 122
    .byte 10
    .byte 26
    .byte 42
    .byte 58
    .byte 253
    .byte 237
    .byte 221
    .byte 205
    .byte 189
    .byte 173
    .byte 157
    .byte 141
    .byte 124
    .byte 108
    .byte 92
    .byte 76
    .byte 60
    .byte 44
    .byte 28
    .byte 12
    .byte 239
    .byte 255
    .byte 207
    .byte 223
    .byte 175
    .byte 191
    .byte 143
    .byte 159
    .byte 110
    .byte 126
    .byte 78
    .byte 94
    .byte 46
    .byte 62
    .byte 14
    .byte 30
drive_control_open:
    lda drive_rxlen
    cmp #7
    bcs drive_anon_51
    jmp drive_control_open_local_regular
drive_anon_51:
    lda drive_rxname
    cmp #$49
    beq drive_anon_52
    jmp drive_control_open_local_regular
drive_anon_52:
    lda drive_rxname+1
    cmp #$46
    beq drive_anon_53
    jmp drive_control_open_local_regular
drive_anon_53:
    ldx drive_rxlen
    lda drive_rxname-4,x
    cmp #$2c
    beq drive_anon_54
    jmp drive_control_open_local_regular
drive_anon_54:
    lda drive_rxname-3,x
    cmp #$50
    beq drive_anon_55
    jmp drive_control_open_local_regular
drive_anon_55:
    lda drive_rxname-2,x
    cmp #$2c
    beq drive_anon_56
    jmp drive_control_open_local_regular
drive_anon_56:
    lda drive_rxname-1,x
    cmp #$52
    beq drive_anon_57
    jmp drive_control_open_local_regular
drive_anon_57:
    lda drive_rxname+2
    cmp #$51
    bne drive_control_open_local_token
    cpx #15
    bne drive_control_open_local_bad
    ldx #3
drive_control_open_local_validate:
    jsr drive_hex_digit
    bcs drive_control_open_local_bad
    cpx #11
    bne drive_control_open_local_validate
    inc drive_session
    lda drive_session
    eor drive_rxname+8
    sta drive_token
    lda drive_rxname+5
    eor #$ab
    sta drive_token+1
    lda #0
    sta drive_grant
    sta drive_last_done
    lda #1
    bne drive_control_open_local_kind
drive_control_open_local_token:
    lda drive_session
    beq drive_control_open_local_bad
    ldx #3
    jsr drive_hex_byte
    bcs drive_control_open_local_bad
    cmp drive_token+1
    bne drive_control_open_local_bad
    jsr drive_hex_byte
    bcs drive_control_open_local_bad
    cmp drive_token
    bne drive_control_open_local_bad
    lda drive_rxname+2
    cmp #$47
    beq drive_control_open_local_mode
    cmp #$54
    bne drive_control_open_local_block
drive_control_open_local_mode:
    sta drive_grant_command
    lda drive_rxlen
    cmp #11
    bne drive_control_open_local_bad
    lda #2
    bne drive_control_open_local_kind
drive_control_open_local_block:
    lda drive_rxlen
    cmp #15
    bne drive_control_open_local_bad
    jsr drive_hex_byte
    bcs drive_control_open_local_bad
    sta drive_requested+1
    jsr drive_hex_byte
    bcs drive_control_open_local_bad
    sta drive_requested
    lda drive_rxname+2
    cmp #$42
    bne drive_control_open_local_done
    lda #3
    bne drive_control_open_local_kind
drive_control_open_local_done:
    cmp #$44
    bne drive_control_open_local_bad
    lda #4
    bne drive_control_open_local_kind
drive_control_open_local_bad:
    lda #6
drive_control_open_local_kind:
    sta drive_control_kind
    clc
    rts
drive_control_open_local_regular:
    lda #0
    sta drive_control_kind
    sec
    rts
drive_hex_digit:
    lda drive_rxname,x
    inx
    cmp #$30
    bcc drive_hex_digit_local_bad
    cmp #($39+1)
    bcc drive_hex_digit_local_digit
    cmp #$41
    bcc drive_hex_digit_local_bad
    cmp #($46+1)
    bcs drive_hex_digit_local_bad
    sbc #6  ; carry clear from CMP above, subtract seven
drive_hex_digit_local_digit:
    and #15
    clc
    rts
drive_hex_digit_local_bad:
    sec
    rts
drive_hex_byte:
    jsr drive_hex_digit
    bcs drive_hex_byte_local_ret
    asl
    asl
    asl
    asl
    sta drive_framepos
    jsr drive_hex_digit
    bcs drive_hex_byte_local_ret
    ora drive_framepos
    clc
drive_hex_byte_local_ret:
    rts
drive_control_talk:
    lda drive_control_kind
    cmp #5
    bne drive_anon_58
    jmp drive_fast_transmit
drive_anon_58:
    cmp #1
    bne drive_control_talk_local_grant
    ldx #7
drive_control_talk_local_echo:
    lda drive_rxname+3,x
    sta drive_reply+4,x
    dex
    bpl drive_control_talk_local_echo
    lda #$49
    sta drive_reply
    lda #$46
    sta drive_reply+1
    lda #$51
    sta drive_reply+2
    lda #2
    sta drive_reply+3
    lda drive_token
    sta drive_reply+12
    lda drive_token+1
    sta drive_reply+13
    lda #128
    sta drive_reply+14
    lda #3
    sta drive_reply+15
    ldy #16
    jmp drive_control_talk_local_seal
drive_control_talk_local_grant:
    cmp #2
    bne drive_control_talk_local_block
    lda drive_active
    beq drive_anon_59
    jmp drive_control_talk_local_invalid
drive_anon_59:
    lda drive_stream
    cmp #1
    beq drive_anon_60
    jmp drive_control_talk_local_invalid
drive_anon_60:
    lda drive_filename
    cmp #$24
    bne drive_anon_61
    jmp drive_control_talk_local_invalid
drive_anon_61:
    jsr drive_prepare_stream
    bcc drive_anon_62
    jmp drive_control_talk_local_invalid
drive_anon_62:
    jsr drive_burst_start
    bcc drive_anon_63
    jmp drive_control_talk_local_invalid
drive_anon_63:
    lda #1
    sta drive_grant
    lda #0
    sta drive_last_done
    sta drive_cached
    sta drive_shadow_valid
    sta drive_replaying
    sta drive_sequence
    sta drive_sequence+1
    sta drive_frame+6
    sta drive_frame+7
    sta drive_frame+8
    lda drive_grant_command
    bne drive_control_talk_local_receipt
drive_control_talk_local_block:
    cmp #3
    bne drive_control_talk_local_done
    lda drive_grant
    beq drive_control_talk_local_invalid
    jsr drive_requested_frame
    bcs drive_control_talk_local_invalid
    lda #$42
    bne drive_control_talk_local_receipt
drive_control_talk_local_done:
    cmp #4
    bne drive_control_talk_local_invalid
    lda drive_requested
    cmp drive_sequence
    bne drive_control_talk_local_invalid
    lda drive_requested+1
    cmp drive_sequence+1
    bne drive_control_talk_local_invalid
    lda drive_last_done
    bne drive_control_talk_local_confirm
    lda drive_grant
    beq drive_control_talk_local_invalid
    lda drive_frame+1
    and #1
    beq drive_control_talk_local_invalid
    lda #0
    sta drive_grant
    inc drive_last_done
drive_control_talk_local_confirm:
    lda #$44
    bne drive_control_talk_local_receipt
drive_control_talk_local_invalid:
    lda #6
    sta drive_control_kind
    lda #$3f
drive_control_talk_local_receipt:
    sta drive_reply+1
    lda #$49
    sta drive_reply
    lda #1
    sta drive_reply+2
    lda drive_token
    sta drive_reply+3
    lda drive_token+1
    sta drive_reply+4
    ldx drive_sequence
    lda drive_sequence+1
    ldy drive_control_kind
    cpy #3
    bne drive_anon_64
    ldx drive_requested
    lda drive_requested+1
drive_anon_64:
    stx drive_reply+5
    sta drive_reply+6
    lda #128
    sta drive_reply+7
    ldy #8
drive_control_talk_local_seal:
    sty drive_resp_len
    jsr drive_crc_init
    ldy #0
drive_control_talk_local_sum:
    lda drive_reply,y
    jsr drive_crc_byte
    iny
    cpy drive_resp_len
    bne drive_control_talk_local_sum
    lda drive_crc_lo
    sta drive_reply,y
    iny
    lda drive_crc_hi
    sta drive_reply,y
    sty drive_resp_len
    lda #0
    sta drive_replypos
    sta drive_last
drive_control_talk_local_send:
    ldx drive_replypos
    cpx drive_resp_len
    bne drive_anon_65
    inc drive_last
drive_anon_65:
    lda drive_reply,x
    jsr drive_transmit
    inc drive_replypos
    lda drive_last
    beq drive_control_talk_local_send
    lda drive_control_kind
    cmp #3
    bne drive_control_talk_local_finished
    lda #5
    sta drive_control_kind
drive_control_talk_local_finished:
    jmp drive_talk_finished
drive_requested_frame:
    lda drive_replaying
    beq drive_anon_66
    jsr drive_swap_frames
    dec drive_replaying
drive_anon_66:
    lda drive_shadow_valid
    beq drive_fetch_frame
    lda drive_requested
    cmp drive_previous_frame+4
    bne drive_fetch_frame
    lda drive_requested+1
    cmp drive_previous_frame+5
    bne drive_fetch_frame
    jsr drive_swap_frames
    inc drive_replaying
    clc
    rts
drive_swap_frames:
    ldx #139
drive_swap_frames_local_swap:
    lda drive_frame,x
    ldy drive_previous_frame,x
    sta drive_previous_frame,x
    tya
    sta drive_frame,x
    dex
    cpx #$ff
    bne drive_swap_frames_local_swap
    lda drive_grant_command
    cmp #$54
    bne drive_swap_frames_local_exit
    ldx #125
drive_swap_frames_local_more:
    lda drive_frame+140,x
    ldy drive_previous_extra,x
    sta drive_previous_extra,x
    tya
    sta drive_frame+140,x
    dex
    bpl drive_swap_frames_local_more
drive_swap_frames_local_exit:
    rts
drive_fetch_frame:
    lda drive_requested
    cmp drive_sequence
    bne drive_fetch_frame_local_advance
    lda drive_requested+1
    cmp drive_sequence+1
    bne drive_fetch_frame_local_advance
    lda drive_cached
    beq drive_fetch_frame_local_fill
    clc
    rts
drive_fetch_frame_local_advance:
    lda drive_cached
    bne drive_anon_67
    jmp drive_fetch_frame_local_bad
drive_anon_67:
    lda drive_frame+1
    beq drive_anon_68
    jmp drive_fetch_frame_local_bad
drive_anon_68:
    lda drive_sequence
    clc
    adc #1
    cmp drive_requested
    beq drive_anon_69
    jmp drive_fetch_frame_local_bad
drive_anon_69:
    ldx drive_sequence+1
    cmp #0
    bne drive_anon_70
    inx
drive_anon_70:
    cpx drive_requested+1
    beq drive_anon_71
    jmp drive_fetch_frame_local_bad
drive_anon_71:
    sta drive_sequence
    stx drive_sequence+1
    lda drive_grant_command
    cmp #$54
    beq drive_fetch_frame_local_sector
    lda drive_piece
    bne drive_fetch_frame_local_sector
    lda drive_sector_bytes
    cmp #129
    bcc drive_fetch_frame_local_sector
    inc drive_piece
    bne drive_fetch_frame_local_fill
drive_fetch_frame_local_sector:
    jsr drive_burst_next_sector
    bcc drive_anon_72
    jmp drive_frame_media_error
drive_anon_72:
drive_fetch_frame_local_fill:
    lda #0
    sta drive_frame+1
    sta drive_frame+7
    lda drive_ordinal_now
    sta drive_frame+6
    lda drive_piece
    sta drive_frame+8
    ldx #0
    lda drive_sector_bytes
    ldy drive_grant_command
    cpy #$54
    beq drive_fetch_frame_local_final_piece
    ldy drive_piece
    beq drive_fetch_frame_local_first
    ldx #128
    sec
    sbc #128
    bne drive_fetch_frame_local_final_piece
drive_fetch_frame_local_first:
    cmp #129
    bcc drive_fetch_frame_local_final_piece
    lda #128
    bne drive_fetch_frame_local_copy
drive_fetch_frame_local_final_piece:
    ldy drive_batch_left
    bne drive_fetch_frame_local_copy
    ldy drive_batch_track
    bne drive_fetch_frame_local_copy
    inc drive_frame+1
drive_fetch_frame_local_copy:
    sta drive_framepos
    ldy drive_grant_command
    cpy #$54
    beq drive_fetch_frame_local_header
    and #$f8
    sta drive_wirebits
    ldy #0
    beq drive_fetch_frame_local_group_test
drive_fetch_frame_local_copy_eight:
    lda drive_legacy_data+0,x
    sta drive_frame+10+0,y
    lda drive_legacy_data+1,x
    sta drive_frame+10+1,y
    lda drive_legacy_data+2,x
    sta drive_frame+10+2,y
    lda drive_legacy_data+3,x
    sta drive_frame+10+3,y
    lda drive_legacy_data+4,x
    sta drive_frame+10+4,y
    lda drive_legacy_data+5,x
    sta drive_frame+10+5,y
    lda drive_legacy_data+6,x
    sta drive_frame+10+6,y
    lda drive_legacy_data+7,x
    sta drive_frame+10+7,y
    txa
    clc
    adc #8
    tax
    tya
    clc
    adc #8
    tay
drive_fetch_frame_local_group_test:
    cpy drive_wirebits
    bne drive_fetch_frame_local_copy_eight
drive_fetch_frame_local_byte:
    cpy drive_framepos
    beq drive_fetch_frame_local_header
    lda drive_legacy_data,x
    sta drive_frame+10,y
    inx
    iny
    bne drive_fetch_frame_local_byte
drive_fetch_frame_local_header:
    lda #1
    sta drive_frame
    lda drive_token
    sta drive_frame+2
    lda drive_token+1
    sta drive_frame+3
    lda drive_sequence
    sta drive_frame+4
    lda drive_sequence+1
    sta drive_frame+5
    lda drive_framepos
    sta drive_frame+9
; Common sector lengths stay in a straight-line CRC loop; no lookup or
; padding assumption depends on file contents.
    lda #$ff
    ldx #$ff
    eor drive_frame+0
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+1
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+2
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+3
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+4
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+5
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+6
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+7
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+8
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    eor drive_frame+9
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy #0
    cpy drive_framepos
    bne drive_anon_73
    jmp drive_fetch_frame_local_seal_crc
drive_anon_73:
; This bank also carries the host receiver. Reuse an eight-byte CRC loop
; for each group and the common tail for the last zero to seven bytes.
    sty drive_wirebits
    sta drive_crc_hi
    lda drive_framepos
    and #$f8
    sta drive_stock_crc_limit
    lda drive_crc_hi
    cpy drive_stock_crc_limit
    beq drive_fetch_frame_local_tail
drive_fetch_frame_local_eight:
    ldy drive_wirebits
    eor drive_frame+10+0,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+1,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+2,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+3,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+4,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+5,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+6,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    eor drive_frame+10+7,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    sta drive_crc_hi
    lda drive_wirebits
    clc
    adc #8
    tay
    sty drive_wirebits
    lda drive_crc_hi
    cpy drive_stock_crc_limit
    bne drive_fetch_frame_local_eight
drive_fetch_frame_local_tail:
    cpy drive_framepos
    beq drive_fetch_frame_local_seal_crc
    sty drive_wirebits
    eor drive_frame+10,y
    tay
    txa
    eor drive_crc_table_hi,y
    ldx drive_crc_table_lo,y
    ldy drive_wirebits
    iny
    bne drive_fetch_frame_local_tail
drive_fetch_frame_local_seal_crc:
    sta drive_frame+11,y
    txa
    sta drive_frame+10,y
    lda drive_grant_command
    cmp #$54
    bne drive_fetch_frame_local_sealed
; The last word has a fixed wire size. Clear every unused byte.
    lda #0
drive_fetch_frame_local_pad:
    sta drive_frame+12,y
    iny
    bne drive_fetch_frame_local_pad
    sta drive_frame+268
    sta drive_frame+269
    sta drive_frame+270
    sta drive_frame+271
drive_fetch_frame_local_sealed:
    lda #1
    sta drive_cached
    clc
    rts
drive_fetch_frame_local_bad:
    sec
    rts
drive_frame_media_error:
; Prefetch may already have changed the sequence and the staging buffer.
; End the grant before a retry can mistake those bytes for a frame.
    lda #0
    sta drive_grant
    sta drive_cached
    sec
    rts
; Receiver holds CLK while it gives up DATA from the ordinary TALK turnaround.
; A DATA acknowledgement and a released CLK form the private handover.
drive_fast_transmit:
    ldx #0
    ldy #0
drive___exp_101_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_74
    jmp drive_phase_change
drive_anon_74:
    lda drive_port
    and #1
    beq drive___exp_101_found
    dey
    bne drive___exp_101_repeat
    dex
    bne drive___exp_101_repeat
    jmp drive_idle
drive___exp_101_found:
drive_fast_offer:
    lda #2
    sta drive_port
    ldx #0
    ldy #0
drive___exp_105_repeat:
    lda drive_port
    eor drive_phase
    bpl drive_anon_75
    jmp drive_phase_change
drive_anon_75:
    lda drive_port
    and #4
    beq drive___exp_105_found
    dey
    bne drive___exp_105_repeat
    dex
    bne drive___exp_105_repeat
    jmp drive_idle
drive___exp_105_found:
    lda #0
    sta drive_port
    lda drive_grant_command
    cmp #$54
    bne drive_anon_76
    jmp drive_fast_group_send
drive_anon_76:
    ldy #0
drive_fast_tx_byte:
    ldx drive_frame,y
; The receiver asserts CLK to request a byte. Acknowledge on DATA, then
; use its release of CLK as the timing reference for four two-bit symbols.
    lda #4
    stx drive_wirevalue
    ldx #0
drive_fast_tx_byte_local_request:
    bit drive_port
    bpl drive_anon_77
    jmp drive_fast_aborted
drive_anon_77:
    bne drive_fast_tx_byte_local_ack
    dex
    bne drive_fast_tx_byte_local_request
    bne drive_anon_78
    jmp drive_fast_aborted
drive_anon_78:
drive_fast_tx_byte_local_ack:
    ldx drive_wirevalue
    lda #2
    sta drive_port
    lda #4
; A bounded wait also permits a receiver to postpone a byte across VIC DMA.
    sty drive_wirebits
    ldy #0
drive_fast_tx_byte_local_edge:
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bit drive_port
    beq drive_fast_tx_byte_local_start
    bpl drive_anon_79
    jmp drive_fast_aborted
drive_anon_79:
    dey
    bne drive_fast_tx_byte_local_edge
    bne drive_anon_80
    jmp drive_fast_aborted
drive_anon_80:
drive_fast_tx_byte_local_start:
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    lda #0
    sta drive_port
    ldy drive_wirebits
    iny
    tya
    sec
    sbc #12
    bcs drive_anon_81
    jmp drive_fast_tx_byte
drive_anon_81:
    cmp drive_frame+9
    bcs drive_anon_82
    jmp drive_fast_tx_byte
drive_anon_82:
drive_fast_frame_sent:
    lda drive_replaying
    beq drive_fast_frame_sent_local_new
    jsr drive_swap_frames
    dec drive_replaying
    jmp drive_fast_request
drive_fast_frame_sent_local_new:
    lda drive_frame+1
    beq drive_anon_83
    jmp drive_fast_aborted
drive_anon_83:
; Keep the transmitted frame until the receiver has accepted it. Prepare
; the next physical sector/fragment while the C64 verifies and places it.
    ldx #34
drive_fast_frame_sent_local_remember:
    lda drive_frame+0*35,x
    sta drive_previous_frame+0*35,x
    lda drive_frame+1*35,x
    sta drive_previous_frame+1*35,x
    lda drive_frame+2*35,x
    sta drive_previous_frame+2*35,x
    lda drive_frame+3*35,x
    sta drive_previous_frame+3*35,x
    dex
    bpl drive_fast_frame_sent_local_remember
    lda drive_grant_command
    cmp #$54
    bne drive_fast_frame_sent_local_remembered
    ldx #41
drive_fast_frame_sent_local_more:
    lda drive_frame+140+0*42,x
    sta drive_previous_extra+0*42,x
    lda drive_frame+140+1*42,x
    sta drive_previous_extra+1*42,x
    lda drive_frame+140+2*42,x
    sta drive_previous_extra+2*42,x
    dex
    bpl drive_fast_frame_sent_local_more
drive_fast_frame_sent_local_remembered:
    lda #1
    sta drive_shadow_valid
    lda drive_sequence
    clc
    adc #1
    sta drive_requested
    lda drive_sequence+1
    adc #0
    sta drive_requested+1
    jsr drive_fetch_frame
    bcs drive_fast_aborted
drive_fast_request:
    ldy #0
    ldx #0
drive_fast_request_local_held:
    lda drive_port
    bpl drive_anon_84
    jmp drive_attention
drive_anon_84:
    and #4
    beq drive_anon_85
    jmp drive_fast_offer
drive_anon_85:
    dex
    bne drive_fast_request_local_held
    dey
    bne drive_fast_request_local_held
drive_fast_aborted:
    lda #0
    sta drive_port
    sta drive_outbits
    lda #3
    sta drive_control_kind
    jmp drive_wait_attention

; Original line patterns for the four successive two-bit fields of a byte.
    .fill $9800-*, $ff
drive_dibits:
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 2
    .byte 8
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 10
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 2
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 8
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0
    .byte 0

; Eight bytes between receiver-paced word boundaries. DATA held low means ready.
; The C64 requests the word on CLK. Raising DATA establishes the timing origin.
drive_fast_group_send:
    jsr drive_delay_28
    lda #34
    sta drive_word_count
    lda #0
    sta drive_word_spill
    tay
drive_fast_group_send_local_word:
    lda #2
    sta drive_port
    lda #4
    ldx #0
drive_fast_group_send_local_request:
    bit drive_port
    bpl drive_anon_86
    jmp drive_fast_aborted
drive_anon_86:
    bne drive_fast_group_send_local_start
    dex
    bne drive_fast_group_send_local_request
    jmp drive_fast_aborted
drive_fast_group_send_local_start:
    lda #0
    sta drive_port
    ldx drive_frame,y
    nop
    nop
    nop
    nop
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+0+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+1+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+2+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+3+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+4+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+5+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    ldx drive_frame+6+1,y
    lda drive_dibits+0*256,x
    sta drive_port
    nop
    lda drive_dibits+1*256,x
    sta drive_port
    nop
    lda drive_dibits+2*256,x
    sta drive_port
    nop
    lda drive_dibits+3*256,x
    sta drive_port
    nop
    nop
; Hold the last symbol past the last receiver sample.
    nop
    nop
    nop
    nop
    lda #0
    sta drive_port
    dec drive_word_count
    beq drive_fast_group_send_local_done
    tya
    clc
    adc #8
    tay
    beq drive_anon_87
    jmp drive_fast_group_send_local_word
drive_anon_87:
    jsr drive_swap_spill
    inc drive_word_spill
    jmp drive_fast_group_send_local_word
drive_fast_group_send_local_done:
    lda drive_word_spill
    beq drive_anon_88
    jsr drive_swap_spill
drive_anon_88:
    jmp drive_fast_frame_sent
drive_swap_spill:
    ldx #15
drive_swap_spill_local_swap:
    lda drive_frame,x
    pha
    lda drive_frame+256,x
    sta drive_frame,x
    pla
    sta drive_frame+256,x
    dex
    bpl drive_swap_spill_local_swap
    rts
; Decode a complete captured sector. The ten-bit alphabet contains only 256
; legal pairs. Zero entries share a rare check with the real encoding of $00.

drive_gcr_output = $9a
drive_decode_sector:
    lda #0
    sta drive_rawptr
    sta drive_gcr_output
    tax
drive_gcr_next:
    lda drive_lane_a,x
    bne drive_gcr_next_local_a
    lda drive_lane0,x
    cmp #$52
    beq drive_anon_89
    jmp drive_gcr_invalid
drive_anon_89:
    lda drive_lane1,x
    and #$c0
    cmp #$80
    beq drive_anon_90
    jmp drive_gcr_invalid
drive_anon_90:
    lda #0
drive_gcr_next_local_a:
    ldy drive_gcr_output
    sta drive_decoded,y
    ldy drive_lane1+65*0,x
    lda drive_gcr_page_b,y
    sta drive_rawptr+1
    lda drive_gcr_l4,y
    sta drive_group
    ldy drive_lane2+65*0,x
    lda drive_gcr_r4,y
    ora drive_group
    tay
    lda (drive_rawptr),y
    bne drive___exp_124_valid
    cpy #$4a
    bne drive___exp_124_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_pairs)+1
    beq drive_anon_91
drive___exp_124_invalid:
    sec
    rts
drive_anon_91:
    lda #0
drive___exp_124_valid:
    ldy drive_gcr_output
    sta drive_decoded+1+0,y
    ldy drive_lane1+65*1,x
    lda drive_gcr_page_c,y
    sta drive_rawptr+1
    lda drive_gcr_l6,y
    sta drive_group
    ldy drive_lane2+65*1,x
    lda drive_gcr_r2,y
    ora drive_group
    tay
    lda (drive_rawptr),y
    bne drive___exp_125_valid
    cpy #$4a
    bne drive___exp_125_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_pairs)+1
    beq drive_anon_92
drive___exp_125_invalid:
    sec
    rts
drive_anon_92:
    lda #0
drive___exp_125_valid:
    ldy drive_gcr_output
    sta drive_decoded+1+1,y
    lda drive_lane_d,x
    bne drive_gcr_d
    lda drive_lane4,x
    cmp #$4a
    bne drive_gcr_invalid
    lda drive_lane3,x
    and #3
    cmp #1
    bne drive_gcr_invalid
    lda #0
drive_gcr_d:
    ldy drive_gcr_output
    sta drive_decoded+3,y
    inx
    cpx #64
    beq drive_gcr_last
    tya
    clc
    adc #4
    sta drive_gcr_output
    jmp drive_gcr_next
drive_gcr_invalid:
    sec
    rts
drive_gcr_last:
; Group 64 supplies byte 255, the sector checksum and the two padding
; bytes. Reuse the generic group decoder for this single non-wrapping tail.
    lda drive_lane0+64
    sta drive_scan_data
    lda drive_lane1+64
    sta drive_scan_data+1
    lda drive_lane2+64
    sta drive_scan_data+2
    lda drive_lane3+64
    sta drive_scan_data+3
    lda drive_lane4+64
    sta drive_scan_data+4
    lda #<drive_scan_data
    sta drive_rawptr
    lda #>drive_scan_data
    sta drive_rawptr+1
    lda #<(drive_decoded+256)
    sta drive_destptr
    lda #>(drive_decoded+256)
    sta drive_destptr+1
    lda #1
    sta drive_remain
    jmp drive_decode
; A public disk header is two five-byte GCR groups. Check every symbol,
; including the two padding bytes, using the same ten-bit alphabet as data.
drive_unpack_header:
    lda #0
    sta drive_rawptr
    ldx #0
    sta drive_gcr_output
drive_unpack_header_group:
    ldy drive_rawheader+1,x
    lda drive_gcr_page_a,y
    sta drive_rawptr+1
    ldy drive_rawheader,x
    lda (drive_rawptr),y
    bne drive___exp_126_valid
    cpy #$52
    bne drive___exp_126_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_left)+2
    beq drive_anon_93
drive___exp_126_invalid:
    sec
    rts
drive_anon_93:
    lda #0
drive___exp_126_valid:
    ldy drive_gcr_output
    sta drive_header,y
    ldy drive_rawheader+1+0,x
    lda drive_gcr_page_b,y
    sta drive_rawptr+1
    lda drive_gcr_l4,y
    sta drive_group
    ldy drive_rawheader+2+0,x
    lda drive_gcr_r4,y
    ora drive_group
    tay
    lda (drive_rawptr),y
    bne drive___exp_127_valid
    cpy #$4a
    bne drive___exp_127_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_pairs)+1
    beq drive_anon_94
drive___exp_127_invalid:
    sec
    rts
drive_anon_94:
    lda #0
drive___exp_127_valid:
    ldy drive_gcr_output
    sta drive_header+1+0,y
    ldy drive_rawheader+1+1,x
    lda drive_gcr_page_c,y
    sta drive_rawptr+1
    lda drive_gcr_l6,y
    sta drive_group
    ldy drive_rawheader+2+1,x
    lda drive_gcr_r2,y
    ora drive_group
    tay
    lda (drive_rawptr),y
    bne drive___exp_128_valid
    cpy #$4a
    bne drive___exp_128_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_pairs)+1
    beq drive_anon_95
drive___exp_128_invalid:
    sec
    rts
drive_anon_95:
    lda #0
drive___exp_128_valid:
    ldy drive_gcr_output
    sta drive_header+1+1,y
    ldy drive_rawheader+3,x
    lda drive_gcr_page_d,y
    sta drive_rawptr+1
    ldy drive_rawheader+4,x
    lda (drive_rawptr),y
    bne drive___exp_129_valid
    cpy #$4a
    bne drive___exp_129_invalid
    lda drive_rawptr+1
    cmp #(>drive_gcr_pairs)+1
    beq drive_anon_96
drive___exp_129_invalid:
    sec
    rts
drive_anon_96:
    lda #0
drive___exp_129_valid:
    ldy drive_gcr_output
    sta drive_header+3,y
    cpx #5
    beq drive_unpack_header_group_local_done
    ldx #5
    lda #4
    sta drive_gcr_output
    jmp drive_unpack_header_group
drive_unpack_header_group_local_done:
    clc
    rts
    .fill $9f00-*, $ff
drive_gcr_pairs:
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 136, 128, 129, 0, 140, 132, 133
    .byte 0, 0, 130, 131, 0, 143, 134, 135, 0, 137, 138, 139, 0, 141, 142, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 1, 0, 12, 4, 5
    .byte 0, 0, 2, 3, 0, 15, 6, 7, 0, 9, 10, 11, 0, 13, 14, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 24, 16, 17, 0, 28, 20, 21
    .byte 0, 0, 18, 19, 0, 31, 22, 23, 0, 25, 26, 27, 0, 29, 30, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 200, 192, 193, 0, 204, 196, 197
    .byte 0, 0, 194, 195, 0, 207, 198, 199, 0, 201, 202, 203, 0, 205, 206, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 72, 64, 65, 0, 76, 68, 69
    .byte 0, 0, 66, 67, 0, 79, 70, 71, 0, 73, 74, 75, 0, 77, 78, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 88, 80, 81, 0, 92, 84, 85
    .byte 0, 0, 82, 83, 0, 95, 86, 87, 0, 89, 90, 91, 0, 93, 94, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 40, 32, 33, 0, 44, 36, 37
    .byte 0, 0, 34, 35, 0, 47, 38, 39, 0, 41, 42, 43, 0, 45, 46, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 56, 48, 49, 0, 60, 52, 53
    .byte 0, 0, 50, 51, 0, 63, 54, 55, 0, 57, 58, 59, 0, 61, 62, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 248, 240, 241, 0, 252, 244, 245
    .byte 0, 0, 242, 243, 0, 255, 246, 247, 0, 249, 250, 251, 0, 253, 254, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 104, 96, 97, 0, 108, 100, 101
    .byte 0, 0, 98, 99, 0, 111, 102, 103, 0, 105, 106, 107, 0, 109, 110, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 120, 112, 113, 0, 124, 116, 117
    .byte 0, 0, 114, 115, 0, 127, 118, 119, 0, 121, 122, 123, 0, 125, 126, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 152, 144, 145, 0, 156, 148, 149
    .byte 0, 0, 146, 147, 0, 159, 150, 151, 0, 153, 154, 155, 0, 157, 158, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 168, 160, 161, 0, 172, 164, 165
    .byte 0, 0, 162, 163, 0, 175, 166, 167, 0, 169, 170, 171, 0, 173, 174, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 184, 176, 177, 0, 188, 180, 181
    .byte 0, 0, 178, 179, 0, 191, 182, 183, 0, 185, 186, 187, 0, 189, 190, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 216, 208, 209, 0, 220, 212, 213
    .byte 0, 0, 210, 211, 0, 223, 214, 215, 0, 217, 218, 219, 0, 221, 222, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 232, 224, 225, 0, 236, 228, 229
    .byte 0, 0, 226, 227, 0, 239, 230, 231, 0, 233, 234, 235, 0, 237, 238, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
drive_gcr_left:
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 136, 140, 0, 143, 137, 141
    .byte 0, 0, 8, 12, 0, 15, 9, 13, 0, 0, 24, 28, 0, 31, 25, 29
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 200, 204, 0, 207, 201, 205
    .byte 0, 0, 72, 76, 0, 79, 73, 77, 0, 0, 88, 92, 0, 95, 89, 93
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 40, 44, 0, 47, 41, 45, 0, 0, 56, 60, 0, 63, 57, 61
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 248, 252, 0, 255, 249, 253
    .byte 0, 0, 104, 108, 0, 111, 105, 109, 0, 0, 120, 124, 0, 127, 121, 125
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 152, 156, 0, 159, 153, 157
    .byte 0, 0, 168, 172, 0, 175, 169, 173, 0, 0, 184, 188, 0, 191, 185, 189
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 216, 220, 0, 223, 217, 221
    .byte 0, 0, 232, 236, 0, 239, 233, 237, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 128, 132, 130, 134, 138, 142
    .byte 0, 0, 0, 4, 2, 6, 10, 14, 0, 0, 16, 20, 18, 22, 26, 30
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 192, 196, 194, 198, 202, 206
    .byte 0, 0, 64, 68, 66, 70, 74, 78, 0, 0, 80, 84, 82, 86, 90, 94
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 32, 36, 34, 38, 42, 46, 0, 0, 48, 52, 50, 54, 58, 62
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 240, 244, 242, 246, 250, 254
    .byte 0, 0, 96, 100, 98, 102, 106, 110, 0, 0, 112, 116, 114, 118, 122, 126
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 144, 148, 146, 150, 154, 158
    .byte 0, 0, 160, 164, 162, 166, 170, 174, 0, 0, 176, 180, 178, 182, 186, 190
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 208, 212, 210, 214, 218, 222
    .byte 0, 0, 224, 228, 226, 230, 234, 238, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 129, 133, 131, 135, 139, 0
    .byte 0, 0, 1, 5, 3, 7, 11, 0, 0, 0, 17, 21, 19, 23, 27, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 193, 197, 195, 199, 203, 0
    .byte 0, 0, 65, 69, 67, 71, 75, 0, 0, 0, 81, 85, 83, 87, 91, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 33, 37, 35, 39, 43, 0, 0, 0, 49, 53, 51, 55, 59, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 241, 245, 243, 247, 251, 0
    .byte 0, 0, 97, 101, 99, 103, 107, 0, 0, 0, 113, 117, 115, 119, 123, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 145, 149, 147, 151, 155, 0
    .byte 0, 0, 161, 165, 163, 167, 171, 0, 0, 0, 177, 181, 179, 183, 187, 0
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 209, 213, 211, 215, 219, 0
    .byte 0, 0, 225, 229, 227, 231, 235, 0, 0, 0, 0, 0, 0, 0, 0, 0
drive_gcr_page_a:
    .byte (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0
    .byte (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0
    .byte (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0
    .byte (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0, (>drive_gcr_left)+0
    .byte (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1
    .byte (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1
    .byte (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1
    .byte (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1, (>drive_gcr_left)+1
    .byte (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2
    .byte (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2
    .byte (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2
    .byte (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2, (>drive_gcr_left)+2
    .byte (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3
    .byte (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3
    .byte (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3
    .byte (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3, (>drive_gcr_left)+3
drive_gcr_page_b:
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0
    .byte (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1
    .byte (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2
    .byte (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0
    .byte (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1
    .byte (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2
    .byte (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0
    .byte (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1
    .byte (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2
    .byte (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0
    .byte (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1
    .byte (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2
    .byte (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
drive_gcr_page_c:
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+3
drive_gcr_page_d:
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
    .byte (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3, (>drive_gcr_pairs)+0, (>drive_gcr_pairs)+1, (>drive_gcr_pairs)+2, (>drive_gcr_pairs)+3
drive_gcr_l4:
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
    .byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
drive_gcr_r4:
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
    .byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
    .byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3
    .byte 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4
    .byte 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5
    .byte 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6
    .byte 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7
    .byte 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8
    .byte 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9
    .byte 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10
    .byte 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
    .byte 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12
    .byte 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13
    .byte 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14
    .byte 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15
drive_gcr_l6:
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
    .byte 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192, 0, 64, 128, 192
drive_gcr_r2:
    .byte 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3
    .byte 4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6, 7, 7, 7, 7
    .byte 8, 8, 8, 8, 9, 9, 9, 9, 10, 10, 10, 10, 11, 11, 11, 11
    .byte 12, 12, 12, 12, 13, 13, 13, 13, 14, 14, 14, 14, 15, 15, 15, 15
    .byte 16, 16, 16, 16, 17, 17, 17, 17, 18, 18, 18, 18, 19, 19, 19, 19
    .byte 20, 20, 20, 20, 21, 21, 21, 21, 22, 22, 22, 22, 23, 23, 23, 23
    .byte 24, 24, 24, 24, 25, 25, 25, 25, 26, 26, 26, 26, 27, 27, 27, 27
    .byte 28, 28, 28, 28, 29, 29, 29, 29, 30, 30, 30, 30, 31, 31, 31, 31
    .byte 32, 32, 32, 32, 33, 33, 33, 33, 34, 34, 34, 34, 35, 35, 35, 35
    .byte 36, 36, 36, 36, 37, 37, 37, 37, 38, 38, 38, 38, 39, 39, 39, 39
    .byte 40, 40, 40, 40, 41, 41, 41, 41, 42, 42, 42, 42, 43, 43, 43, 43
    .byte 44, 44, 44, 44, 45, 45, 45, 45, 46, 46, 46, 46, 47, 47, 47, 47
    .byte 48, 48, 48, 48, 49, 49, 49, 49, 50, 50, 50, 50, 51, 51, 51, 51
    .byte 52, 52, 52, 52, 53, 53, 53, 53, 54, 54, 54, 54, 55, 55, 55, 55
    .byte 56, 56, 56, 56, 57, 57, 57, 57, 58, 58, 58, 58, 59, 59, 59, 59
    .byte 60, 60, 60, 60, 61, 61, 61, 61, 62, 62, 62, 62, 63, 63, 63, 63
; Copyright Siteledger Solutions, 2026
; A host-only reset can leave the drive running IffyDOS. Serve the same
; immutable bootstrap and receiver that stock DOS reads from this expansion.
