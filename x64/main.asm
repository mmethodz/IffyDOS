; Copyright Siteledger Solutions, 2026
; Assemble at execution addresses. Build the packing target to export.
RESIDENT_CRC = 0
; Stage one runs in the 192-byte cassette buffer after drive identification.
; Stock DOS supplies the C64 receiver through its ordinary M-R command.
; Copyright Siteledger Solutions, 2026
; Original receiver-paced bootstrap with four two-bit symbols per byte.
; Both processors use 15-cycle symbol cells after the ready/request handshake.
boot_crc = $fb
boot_latch = $fd
boot_latch_xor = $fe
boot_finish = $e4a4  ; the patched KERNAL's existing CLRCHN/CLOSE helper
; Cold startup keeps the stock BASIC free-memory text. This short entry
; fetches only the original expansion bootstrap through the stock command channel.
__TAPE_LOAD__ = $ce00
__TAPE_RUN__ = $033c
__TAPE_SIZE__ = installer_end - $033c
; Loaded from the 1541-II expansion into C64 RAM outside BASIC's workspace.
host_STOCK_PATCH = 1
host_PROMPT_CRC = 1
host_peerwork = $ce00
host_old_crunch = $cfd0
host_old_keys = $cfd2
host_old_input = $cfd4
host_unit = $cfd6
host_operation = $cfd7
host_name_len = $cfd8
host_name_start = $cfd9
host_dir_low = $cfda
host_default_unit = $cfdb
host_quoted = $cfdc
host_listing_end = $cfdd

; C64 installer
.org $033c
host_start_pair:
    lda #8
    sta host_peer_request
    jsr host_unit_idle
    bcc host_anon_1
    jmp host_start_pair_local_return
host_anon_1:
    lda #0
    sta host_pair_serial
    sta host_visible_requested
    sta host_display_saved
    sta host_peer_unit
    sta host_peer_frames
    lda #24
    sta host_listing_end
    lda #8
    sta host_default_unit
; M-E is sent only after the ROM bootstrap identified the expansion.
    lda #5
    ldx #<host_enter_command
    ldy #>host_enter_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs host_start_pair_local_return
    lda #15
    jsr $ffc3
    bcs host_start_pair_local_return
    ldx #8
    jsr host_pair_unit
    bcs host_start_pair_local_return
    php
    sei
    lda $0330
    sta host_previous_load
    lda $0331
    sta host_previous_load+1
    lda #<host_prompt_load
    sta $0330
    lda #>host_prompt_load
    sta $0331
    ldx #1
host_start_pair_local_vectors:
    lda $0304,x
    sta host_old_crunch,x
    lda $028f,x
    sta host_old_keys,x
    lda $0324,x
    sta host_old_input,x
    lda host_crunch_address,x
    sta $0304,x
    lda host_keys_address,x
    sta $028f,x
    lda host_input_address,x
    sta $0324,x
    dex
    bpl host_start_pair_local_vectors
    plp
host_start_pair_local_return:
    rts
host_enter_command:
    .byte $4d, $2d, $45, 0, 128  ; .byte "M-E", 0, 128
host_crunch_address:
    .word host_prompt_crunch
host_keys_address:
    .word host_prompt_keys
host_input_address:
    .word host_prompt_input
installer_end:
    .fill $03fc-*, $00

; 1541-II firmware
.include "drive.asm"
drive_closing_channel:
    lda drive_cur_sa
    cmp #15
    bne drive_anon_97
    ldx #0
    stx drive_boot_length  ; discard any unfinished command-channel reply
drive_anon_97:
    rts

drive_boot_command:
    lda #0
    sta drive_boot_length
    lda drive_rxname
    cmp #$4d
    bne drive_boot_command_local_other
    lda drive_rxname+1
    cmp #$2d
    bne drive_boot_command_local_other
    lda drive_rxlen
    cmp #5
    bne drive_boot_command_local_read
    lda drive_rxname+2
    cmp #$45
    bne drive_boot_command_local_other
    lda drive_rxname+3
    bne drive_boot_command_local_other
    lda drive_rxname+4
    cmp #$80
    beq drive_boot_command_local_restart
drive_boot_command_local_other:
    sec
    rts
drive_boot_command_local_restart:
    jmp drive_reset  ; the sole entry is our own drive cold start
drive_boot_command_local_read:
    cmp #6
    bne drive_boot_command_local_other
    lda drive_rxname+2
    cmp #$52
    bne drive_boot_command_local_other
; Only the stage and the framed transfer request have a zero low byte.
    lda drive_rxname+3
    bne drive_boot_command_local_other
    ldx drive_rxname+4
    lda #$fa
    cpx #$bf
    beq drive_boot_command_local_length
    cpx #$b0
    bne drive_boot_command_local_other
    lda #$ff
drive_boot_command_local_length:
    cmp drive_rxname+5
    bne drive_boot_command_local_other
    sta drive_boot_length
    lda drive_rxname+3
    sta drive_boot_pointer
    lda drive_rxname+4
    sta drive_boot_pointer+1
    clc
    rts

drive_talk_boot_rom:
    lda drive_boot_length
    cmp #$ff
    beq drive_boot_fast_send
    ldy drive_replypos
    iny
    cpy drive_boot_length
    bne drive_anon_98
    inc drive_last
drive_anon_98:
    dey
    lda (drive_boot_pointer),y
    jsr drive_transmit
    inc drive_replypos
    lda drive_last
    beq drive_talk_boot_rom
    lda #0
    sta drive_boot_length
    jmp drive_talk_finished
drive_boot_fast_send:
    lda #0
    sta drive_boot_pointer
    tay
    lda #$b0
    sta drive_boot_pointer+1
drive_boot_fast_send_local_byte:
    lda (drive_boot_pointer),y
    sta drive_frame
    lda #2
    sta drive_port
    lda #4
    ldx #0
drive_boot_fast_send_local_request:
    bit drive_port
    bmi drive_boot_fast_send_local_abort
    bne drive_boot_fast_send_local_start
    dex
    bne drive_boot_fast_send_local_request
drive_boot_fast_send_local_abort:
    jmp drive_idle
drive_boot_fast_send_local_start:
    lda #0
    sta drive_port
    ldx drive_frame
    nop
    nop
    nop
    nop
    lda drive_dibits+0*256,x
    sta drive_port
    pha
    pla
    lda drive_dibits+1*256,x
    sta drive_port
    pha
    pla
    lda drive_dibits+2*256,x
    sta drive_port
    pha
    pla
    lda drive_dibits+3*256,x
    sta drive_port
    pha
    pla
    nop
    nop
    nop
    nop
    lda #0
    sta drive_port
    inc drive_boot_pointer
    bne drive_boot_fast_send_local_byte
    inc drive_boot_pointer+1
    lda drive_boot_pointer+1
    cmp #$bf
    bne drive_boot_fast_send_local_byte
    jmp drive_idle  ; leave CLK released until the host's next ATN
    .fill $b000-*, $ff

; C64 resident
.org $c000
host_enable:
    ldx #<__TAPE_SIZE__
host_enable_local_cassette:
    dex
    lda __TAPE_LOAD__,x
    sta __TAPE_RUN__,x
    cpx #0
    bne host_enable_local_cassette
    jmp host_start_pair
host_previous_load:
    .word 0
; Copyright Siteledger Solutions, 2026
; The KERNAL reads this only once, before the first sector uses the buffer.
; Two line breaks before each line leave READY on row 5 (counting from zero).
; Shared by the KERNAL and the BASIC SYS utility. All conventional traffic
; below enters the published KERNAL table. Only granted frames drive CIA2.
host_peerstate = host_peerwork+128
host_hdr = host_peerwork
host_blockbuf = host_peerwork+10
host_token = host_peerstate+252
host_seq = host_peerstate+140
host_offset = host_peerstate+142
host_nonce = host_peerstate+145
host_peer_unit = host_peerstate+149
host_peer_request = host_peerstate+150
host_peer_index = host_peerstate+151
host_peer_size = host_peerstate+152
host_peer_op = host_peerstate+153
host_peer_try = host_peerstate+154
host_peer_total = host_peerstate+155
host_crc_lo = host_peerstate+156
host_crc_hi = host_peerstate+157
host_wire_data = host_peerstate+158
host_wire_bits = host_peerstate+159
host_wire_latch = host_peerstate+160
host_target_addr = host_peerstate+161
host_reloc = host_peerstate+163
host_ptr_copy = host_peerstate+165
host_peer_eof = host_peerstate+167
host_peer_err = host_peerstate+168
host_pair_serial = host_peerstate+169
host_peer_frames = host_peerstate+170
host_file_base = host_peerstate+171  ; address corresponding to byte 0 (PRG prefix)
host_file_end = host_peerstate+173
host_span_end = host_peerstate+175
host_ordinal_twice = host_peerstate+177
host_sector_seen = host_peerstate+179  ; two fragment bits per logical sector
; CRC-16/CCITT-FALSE. seed $ffff, polynomial $1021, no reflection or XOR.
; Input A. The caller supplies crc_lo and crc_hi workspace.
host_crc_low_lo:
host___exp_2_tc_count=16
host___exp_2_tc_shift=8+4*0
host___exp_2_tc_steps=8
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
host_crc_low_hi:
host___exp_3_tc_count=16
host___exp_3_tc_shift=8+4*0
host___exp_3_tc_steps=8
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
host_crc_high_lo:
host___exp_4_tc_count=16
host___exp_4_tc_shift=8+4*1
host___exp_4_tc_steps=8
    .byte 0
    .byte 49
    .byte 98
    .byte 83
    .byte 196
    .byte 245
    .byte 166
    .byte 151
    .byte 136
    .byte 185
    .byte 234
    .byte 219
    .byte 76
    .byte 125
    .byte 46
    .byte 31
host_crc_high_hi:
host___exp_5_tc_count=16
host___exp_5_tc_shift=8+4*1
host___exp_5_tc_steps=8
    .byte 0
    .byte 18
    .byte 36
    .byte 54
    .byte 72
    .byte 90
    .byte 108
    .byte 126
    .byte 145
    .byte 131
    .byte 181
    .byte 167
    .byte 217
    .byte 203
    .byte 253
    .byte 239
host_pair_unit:
    stx host_peer_request
    lda #0
    sta host_peer_unit
    jsr host_unit_idle
    bcc host_anon_2
    jmp host_pair_failed
host_anon_2:
    inc host_pair_serial
    jsr $ffde
    eor host_pair_serial
    sta host_nonce
    stx host_nonce+1
    sty host_nonce+2
    lda $dc04
    sta host_nonce+3
    lda #$51
    jsr host_prefix
    ldy #0
host_pair_unit_local_challenge:
    lda host_nonce,y
    jsr host_hex_append
    iny
    cpy #4
    bne host_pair_unit_local_challenge
    jsr host_control_open
    bcc host_anon_3
    jmp host_pair_failed
host_anon_3:
    lda #18
    jsr host_control_read
    php
    jsr host_control_close
    plp
    bcc host_anon_4
    jmp host_pair_failed
host_anon_4:
    lda host_blockbuf
    cmp #$49
    beq host_anon_5
    jmp host_pair_failed
host_anon_5:
    lda host_blockbuf+1
    cmp #$46
    beq host_anon_6
    jmp host_pair_failed
host_anon_6:
    lda host_blockbuf+2
    cmp #$51
    beq host_anon_7
    jmp host_pair_failed
host_anon_7:
    lda host_blockbuf+3
    cmp #2
    beq host_anon_8
    jmp host_pair_failed
host_anon_8:
    lda host_blockbuf+14
    cmp #128
    beq host_anon_9
    jmp host_pair_failed
host_anon_9:
    lda host_blockbuf+15
    cmp #3
    beq host_anon_10
    jmp host_pair_failed
host_anon_10:
    ldx #0
    ldy #0
host_pair_unit_local_echo:
    lda host_nonce,y
    lsr
    lsr
    lsr
    lsr
    jsr host_echo_hex
    bcs host_pair_failed
    lda host_nonce,y
    and #15
    jsr host_echo_hex
    bcs host_pair_failed
    iny
    cpy #4
    bne host_pair_unit_local_echo
    lda host_blockbuf+12
    sta host_token
    lda host_blockbuf+13
    sta host_token+1
    lda host_peer_request
    sta host_peer_unit
    clc
    rts
host_echo_hex:
    sty host_peer_index
    tay
    lda host_hexdigits,y
    cmp host_blockbuf+4,x
    bne host_pair_failed
    ldy host_peer_index
    inx
    clc
    rts
host_pair_failed:
    sec
    rts
host_unit_idle:
    ldx $98
host_unit_idle_local_stock:
    dex
    bmi host_unit_idle_local_idle
    lda $0263,x
    cmp host_peer_request
    bne host_unit_idle_local_stock
host_unit_idle_local_busy:
    sec
    rts
host_unit_idle_local_idle:
    clc
    rts
host_prefix:
    sta host_blockbuf+2
    lda #$49
    sta host_blockbuf
    lda #$46
    sta host_blockbuf+1
    ldx #3
    rts
host_hexdigits:
    .byte $30, $31, $32, $33, $34, $35, $36, $37, $38, $39, $41, $42, $43, $44, $45, $46  ; .byte "0123456789ABCDEF"
host_hex_append:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr host_hex_nibble
    pla
    and #15
host_hex_nibble:
    sty host_peer_index
    tay
    lda host_hexdigits,y
    sta host_blockbuf,x
    inx
    ldy host_peer_index
    rts
host_control_open:
    lda #$2c
    sta host_blockbuf,x
    sta host_blockbuf+2,x
    lda #$50
    sta host_blockbuf+1,x
    lda #$52
    sta host_blockbuf+3,x
    inx
    inx
    inx
    inx
    stx host_peer_size
    lda #0
    sta $90
    lda host_peer_request
    jsr $ffb1
    jsr host_peer_status
    bcs host_control_open_local_ret
    lda #$fe
    jsr $ff93
    jsr host_peer_status
    bcs host_control_open_local_ret
    lda #0
    sta host_peer_index
host_control_open_local_next:
    ldx host_peer_index
    lda host_blockbuf,x
    jsr $ffa8
    jsr host_peer_status
    bcs host_control_open_local_ret
    inc host_peer_index
    lda host_peer_index
    cmp host_peer_size
    bne host_control_open_local_next
    jsr $ffae
    jmp host_peer_status
host_control_open_local_ret:
    rts
host_control_close:
    lda #$ee
    bne host_close_sa
host_file_close:
    lda #$e0
host_close_sa:
    pha
    lda host_peer_request
    jsr $ffb1
    pla
    jsr $ff93
    jsr $ffae
    jmp host_peer_status
host_peer_status:
    jsr $ffb7
    and #$83
    beq host_peer_status_local_ok
    sec
    rts
host_peer_status_local_ok:
    clc
    rts
host_select_control:
    lda #0
    sta $90
    lda host_peer_request
    jsr $ffb4
    lda #$6e
    jsr $ff96
    jmp host_peer_status
host_control_read:
    sta host_peer_size
    jsr host_select_control
    bcs host_control_read_local_error
    lda #0
    sta host_peer_index
host_control_read_local_byte:
    jsr $ffa5
    ldx host_peer_index
    sta host_blockbuf,x
    inc host_peer_index
    jsr $ffb7
    ldx host_peer_index
    cpx host_peer_size
    beq host_control_read_local_last
    cmp #0
    beq host_control_read_local_byte
    bne host_control_read_local_error
host_control_read_local_last:
    cmp #$40
    bne host_control_read_local_error
    jsr $ffab
    lda host_peer_size
    sec
    sbc #2
    ldy #<host_blockbuf
    jsr host_resident_crc
    cmp host_blockbuf+1,y
    bne host_control_read_local_bad
    txa
    cmp host_blockbuf,y
    bne host_control_read_local_bad
    clc
    rts
host_control_read_local_error:
    jsr $ffab
host_control_read_local_bad:
    sec
    rts
host_receipt:
    sta host_peer_op
    jsr host_prefix
    lda host_token+1
    jsr host_hex_append
    lda host_token
    jsr host_hex_append
    lda host_peer_op
    cmp #$47
    beq host_receipt_local_send
    cmp #$54
    beq host_receipt_local_send
    lda host_seq+1
    jsr host_hex_append
    lda host_seq
    jsr host_hex_append
host_receipt_local_send:
    jsr host_control_open
    bcs host_receipt_local_bad
    lda #10
    jsr host_control_read
    bcs host_receipt_local_bad
    lda host_blockbuf
    cmp #$49
    bne host_receipt_local_bad
    lda host_blockbuf+1
    cmp host_peer_op
    bne host_receipt_local_bad
    lda host_blockbuf+2
    cmp #1
    bne host_receipt_local_bad
    lda host_blockbuf+3
    cmp host_token
    bne host_receipt_local_bad
    lda host_blockbuf+4
    cmp host_token+1
    bne host_receipt_local_bad
    lda host_blockbuf+5
    cmp host_seq
    bne host_receipt_local_bad
    lda host_blockbuf+6
    cmp host_seq+1
    bne host_receipt_local_bad
    lda host_blockbuf+7
    cmp #128
    bne host_receipt_local_bad
    clc
    rts
host_receipt_local_bad:
    sec
    rts
host_load_dispatch:
    cmp #0
    beq host_anon_11
    jmp host_base_load
host_anon_11:
    lda $d015
    bne host_load_dispatch_local_ordinary
    lda $d01a  ; an active raster IRQ owns video timing
    and #1
    bne host_load_dispatch_local_ordinary
    lda host_peer_unit
    beq host_load_dispatch_local_ordinary
    cmp $ba
    bne host_load_dispatch_local_ordinary
    lda $b7
    beq host_load_dispatch_local_ordinary
    stx host_reloc
    sty host_reloc+1
    ldy #0
    lda ($bb),y
    cmp #$24
    beq host_load_dispatch_local_restore
    cmp #$40
    beq host_load_dispatch_local_restore
host_load_dispatch_local_literal:
    lda ($bb),y
    cmp #$2c
    beq host_load_dispatch_local_restore
    iny
    cpy $b7
    bne host_load_dispatch_local_literal
    lda host_peer_unit
    sta host_peer_request
    jsr host_unit_idle
    bcs host_load_dispatch_local_restore
    jmp host_fast_load
host_load_dispatch_local_restore:
    ldx host_reloc
    ldy host_reloc+1
host_load_dispatch_local_ordinary:
    lda #0
host_base_load:
    jmp (host_previous_load)
host_fast_load:
    lda $c1
    sta host_ptr_copy
    lda $c2
    sta host_ptr_copy+1
    lda #0
    sta $90
    sta host_seq
    sta host_seq+1
    sta host_offset
    sta host_offset+1
    sta host_offset+2
    sta host_peer_frames
    sta host_peerstate+254
    sta host_peerstate+255
    ldx #63
host_fast_load_local_clear_seen:
    sta host_sector_seen,x
    dex
    bpl host_fast_load_local_clear_seen
    lda host_peer_request
    jsr $ffb1
    lda #$f0
    jsr $ff93
    lda #0
    sta host_peer_index
host_fast_load_local_name:
    ldy host_peer_index
    lda ($bb),y
    jsr $ffa8
    inc host_peer_index
    lda host_peer_index
    cmp $b7
    bne host_fast_load_local_name
    jsr $ffae
    jsr host_peer_status
    bcc host_anon_12
    jmp host_fast_unavailable
host_anon_12:
    lda #$54
    jsr host_receipt
    bcc host_anon_13
    jmp host_fast_unavailable
host_anon_13:
    bit $9d  ; direct-mode messages follow the KERNAL SETMSG flag
    bpl host_anon_14
    ldx #0
host_fast_load_local_message:
    lda host_loading_message,x
    jsr $ffd2
    inx
    cpx #host_loading_end-host_loading_message
    bne host_fast_load_local_message
host_anon_14:
    jsr host_group_video_standard
host_fast_load_local_block:
    jsr $ffe1
    bne host_anon_15
    jmp host_fast_fail
host_anon_15:
    lda #3
    sta host_peer_try
host_fast_load_local_again:
    lda #$42
    jsr host_receipt
    bcs host_fast_load_local_retry
    jsr host_select_control
    bcs host_fast_load_local_retry
host_fast_load_local_receive:
    jsr host_fast_receive
    bcs host_fast_load_local_retry
    jsr host_valid_frame
    bcc host_fast_load_local_commit
host_fast_load_local_retry:
    inc host_peerstate+254
    bne host_anon_16
    inc host_peerstate+255
host_anon_16:
    jsr $ffab
    dec host_peer_try
    bne host_fast_load_local_again
    jmp host_fast_fail
host_fast_load_local_commit:
    ldy #0
    lda host_seq
    ora host_seq+1
    bne host_fast_load_local_position
    lda host_hdr+6
    ora host_hdr+8
    beq host_anon_17
    jmp host_fast_fail
host_anon_17:
    lda host_hdr+9
    cmp #2
    bcs host_anon_18
    jmp host_fast_fail
host_anon_18:
    ldx host_blockbuf
    lda host_blockbuf+1
    ldy $b9
    bne host_anon_19
    ldx host_reloc
    lda host_reloc+1
host_anon_19:
    sta host_file_end+1
    stx host_file_end
    txa
    sec
    sbc #2
    sta host_file_base
    lda host_file_end+1
    sbc #0
    bcs host_anon_20
    jmp host_fast_fail
host_anon_20:
    sta host_file_base+1
    ldy #2
host_fast_load_local_position:
    sty host_peer_index
; A 1541 sector contributes 254 file bytes. File byte zero is the
; two-byte PRG prefix, immediately before the caller's load address.
    lda host_hdr+6
    asl
    sta host_ordinal_twice
    lda #0
    rol
    sta host_ordinal_twice+1
    lda host_file_base
    sec
    sbc host_ordinal_twice
    sta $c1
    lda host_file_base+1
    sbc host_ordinal_twice+1
    clc
    adc host_hdr+6
    bcc host_anon_21
    jmp host_fast_fail
host_anon_21:
    sta $c2
    lda host_hdr+8
    beq host_fast_load_local_bounds
    lda $c1
    clc
    adc #128
    sta $c1
    bcc host_fast_load_local_bounds
    inc $c2
    bne host_anon_22
    jmp host_fast_fail
host_anon_22:
host_fast_load_local_bounds:
    lda $c1
    clc
    adc host_peer_index
    lda $c2
    adc #0
    cmp #8
    bcs host_anon_23
    jmp host_fast_fail
host_anon_23:
    lda $c1
    clc
    adc host_hdr+9
    sta host_span_end
    lda $c2
    adc #0
    bcc host_anon_24
    jmp host_fast_fail
host_anon_24:
    sta host_span_end+1
    cmp #$c0
    bcc host_fast_load_local_range_ok
    beq host_anon_25
    jmp host_fast_fail
host_anon_25:
    lda host_span_end
    beq host_anon_26
    jmp host_fast_fail
host_anon_26:
host_fast_load_local_range_ok:
    lda host_hdr+6
    and #3
    asl
    ora host_hdr+8
    tax
    lda host_seen_bits,x
    sta host_ordinal_twice
    lda host_hdr+6
    lsr
    lsr
    tax
    lda host_sector_seen,x
    and host_ordinal_twice
    beq host_anon_27
    jmp host_fast_fail
host_anon_27:
    lda host_sector_seen,x
    ora host_ordinal_twice
    sta host_sector_seen,x
    ldy host_peer_index
host_fast_load_local_copy:
    cpy host_hdr+9
    beq host_fast_load_local_end
    lda host_blockbuf,y
    sta ($c1),y
    iny
    bne host_fast_load_local_copy
host_fast_load_local_end:
    lda host_file_end
    cmp host_span_end
    lda host_file_end+1
    sbc host_span_end+1
    bcs host_fast_load_local_advance
    lda host_span_end
    sta host_file_end
    lda host_span_end+1
    sta host_file_end+1
host_fast_load_local_advance:
    inc host_peer_frames
    lda host_offset
    clc
    adc host_hdr+9
    sta host_offset
    bcc host_anon_28
    inc host_offset+1
    bne host_anon_28
    inc host_offset+2
host_anon_28:
    lda host_hdr+1
    bne host_fast_load_local_done
    inc host_seq
    bne host_fast_load_local_continue
    inc host_seq+1
    bne host_anon_29
    jmp host_fast_fail
host_anon_29:
host_fast_load_local_continue:
    jsr $ffe1
    beq host_fast_load_local_abort
    lda #3
    sta host_peer_try
    jmp host_fast_load_local_receive
host_fast_load_local_abort:
    jsr $ffab
    jmp host_fast_fail
host_fast_load_local_done:
    lda host_file_end
    sec
    sbc host_file_base
    cmp host_offset
    beq host_anon_30
    jmp host_fast_fail
host_anon_30:
; CMP changes carry, so compute the word difference again.
    lda host_file_end
    sec
    sbc host_file_base
    lda host_file_end+1
    sbc host_file_base+1
    cmp host_offset+1
    beq host_anon_31
    jmp host_fast_fail
host_anon_31:
    lda host_offset+2
    beq host_anon_32
    jmp host_fast_fail
host_anon_32:
    jsr $ffab
    lda #3
    sta host_peer_try
host_fast_load_local_confirm:
    jsr host_peer_gap
    lda #$44
    jsr host_receipt
    bcc host_fast_load_local_confirmed
    dec host_peer_try
    bne host_fast_load_local_confirm
    jmp host_fast_fail
host_fast_load_local_confirmed:
    jsr host_control_close
    jsr host_file_close
    ldx host_file_end
    ldy host_file_end+1
    jsr host_restore_peer_ptr
    lda #$40
    sta $90
    clc
    rts
host_peer_gap:
    ldy #3
host_peer_gap_local_outer:
    ldx #0
host_peer_gap_local_wait:
    dex
    bne host_peer_gap_local_wait
    dey
    bne host_peer_gap_local_outer
    rts
host_fast_unavailable:
; No payload was accepted. Reopen through conventional IEC. The stock
; patch keeps its paired drive available for the next filename.
    jsr host_control_close
    jsr host_file_close
    jsr host_restore_peer_ptr
    ldx host_reloc
    ldy host_reloc+1
    lda #0
    sta $90
    jmp host_base_load
host_fast_fail:
    jsr host_control_close
    jsr host_file_close
    jsr host_restore_peer_ptr
    lda #0
    sta host_peer_unit
    lda #2
    sta $90
    lda #4
    sec
    rts
host_restore_peer_ptr:
    lda host_display_saved
    beq host_anon_33
    sta $d011
    lda #0
    sta host_display_saved
host_anon_33:
    lda host_ptr_copy
    sta $c1
    lda host_ptr_copy+1
    sta $c2
    rts
host_valid_frame:
    lda host_hdr
    cmp #1
    bne host_valid_frame_local_bad
    lda host_hdr+1
    cmp #2
    bcs host_valid_frame_local_bad
    ldx #1
host_valid_frame_local_id:
    lda host_hdr+2,x
    cmp host_token,x
    bne host_valid_frame_local_bad
    lda host_hdr+4,x
    cmp host_seq,x
    bne host_valid_frame_local_bad
    dex
    bpl host_valid_frame_local_id
    lda host_hdr+7
    bne host_valid_frame_local_bad
    lda host_hdr+8
    cmp #2
    bcs host_valid_frame_local_bad
    tax
    lda host_hdr+9
    beq host_valid_frame_local_bad
    cpx #0
    bne host_valid_frame_local_bad
    cmp #255
    beq host_valid_frame_local_bad
    jsr host_packet_crc
    cpx host_target_addr
    bne host_valid_frame_local_bad
    cmp host_target_addr+1
    bne host_valid_frame_local_bad
    clc
    rts
host_valid_frame_local_bad:
    sec
    rts
; A holds the high CRC byte and X the low byte. The full-sector receiver
; already has a contiguous staging buffer; neither pass touches user RAM.
host_packet_crc:
    ldy #<host_hdr
    lda host_hdr+9
host_resident_crc:
; Packets start at $CE00 and control replies at $CE0A. Both end at
; $CE0A + A, exclusive. Index the source through a private RAM operand
; so X and Y can index the nibble tables and A can retain the high CRC.
    sty host_resident_crc_local_read+1
    sta host_resident_crc_local_length+1
    clc
    adc #10
    sta host_resident_crc_local_limit+1
    lda #>host_hdr
    sta host_resident_crc_local_read+2
    adc #0
    sta host_resident_crc_local_page+1
    lda #$ff
    sta host_crc_lo
host_resident_crc_local_read:
    eor host_hdr
    tay
    and #15
    tax
    tya
    lsr
    lsr
    lsr
    lsr
    tay
    lda host_crc_lo
    eor host_crc_low_hi,x
    eor host_crc_high_hi,y
    pha
    lda host_crc_low_lo,x
    eor host_crc_high_lo,y
    sta host_crc_lo
    pla
    inc host_resident_crc_local_read+1
    bne host_anon_34
    inc host_resident_crc_local_read+2
host_anon_34:
    ldy host_resident_crc_local_read+1
host_resident_crc_local_limit:
    cpy #0
    bne host_resident_crc_local_read
    ldy host_resident_crc_local_read+2
host_resident_crc_local_page:
    cpy #0
    bne host_resident_crc_local_read
host_resident_crc_local_length:
    ldy #0
    ldx host_crc_lo
    rts
host_fast_receive:
    php
    lda $dd00
    and #7
    sta host_wire_latch
    ora #$10
    sta $dd00
    lda #8
    sta host_peer_total
    ldx #0
    ldy #0
host_fast_receive_local_hand:
    bit $dd00
    bpl host_fast_receive_local_ack
    dex
    bne host_fast_receive_local_hand
    dey
    bne host_fast_receive_local_hand
    dec host_peer_total
    bne host_fast_receive_local_hand
    bne host_anon_35
    jmp host_fast_receive_local_bad
host_anon_35:
host_fast_receive_local_ack:
    sei
    lda host_wire_latch
    sta $dd00
    ldx #0
host_fast_receive_local_release:
    bit $dd00
    bmi host_fast_receive_local_ready
    dex
    bne host_fast_receive_local_release
    bne host_anon_36
    jmp host_fast_receive_local_bad
host_anon_36:
host_fast_receive_local_ready:
    lda $dd00
    and #$3f
    sta host_group_xor
    lsr
    lsr
    eor host_group_xor
; All driven lower bits are 0..2; the same latch is present in every cell.
    sta host_group_xor
    ldy #0
    sty host_group_cursor
    lda #34
    sta host_group_limit
host_fast_receive_local_group:
    jsr host_group_receive
    bcc host_anon_37
    jmp host_fast_receive_local_bad
host_anon_37:
    tya
    clc
    adc #8
    tay
host_fast_receive_local_count:
    dec host_group_limit
    beq host_fast_receive_local_received
    cpy #0
    bne host_fast_receive_local_group
    ldx #15
host_fast_receive_local_preserve:
    lda host_hdr,x
    sta host_spill_header,x
    dex
    bpl host_fast_receive_local_preserve
    inc host_group_cursor
    bne host_fast_receive_local_group
host_fast_receive_local_received:
    ldy #11
host_fast_receive_local_spill:
    lda host_hdr,y
    eor host_group_xor
    sta host_hdr+256,y
    dey
    bpl host_fast_receive_local_spill
    ldy #15
host_fast_receive_local_restore_header:
    lda host_spill_header,y
    sta host_hdr,y
    dey
    bpl host_fast_receive_local_restore_header
    ldy #0
host_fast_receive_local_page:
    dey
host_fast_receive_local_unmask:
    lda host_hdr,y
    eor host_group_xor
    sta host_hdr,y
    dey
    cpy #$ff
    bne host_fast_receive_local_unmask
    ldx host_hdr+9
    lda host_blockbuf,x
    sta host_target_addr
    lda host_blockbuf+1,x
    sta host_target_addr+1
    plp
    clc
    rts
host_fast_receive_local_bad:
    lda host_wire_latch
    sta $dd00
    plp
    sec
    rts
host_fast_byte:
host_spill_header = $cfe0
; Each sample's low six bits reflect the same CIA port latch. XOR lets
; the next two disk bits be merged directly into the running byte.
host_display_saved = $cff0  ; previous VIC control, valid only if DEN was cleared
host_visible_requested = $cff1
host_blank_transfer = $cff2
host_group_xor = host_peerstate+248
host_group_limit = host_peerstate+249
host_group_cursor = host_peerstate+250
host_group_tv = host_peerstate+251
host_pal_extra_cycles = %01010010  ; one extra delay cycle after bytes 1, 4 and 6
host_group_video_standard:
    lda #0
    sta host_display_saved
    sta host_blank_transfer
    sta host_group_tv
    lda $d011
    and #$7f  ; firmware's raster compare is below line 256
    tax
    and #$10
    beq host_group_video_standard_local_blank
    lda host_visible_requested
    bne host_group_video_standard_local_low
    stx host_display_saved
    txa
    and #$ef
    sta $d011
host_group_video_standard_local_blank:
    inc host_blank_transfer
host_group_video_standard_local_low:
    bit $d011
    bmi host_group_video_standard_local_low
host_group_video_standard_local_high:
    bit $d011
    bpl host_group_video_standard_local_high
host_group_video_standard_local_tail:
    lda $d012
    cmp #16
    bcs host_group_video_standard_local_pal
    bit $d011
    bmi host_group_video_standard_local_tail
    dec host_group_tv
host_group_video_standard_local_pal:
; The resident runs from RAM. Select the delays once per LOAD so PAL and
; NTSC share one receiver and always sample at the original cycle offsets.
    ldx #8
host_group_video_standard_local_delay:
    ldy host_word_gap_offsets,x
    lda #$ea  ; two NOPs: four cycles on NTSC
    bit host_group_tv
    bmi host_anon_38
    lda host_pal_gap_opcodes,x  ; LDA #$ea: two cycles, BIT $ea: three
host_anon_38:
    sta host_word_first_gap,y
    dex
    bpl host_group_video_standard_local_delay
    rts
host_group_receive:
; The drive holds READY across a video DMA row with a bounded timeout.
    ldx #0
host_group_receive_local_wait:
    bit $dd00
    bpl host_group_receive_local_ready
    dex
    bne host_group_receive_local_wait
    sec
    rts
host_group_receive_local_ready:
    lda host_blank_transfer
    bne host_group_receive_local_go
    bit $d011
    bmi host_group_receive_local_go
    lda $d012
    cmp #38
    bcc host_group_receive_local_go
    cmp #249
    bcs host_group_receive_local_go
    sec
    sbc $d011
    and #7
    bne host_group_receive_local_ready
; The raster read and following control decisions cost more than the
; pre-DMA portion of this line. On a bad line the VIC stalls the C64
; before the request can be issued. Keep the original line observation.
host_group_receive_local_go:
    jmp host_receive_word_ram

host_receive_word_ram:
    lda host_wire_latch
    ora #$10
    sta $dd00
    ldx #0
host___exp_36_wait_sync:
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    bit $dd00
    bmi host___exp_36_start
    dex
    bne host___exp_36_wait_sync
    sec
    rts
host___exp_36_start:
    lda host_wire_latch
    sta $dd00
    nop
    nop
host_word_first_gap:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+0,y
host_word_gap_0:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+1,y
host_word_gap_1:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+2,y
host_word_gap_2:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+3,y
host_word_gap_3:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+4,y
host_word_gap_4:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+5,y
host_word_gap_5:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+6,y
host_word_gap_6:
    nop
    nop
    lda $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    lsr
    lsr
    nop
    eor $dd00
    sta host_hdr+7,y
host_word_gap_7:
    nop
    nop
    clc
    rts
host_word_gap_offsets:
    .byte 0
    .byte host_word_gap_0 - host_word_first_gap
    .byte host_word_gap_1 - host_word_first_gap
    .byte host_word_gap_2 - host_word_first_gap
    .byte host_word_gap_3 - host_word_first_gap
    .byte host_word_gap_4 - host_word_first_gap
    .byte host_word_gap_5 - host_word_first_gap
    .byte host_word_gap_6 - host_word_first_gap
    .byte host_word_gap_7 - host_word_first_gap
host_pal_gap_opcodes:
    .byte 169  ; initial LDA immediate
    .byte 169  ; LDA immediate
    .byte 36  ; BIT zero page
    .byte 169  ; LDA immediate
    .byte 169  ; LDA immediate
    .byte 36  ; BIT zero page
    .byte 169  ; LDA immediate
    .byte 36  ; BIT zero page
    .byte 169  ; LDA immediate
host_group_receive_end:
host_seen_bits:
    .byte 1, 2, 4, 8, 16, 32, 64, 128
host_fragment_limit:
    .byte 129, 127
; Copyright Siteledger Solutions, 2026
; Stock BASIC owns the editor, tokenizer and program storage. Only complete
; direct-mode shortcut lines are translated, before BASIC tokenizes filenames.
host_basic_line = $0200
host_namebuf = $cf80  ; 80-byte direct input, outside the transfer state
host_autorun:
    .byte 0
host_editing:
    .byte 0
host_keys_off:
    .byte 0
host_commands_off:
    .byte 0

host_prompt_input:
    pha
    lda $99  ; default input device, zero is the keyboard
    bne host_prompt_input_local_pass
; Stock BASIC MAIN calls INLIN at $A483. Its return address identifies
; prompt input even immediately after RUN, when $3A still holds a line
; number. BASIC INPUT and machine-language CHRIN have different callers.
    txa
    pha
    tsx
    lda $0107,x  ; saved A, X, two return addresses, then MAIN
    cmp #<$a485
    bne host_prompt_input_local_other_caller
    lda $0108,x
    cmp #>$a485
    bne host_prompt_input_local_other_caller
    pla
    tax
    inc host_editing
    jsr host_queued_key  ; also recognize a key already waiting at READY
    pla
    jsr host_ordinary_input
    php
    dec host_editing
    plp
    rts
host_prompt_input_local_other_caller:
    pla
    tax
host_prompt_input_local_pass:
    pla
host_ordinary_input:
    jmp (host_old_input)

host_prompt_keys:
    jsr host_original_keys
host_queued_key:
    php
    sei  ; foreground and keyboard IRQ share the stock queue
    pha
    txa
    pha
    tya
    pha
    ldx host_editing
    beq host_queued_key_local_done
    lda host_keys_off
    ora $d4  ; function codes are literal in quoted strings
    bne host_queued_key_local_done
    ldx $c6
    beq host_queued_key_local_done
    lda $0276,x  ; newest byte from the stock keyboard scanner
    cmp #$83  ; the editor's shifted RUN/STOP token
    beq host_queued_key_local_first
    sec
    sbc #$85
    cmp #8
    bcs host_queued_key_local_done
    tay
    beq host_queued_key_local_directory
; A directory name starts after the block count. Put the action at
; column zero even if the user moved into the name or the file type.
    tya
    pha
    ldy #6
host_queued_key_local_find:
    lda ($d1),y
    and #$7f
    cmp #34
    beq host_queued_key_local_row
    dey
    cpy #3
    bne host_queued_key_local_find
    beq host_queued_key_local_insert
host_queued_key_local_row:
    lsr $cf  ; remove a flashing cursor before changing $D3
    bcc host_anon_39
    lda $ce
    ldx $0287
    jsr $ea13
    ldx $c6
host_anon_39:
    lda #0
    sta $d3
host_queued_key_local_insert:
    pla
    tay
host_queued_key_local_directory:
    lda host_key_offsets,y
    tay
    bpl host_queued_key_local_copy
host_queued_key_local_first:
    ldy #host_first_prg-host_macros
host_queued_key_local_copy:
    lda host_macros,y
    beq host_queued_key_local_queued
    cpx #11
    bcs host_queued_key_local_done
    sta $0276,x
    inx
    iny
    bne host_queued_key_local_copy
host_queued_key_local_queued:
    dex
    stx $c6
host_queued_key_local_done:
    pla
    tay
    pla
    tax
    pla
    plp
    rts
host_original_keys:
    jmp (host_old_keys)
host_key_offsets:
    .byte host_dir_key-host_macros, host_basic_key-host_macros, host_run_key-host_macros, host_ml_key-host_macros
    .byte host_list_key-host_macros, host_type_key-host_macros, host_save_key-host_macros, host_scratch_key-host_macros
host_macros:
host_dir_key:
    .byte $40, $24, $3a, $2a, 13, 0  ; .byte "@$:*", 13, 0
host_basic_key:
    .byte 47, 0
host_run_key:
    .byte 94, 0
host_ml_key:
    .byte 37, 0
host_list_key:
    .byte $40, $44, 0  ; .byte "@D", 0
host_type_key:
    .byte $40, $54, 0  ; .byte "@T", 0
host_save_key:
    .byte 95, 0
host_scratch_key:
    .byte $40, $20, 34, $53, $3a, 0  ; .byte "@ ", 34, "S:", 0
host_first_prg:
    .byte 94, $2a, 13, 0  ; .byte 94, "*", 13, 0

host_prompt_load:
    jsr host_load_dispatch
    php
    pha
    bcs host_prompt_load_local_clear
    lda host_autorun
    beq host_prompt_load_local_done
    txa
    pha
    ldx #4
    stx $c6
host_prompt_load_local_run:
    lda host_run_line-1,x
    sta $0276,x
    dex
    bne host_prompt_load_local_run
    pla
    tax
host_prompt_load_local_clear:
    lda #0
    sta host_autorun
host_prompt_load_local_done:
    pla
    plp
    rts
host_run_line:
    .byte $52, $55, $4e, 13  ; .byte "RUN", 13

host_prompt_crunch:
    php
    pha
    txa
    pha
    tya
    pha
    ldx #0
    stx host_autorun
    jsr host_skip_spaces
    cmp #$53
    beq host_prompt_crunch_local_sys
    ldy host_commands_off
    bne host_prompt_crunch_local_chain
    ldy #5
host_prompt_crunch_local_recognize:
    cmp host_prefixes,y
    beq host_prompt_crunch_local_command
    dey
    bpl host_prompt_crunch_local_recognize
host_prompt_crunch_local_chain:
    pla
    tay
    pla
    tax
    pla
    plp
    jmp (host_old_crunch)
; Only consume the two complete V6 SYS commands at the direct prompt.
; The underlying stock SYS58451 restores Commodore BASIC's vectors.
host_prompt_crunch_local_sys:
    ldy #0
    sty host_dir_low
host_prompt_crunch_local_match:
    cmp host_prompt_crunch_local_sys_restore,y
    beq host_prompt_crunch_local_next
    cpy #5
    bne host_prompt_crunch_local_chain
    cmp #$34
    bne host_prompt_crunch_local_chain
    inc host_dir_low  ; SYS58451 leaves the keys off
host_prompt_crunch_local_next:
    inx
    jsr host_skip_spaces
    iny
    cpy #8
    bne host_prompt_crunch_local_match
    cmp #0
    bne host_prompt_crunch_local_chain
    sta host_commands_off
    lda host_dir_low
    sta host_keys_off
    jmp host_prompt_crunch_local_handled
host_prompt_crunch_local_sys_restore:
    .byte $53, $59, $53, $35, $38, $35, $35, $31  ; .byte "SYS58551"
host_prompt_crunch_local_command:
    sty host_operation
    lda host_default_unit
    sta host_unit
    inx
    jsr host_skip_spaces
    cpy #0
    bne host_prompt_crunch_local_name
    cmp #$44
    beq host_prompt_crunch_local_display
    cmp #$54
    bne host_prompt_crunch_local_device
host_prompt_crunch_local_display:
    sta host_operation
    inx
    jsr host_skip_spaces
    cmp #$3a
    bne host_prompt_crunch_local_name
    inx
    jsr host_skip_spaces
    jmp host_prompt_crunch_local_name
host_prompt_crunch_local_device:
    cmp #$23
    bne host_prompt_crunch_local_name
    inx
    jsr host_parse_unit
    bcc host_anon_40
    jmp host_prompt_crunch_local_syntax
host_anon_40:
    lda #0
    sta $90
    lda host_unit
    jsr $ffb1
    lda #$6f
    jsr $ff93  ; require an addressed listener to acknowledge
    jsr $ffb7
    pha
    jsr $ffae
    pla
    and #$83
    bne host_prompt_crunch_local_absent
    lda host_unit
    sta host_default_unit
    jmp host_prompt_crunch_local_handled
host_prompt_crunch_local_name:
    jsr host_read_name
    bcs host_prompt_crunch_local_syntax
    ldy host_operation
    beq host_prompt_crunch_local_dos
    cpy #6
    bcc host_prompt_crunch_local_file
    lda host_name_len
    beq host_prompt_crunch_local_syntax
host_prompt_crunch_local_dos:
    jsr host_dos_command
    jmp host_prompt_crunch_local_handled
host_prompt_crunch_local_file:
    lda host_name_len
    beq host_prompt_crunch_local_handled  ; a prefix alone cancels
    cmp #19  ; 16 filename characters and optional drive prefix
    bcs host_prompt_crunch_local_syntax
    cpy #4
    bne host_anon_41
    lda host_unit  ; the original IffyDOS disk backend is read-only
    cmp #8
    bne host_anon_41
    lda #<host_protected_text
    ldy #>host_protected_text
    jsr $ab1e
    jmp host_prompt_crunch_local_handled
host_anon_41:
    cpy #3
    bne host_prompt_crunch_local_basic
    jsr host_set_name
    lda #1
    ldx host_unit
    ldy #1
    jsr $ffba
    lda #0
    jsr $ffd5  ; absolute ML load leaves BASIC pointers alone
    bcc host_prompt_crunch_local_handled
    tax
    jmp ($0300)  ; BASIC's public error vector resets its input loop
host_prompt_crunch_local_basic:
    cpy #2
    bne host_anon_42
    inc host_autorun
host_anon_42:
    jsr host_basic_file
    jmp host_prompt_crunch_local_rewritten
host_prompt_crunch_local_absent:
    ldx #5
    jmp ($0300)
host_prompt_crunch_local_handled:
    lda #$3a
    bne host_prompt_crunch_local_single
host_prompt_crunch_local_syntax:
    lda #$29  ; let BASIC report its normal SYNTAX ERROR
host_prompt_crunch_local_single:
    sta host_basic_line
    lda #0
    sta host_basic_line+1
host_prompt_crunch_local_rewritten:
    lda #<host_basic_line
    sta $7a
    lda #>host_basic_line
    sta $7b
    jmp host_prompt_crunch_local_chain
host_prefixes:
    .byte 64, 47, 94, 37, 95, 39
host_protected_text:
    .byte $32, $36, $2c, $57, $52, $49, $54, $45, $20, $50, $52, $4f, $54, $45, $43, $54, $20, $4f, $4e, $2c, $30, $30, $2c, $30, $30, 13, 0  ; .byte "26,WRITE PROTECT ON,00,00", 13, 0

host_skip_spaces:
    lda host_basic_line,x
    cmp #32
    bne host_anon_43
    inx
    bne host_skip_spaces
host_anon_43:
    cmp #0
    rts

host_parse_unit:
    lda host_basic_line,x
    sec
    sbc #$30
    cmp #10
    bcs host_parse_unit_local_bad
    sta host_unit
    inx
    lda host_basic_line,x
    beq host_parse_unit_local_range
    lda host_unit
    cmp #4
    bcs host_parse_unit_local_bad
    asl
    asl
    adc host_unit
    asl
    sta host_unit
    lda host_basic_line,x
    sec
    sbc #$30
    cmp #10
    bcs host_parse_unit_local_bad
    adc host_unit
    sta host_unit
    inx
    lda host_basic_line,x
    bne host_parse_unit_local_bad
host_parse_unit_local_range:
    lda host_unit
    cmp #8
    bcc host_parse_unit_local_bad
    cmp #31
    rts
host_parse_unit_local_bad:
    sec
    rts

host_read_name:
    stx host_name_start
    ldy #0
    cmp #34
    beq host_read_name_local_quoted
; A directory row can retain part of the block count after the user
; types a prefix at column zero. Only a following quote makes it a row.
host_read_name_local_blocks:
    cmp #$30
    bcc host_read_name_local_plain
    cmp #$3a
    bcs host_read_name_local_plain
    inx
    jsr host_skip_spaces
    cmp #34
    bne host_read_name_local_blocks
    beq host_read_name_local_quoted
host_read_name_local_plain:
    ldx host_name_start
host_read_name_local_bare:
    lda host_basic_line,x
    beq host_read_name_local_end
    cmp #34
    beq host_read_name_local_bad
    sta host_namebuf,y
    iny
    inx
    bne host_read_name_local_bare
host_read_name_local_quoted:
    inx
    lda host_basic_line,x
    beq host_read_name_local_bad
    cmp #34
    beq host_read_name_local_suffix
    sta host_namebuf,y
    iny
    bne host_read_name_local_quoted
host_read_name_local_suffix:
    inx
    jsr host_skip_spaces
    beq host_read_name_local_end
    cmp #$2c
    beq host_read_name_local_device
; Only the filename belongs to the command. Devices may also print a
; locked flag, a compact file type and a timestamp after the quotes.
    cmp #$50
    beq host_read_name_local_row
    cmp #$53
    bne host_read_name_local_bad
host_read_name_local_row:
; Output below the listing. Otherwise a queued RUN can acquire the
; remaining letters of READY or another file on that screen line.
    ldx host_listing_end
    cpx $d6  ; a typed row can be below an old or cleared listing
    bcc host_read_name_local_end  ; never move output above the current command
    sty host_name_len
    ldy #0
    clc
    jsr $fff0
    clc
    rts
host_read_name_local_device:
    inx
    jsr host_skip_spaces
    jsr host_parse_unit
    bcs host_read_name_local_bad
host_read_name_local_end:
    sty host_name_len
    clc
    rts
host_read_name_local_bad:
    sec
    rts
host_loading_message:
    .byte 13, $4c, $4f, $41, $44, $49, $4e, $47, 13  ; .byte 13, "LOADING", 13
host_loading_end:

host_basic_file:
    ldx #0
    lda host_operation
    cmp #4
    bcc host_basic_file_local_word
    ldx #5
    cmp #4
    beq host_basic_file_local_word
    ldx #10
host_basic_file_local_word:
    ldy #0
host_basic_file_local_copy:
    lda host_keywords_basic,x
    sta host_basic_line,y
    inx
    iny
    cmp #34
    bne host_basic_file_local_copy
    ldx #0
host_basic_file_local_file:
    lda host_namebuf,x
    sta host_basic_line,y
    iny
    inx
    cpx host_name_len
    bne host_basic_file_local_file
    lda #34
    sta host_basic_line,y
    lda #$2c
    sta host_basic_line+1,y
    iny
    iny
    lda host_unit
    ldx #$30
host_basic_file_local_tens:
    cmp #10
    bcc host_basic_file_local_digits
    sbc #10
    inx
    bne host_basic_file_local_tens
host_basic_file_local_digits:
    cpx #$30
    beq host_anon_44
    pha
    txa
    sta host_basic_line,y
    iny
    pla
host_anon_44:
    ora #$30
    sta host_basic_line,y
    iny
    lda host_operation
    cmp #5
    bne host_anon_45
    lda #$2c
    sta host_basic_line,y
    lda #$31
    sta host_basic_line+1,y
    iny
    iny
host_anon_45:
    lda #0
    sta host_basic_line,y
    rts
host_keywords_basic:
    .byte $4c, $4f, $41, $44, 34, $53, $41, $56, $45, 34, $56, $45, $52, $49, $46, $59, 34  ; .byte "LOAD", 34, "SAVE", 34, "VERIFY", 34

host_set_name:
    lda host_name_len
    ldx #<host_namebuf
    ldy #>host_namebuf
    jmp $ffbd
host_dos_command:
    jsr host_set_name
    lda host_operation
    beq host_dos_command_local_normal
    ldy #0
    cmp #$44
    beq host_dos_command_local_channel
    ldy #2
    bne host_dos_command_local_channel
host_dos_command_local_normal:
    lda host_name_len
    cmp #1
    bne host_anon_46
    lda host_namebuf
    cmp #$51
    bne host_dos_command_local_function
    sta host_commands_off
    beq host_dos_command_local_off
host_dos_command_local_function:
    cmp #$46
    bne host_anon_46
host_dos_command_local_off:
    sta host_keys_off
    rts
host_anon_46:
    ldy #15
    lda host_name_len
    beq host_dos_command_local_open
    lda host_namebuf
    cmp #$24
    bne host_dos_command_local_open
    ldy #0
host_dos_command_local_open:
    sty host_operation
host_dos_command_local_channel:
    lda #121
    ldx host_unit
    jsr $ffba
    jsr $ffc0
    bcs host_dos_command_local_return
    jsr host_peer_gap  ; allow the drive to finish OPEN before reversing the bus
    ldx #121
    jsr $ffc6
    bcs host_dos_command_local_channel_error
    jsr host_peer_status  ; CHKIN can leave a serial error in READST
    bcc host_dos_command_local_incoming
    lda #5  ; BASIC DEVICE NOT PRESENT
host_dos_command_local_channel_error:
    pha
    jsr host_dos_command_local_close
    pla
host_dos_command_local_return:
    tax
    jmp ($0300)
host_dos_command_local_incoming:
    lda host_operation
    beq host_dos_command_local_directory
    cmp #$44
    beq host_dos_command_local_directory
host_dos_command_local_status:
    jsr host_listing_key
    beq host_dos_command_local_close
    jsr $ffcf
    jsr $ffd2
    jsr $ffb7
    beq host_dos_command_local_status
    bne host_dos_command_local_close
host_dos_command_local_directory:
    jsr $ffcf
    jsr $ffcf
host_dos_command_local_line:
    jsr host_listing_key
    beq host_dos_command_local_close
    jsr $ffb7
    bne host_dos_command_local_close
    jsr $ffcf
    sta host_dir_low
    jsr $ffcf
    ora host_dir_low
    beq host_dos_command_local_close
    jsr $ffcf
    sta host_dir_low
    jsr $ffcf
    ldx host_dir_low
    jsr $bdcd  ; BASIC V2 LINPRT prints unsigned A:X
    lda #32
    jsr $ffd2
    lda #0
    sta host_quoted
host_dos_command_local_text:
    jsr $ffb7
    bne host_dos_command_local_close
    jsr $ffcf
    beq host_dos_command_local_newline
    jsr host_list_char
    jmp host_dos_command_local_text
host_dos_command_local_newline:
    lda #13
    jsr $ffd2
    jmp host_dos_command_local_line
host_dos_command_local_close:
    lda $d6
    clc
    adc #2  ; BASIC adds a blank line and READY
    cmp #25
    bcc host_anon_47
    lda #24
host_anon_47:
    sta host_listing_end
    jsr $ffcc
    lda #121
    jmp $ffc3

; GETIN would read the selected disk channel. Let the IRQ scan the keys
; while paused, consume CTRL-S and the resume key, and leave STOP active.
host_listing_key:
    jsr $ffe1
    beq host_listing_key_local_done
    lda $c6
    beq host_listing_key_local_control
    lda $0277
    cmp #$13
    bne host_listing_key_local_control
    lda #0
    sta $c6
host_listing_key_local_frozen:
    jsr $ffe1
    beq host_listing_key_local_done
    lda $c6
    beq host_listing_key_local_frozen
    lda $0277  ; a STOP key can arrive before the next UDTIM
    cmp #3
    bne host_anon_48
    lda #0
    sta $c6
    rts
host_anon_48:
    dec $c6
host_listing_key_local_control:
    lda $028d
    and #4
    bne host_listing_key
    lda #1
host_listing_key_local_done:
    rts

; Stream a BASIC listing without disturbing TXTTAB, variables or strings.
; Directory lines are already PETSCII. Decode tokens only for @D and only
; outside quotes, using the installed BASIC V2 keyword table.
host_list_char:
    ldx host_operation
    beq host_list_char_local_literal
    cmp #34
    bne host_anon_49
    inc host_quoted
host_anon_49:
    cmp #$80
    bcc host_list_char_local_literal
    cmp #$cc
    bcs host_list_char_local_literal
    pha
    lda host_quoted
    lsr
    pla
    bcs host_list_char_local_literal
    and #$7f
    tax
    ldy #$ff
host_list_char_local_find:
    dex
    bmi host_list_char_local_print
host_list_char_local_skip:
    iny
    lda $a09e,y
    bpl host_list_char_local_skip
    bmi host_list_char_local_find
host_list_char_local_print:
    iny
    lda $a09e,y
    bmi host_list_char_local_last
    jsr $ffd2
    jmp host_list_char_local_print
host_list_char_local_last:
    and #$7f
host_list_char_local_literal:
    jmp $ffd2
    .fill $ce00-*, $00

; Greeting
.org $cec0
host_title:
    .byte 147, 13, $20, $20, $20, $20, $49, $46, $46, $59, $44, $4f, $53, $20, $56, $30, $2e, $33, $20, $28, $43, $29, $32, $30, $32, $36, $20, $53, $49, $54, $45, $4c, $45, $44, $47, $45, $52, 13, 13, $20, $43, $2d, $36, $34, $20, $42, $41, $53, $49, $43, $20, $56, $32, $20, $20, $20, 0  ; .byte 147, 13, "    IFFYDOS V0.3 (C)2026 SITELEDGER", 13, 13, " C-64 BASIC V2   ", 0
    .fill $cf00-*, $00

; C64 bootstrap
.org $cf00
    .byte $4d, $2d, $52, 0, 191, 250  ; .byte "M-R", 0, 191, 250
    jsr boot_finish
    php
    lda $d011
    and #$7f  ; bit 7 reads raster position, not the compare latch
    pha
    and #$ef
    sta $d011
boot_unit_local_dma_finished:
    bit $d011  ; finish this frame's latched display DMA first
    bpl boot_unit_local_dma_finished
    lda #6
    ldx #<boot_read_command
    ldy #>boot_read_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs boot_open_failed
    ldx #15
    jsr $ffc6
    bcs boot_open_failed
    sei
    lda $dd00
    and #7
    sta boot_latch
    sta $dd00
    lsr
    lsr
    eor boot_latch
    sta boot_latch_xor
    lda $02a6
    beq boot_anon_1
    lda #$a9
    sta boot_sample_gap
boot_anon_1:
    lda #$ff
    sta boot_crc
    sta boot_crc+1
boot_next:
    ldx #0
boot_next_local_ready:
    bit $dd00
    bpl boot_request_byte
    dex
    bne boot_next_local_ready
boot_open_failed:
    jmp boot_failed
boot_request_byte:
    lda boot_latch
    ora #$10
    sta $dd00
boot_request_byte_local_ack:
    bit $dd00
    bmi boot_request_byte_local_sample
    dex
    bne boot_request_byte_local_ack
    beq boot_failed
boot_request_byte_local_sample:
    lda boot_latch
    sta $dd00
    bit $ea  ; zero-page latch load saves one cycle above
    nop
boot_sample_gap:
    nop
    nop
    lda $dd00
    lsr
    lsr
    pha
    pla
    eor $dd00
    lsr
    lsr
    pha
    pla
    eor $dd00
    lsr
    lsr
    pha
    pla
    eor $dd00
    eor boot_latch_xor
boot_destination:
    sta $c000
    eor boot_crc+1
    sta boot_crc+1
    lsr
    lsr
    lsr
    lsr
    eor boot_crc+1
    sta boot_crc+1  ; x = (old high XOR byte) XOR its high nibble
    asl
    asl
    asl
    asl
    asl
    eor boot_crc+1
    tax  ; new low = x XOR (x << 5)
    lda boot_crc+1
    lsr
    lsr
    lsr
    eor boot_crc  ; old low XOR (x >> 3)
    sta boot_crc
    lda boot_crc+1
    asl
    asl
    asl
    asl
    eor boot_crc  ; new high also includes (x << 4)
    sta boot_crc+1
    stx boot_crc
    inc boot_destination+1
    bne boot_next
    inc boot_destination+2
    lda boot_destination+2
    cmp #$cf
    bne boot_next
    lda boot_crc
boot_crc_low:
    cmp #<RESIDENT_CRC
    bne boot_failed
    lda boot_crc+1
boot_crc_high:
    cmp #>RESIDENT_CRC
    bne boot_failed
    pla
    sta $d011
    plp
    jsr boot_finish
    jmp $c000
boot_failed:
    pla
    sta $d011
    plp
    jmp boot_finish
boot_read_command:
    .byte $4d, $2d, $52, 0, 176, 255  ; .byte "M-R", 0, 176, 255
    .fill $cffa-*, $00
    .word boot_crc_low+1, boot_crc_high+1

; KERNAL cold start
.org $e429
; Replace only the initial title call. BASIC still validates memory,
; computes the free count, executes NEW and enters its own READY loop.
    jsr kernal_activate
    jsr kernal_header
    nop
    .fill $e430-*, $00

; KERNAL title
.org $e473
kernal_header:
    lda #$c0
    ldy #$ce  ; resident title at $CEC0, valid until first LOAD
    cpy $0331  ; a failed activation leaves stock LOAD at $F4xx
    bcc kernal_unavailable
    jmp $ab1e
kernal_stage_count = $fa
kernal_stage_base = $cf00  ; above the incoming resident, before it initializes
kernal_stage_index = $100-kernal_stage_count
kernal_command:
    .byte $4d, $2d, $52, 0, 191, 250  ; .byte "M-R", 0, 191, 250
kernal_channel:
    ldx #15
    jsr $ffc6
    bcs kernal_cleanup
    ldy #kernal_stage_index
kernal_channel_local_read:
    jsr $ffcf
    cpy #kernal_stage_index+6
    bcs kernal_channel_local_store
    cmp kernal_command-kernal_stage_index,y
    bne kernal_cleanup
kernal_channel_local_store:
    sta kernal_stage_base-kernal_stage_index,y
    iny
    beq kernal_ready_stage
    ldx $90
    beq kernal_channel_local_read
kernal_cleanup:
    jsr $ffcc
    lda #15
    jmp $ffc3
    .fill $e4ac-*, $00

; KERNAL activation
.org $e4b7
kernal_activate:
    lda #6
    ldx #<kernal_command
    ldy #>kernal_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcc kernal_channel
kernal_unavailable:
    rts
kernal_ready_stage:
    jmp kernal_stage_base+6
    .fill $e4d3-*, $00
