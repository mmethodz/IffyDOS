; Shared by the KERNAL and the BASIC SYS utility. All conventional traffic
; below enters the published KERNAL table. Only granted frames drive CIA2.
blockbuf = peerwork
hdr = peerwork+128
token = peerwork+138
seq = peerwork+140
offset = peerwork+142
nonce = peerwork+145
peer_unit = peerwork+149
peer_request = peerwork+150
peer_index = peerwork+151
peer_size = peerwork+152
peer_op = peerwork+153
peer_try = peerwork+154
peer_total = peerwork+155
crc_lo = peerwork+156
crc_hi = peerwork+157
wire_data = peerwork+158
wire_bits = peerwork+159
wire_latch = peerwork+160
target_addr = peerwork+161
reloc = peerwork+163
ptr_copy = peerwork+165
peer_eof = peerwork+167
peer_err = peerwork+168
pair_serial = peerwork+169
peer_frames = peerwork+170
.include "crc.inc"
pair_unit:
    stx peer_request
    lda #0
    sta peer_unit
    jsr unit_idle
    jcs pair_failed
    inc pair_serial
    jsr $ffde
    eor pair_serial
    sta nonce
    stx nonce+1
    sty nonce+2
    lda $dc04
    sta nonce+3
    lda #'Q'
    jsr prefix
    ldy #0
@challenge:
    lda nonce,y
    jsr hex_append
    iny
    cpy #4
    bne @challenge
    jsr control_open
    jcs pair_failed
    lda #18
    jsr control_read
    php
    jsr control_close
    plp
    jcs pair_failed
    lda blockbuf
    cmp #'I'
    jne pair_failed
    lda blockbuf+1
    cmp #'F'
    jne pair_failed
    lda blockbuf+2
    cmp #'Q'
    jne pair_failed
    lda blockbuf+3
    cmp #1
    jne pair_failed
    lda blockbuf+14
    cmp #128
    jne pair_failed
    lda blockbuf+15
    cmp #3
    jne pair_failed
    ldx #0
    ldy #0
@echo:
    lda nonce,y
    lsr
    lsr
    lsr
    lsr
    jsr echo_hex
    bcs pair_failed
    lda nonce,y
    and #15
    jsr echo_hex
    bcs pair_failed
    iny
    cpy #4
    bne @echo
    lda blockbuf+12
    sta token
    lda blockbuf+13
    sta token+1
    lda peer_request
    sta peer_unit
.ifdef WEDGE
    jsr install_hook
.endif
    clc
    rts
echo_hex:
    sty peer_index
    tay
    lda hexdigits,y
    cmp blockbuf+4,x
    bne pair_failed
    ldy peer_index
    inx
    clc
    rts
pair_failed:
    sec
    rts
unit_idle:
.ifdef WEDGE
    ldx $98
@stock:
    dex
    bmi @idle
    lda $0263,x
    cmp peer_request
    bne @stock
.else
    ldx #9
@guest:
    lda chlfns,x
    cmp #$ff
    beq @next
    lda chunits,x
    cmp peer_request
    beq @busy
@next:
    dex
    bpl @guest
    bmi @idle
.endif
@busy:
    sec
    rts
@idle:
    clc
    rts
prefix:
    sta blockbuf+2
    lda #'I'
    sta blockbuf
    lda #'F'
    sta blockbuf+1
    ldx #3
    rts
hexdigits: .byte "0123456789ABCDEF"
hex_append:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr hex_nibble
    pla
    and #15
hex_nibble:
    sty peer_index
    tay
    lda hexdigits,y
    sta blockbuf,x
    inx
    ldy peer_index
    rts
control_open:
    lda #','
    sta blockbuf,x
    sta blockbuf+2,x
    lda #'P'
    sta blockbuf+1,x
    lda #'R'
    sta blockbuf+3,x
    inx
    inx
    inx
    inx
    stx peer_size
    lda #0
    sta $90
    lda peer_request
    jsr $ffb1
    jsr peer_status
    bcs @ret
    lda #$fe
    jsr $ff93
    jsr peer_status
    bcs @ret
    lda #0
    sta peer_index
@next:
    ldx peer_index
    lda blockbuf,x
    jsr $ffa8
    jsr peer_status
    bcs @ret
    inc peer_index
    lda peer_index
    cmp peer_size
    bne @next
    jsr $ffae
    jmp peer_status
@ret:
    rts
control_close:
    lda #$ee
    bne close_sa
file_close:
    lda #$e0
close_sa:
    pha
    lda peer_request
    jsr $ffb1
    pla
    jsr $ff93
    jsr $ffae
    jmp peer_status
peer_status:
    jsr $ffb7
    and #$83
    beq @ok
    sec
    rts
@ok:
    clc
    rts
select_control:
    lda #0
    sta $90
    lda peer_request
    jsr $ffb4
    lda #$6e
    jsr $ff96
    jmp peer_status
control_read:
    sta peer_size
    jsr select_control
    bcs @error
    lda #0
    sta peer_index
@byte:
    jsr $ffa5
    ldx peer_index
    sta blockbuf,x
    inc peer_index
    jsr $ffb7
    ldx peer_index
    cpx peer_size
    beq @last
    cmp #0
    beq @byte
    bne @error
@last:
    cmp #$40
    bne @error
    jsr $ffab
    jsr crc_init
    lda peer_size
    sec
    sbc #2
    sta peer_size
    ldy #0
@crc:
    lda blockbuf,y
    jsr crc_byte
    iny
    cpy peer_size
    bne @crc
    lda crc_lo
    cmp blockbuf,y
    bne @bad
    iny
    lda crc_hi
    cmp blockbuf,y
    bne @bad
    clc
    rts
@error:
    jsr $ffab
@bad:
    sec
    rts
receipt:
    sta peer_op
    jsr prefix
    lda token+1
    jsr hex_append
    lda token
    jsr hex_append
    lda peer_op
    cmp #'G'
    beq @send
    lda seq+1
    jsr hex_append
    lda seq
    jsr hex_append
@send:
    jsr control_open
    bcs @bad
    lda #10
    jsr control_read
    bcs @bad
    lda blockbuf
    cmp #'I'
    bne @bad
    lda blockbuf+1
    cmp peer_op
    bne @bad
    lda blockbuf+2
    cmp #1
    bne @bad
    lda blockbuf+3
    cmp token
    bne @bad
    lda blockbuf+4
    cmp token+1
    bne @bad
    lda blockbuf+5
    cmp seq
    bne @bad
    lda blockbuf+6
    cmp seq+1
    bne @bad
    lda blockbuf+7
    cmp #128
    bne @bad
    clc
    rts
@bad:
    sec
    rts
load_dispatch:
    cmp #0
    jne base_load
    lda peer_unit
    beq @ordinary
    cmp $ba
    bne @ordinary
    lda $b7
    beq @ordinary
    stx reloc
    sty reloc+1
    ldy #0
    lda ($bb),y
    cmp #'$'
    beq @restore
    cmp #'@'
    beq @restore
@literal:
    lda ($bb),y
    cmp #','
    beq @restore
    iny
    cpy $b7
    bne @literal
    lda peer_unit
    sta peer_request
    jsr unit_idle
    bcs @restore
    jmp fast_load
@restore:
    ldx reloc
    ldy reloc+1
@ordinary:
    lda #0
base_load:
.ifdef WEDGE
    jmp (previous_load)
.else
    jmp fileload
.endif
fast_load:
    lda $c1
    sta ptr_copy
    lda $c2
    sta ptr_copy+1
    lda #0
    sta $90
    sta seq
    sta seq+1
    sta offset
    sta offset+1
    sta offset+2
    sta peer_frames
    lda peer_request
    jsr $ffb1
    lda #$f0
    jsr $ff93
    lda #0
    sta peer_index
@name:
    ldy peer_index
    lda ($bb),y
    jsr $ffa8
    inc peer_index
    lda peer_index
    cmp $b7
    bne @name
    jsr $ffae
    jsr peer_status
    jcs fast_unavailable
    lda #'G'
    jsr receipt
    jcs fast_unavailable
@block:
    jsr $ffe1
    jeq fast_fail
    lda #3
    sta peer_try
@again:
    lda #'B'
    jsr receipt
    bcs @retry
    jsr select_control
    bcs @retry
@receive:
    jsr fast_receive
    bcs @retry
    jsr valid_frame
    bcc @commit
@retry:
    jsr $ffab
    dec peer_try
    bne @again
    jmp fast_fail
@commit:
    ldy #0
    lda offset
    ora offset+1
    ora offset+2
    bne @check_span
    lda hdr+9
    cmp #2
    jcc fast_fail
    lda blockbuf
    sta $c1
    lda blockbuf+1
    sta $c2
    lda $b9
    bne :+
    lda reloc
    sta $c1
    lda reloc+1
    sta $c2
:   ldy #2
@check_span:
    sty peer_index
    tya
    cmp hdr+9
    beq @advance
    lda $c2
    cmp #8
    jcc fast_fail
.ifdef WEDGE
    cmp #$c0
.else
    cmp #$ce
.endif
    jcs fast_fail
    lda hdr+9
    sec
    sbc peer_index
    sec
    sbc #1
    clc
    adc $c1
    lda $c2
    adc #0
.ifdef WEDGE
    cmp #$c0
.else
    cmp #$ce
.endif
    jcs fast_fail
@copy:
    cpy hdr+9
    beq @advance
@store:
    lda blockbuf,y
    sty peer_index
    ldy #0
    sta ($c1),y
    ldy peer_index
    iny
    inc $c1
    bne @copy
    inc $c2
    jmp @copy
@advance:
    inc peer_frames
    lda offset
    clc
    adc hdr+9
    sta offset
    bcc :+
    inc offset+1
    bne :+
    inc offset+2
:   lda hdr+1
    bne @done
    inc seq
    bne @continue
    inc seq+1
    jeq fast_fail
@continue:
    jsr $ffe1
    beq @abort
    lda #3
    sta peer_try
    jmp @receive
@abort:
    jsr $ffab
    jmp fast_fail
@done:
    jsr $ffab
    lda #3
    sta peer_try
@confirm:
    jsr peer_gap
    lda #'D'
    jsr receipt
    bcc @confirmed
    dec peer_try
    bne @confirm
    jmp fast_fail
@confirmed:
    jsr control_close
    jsr file_close
    ldx $c1
    ldy $c2
    jsr restore_peer_ptr
    lda #$40
    sta $90
    clc
    rts
peer_gap:
    ldy #3
@outer:
    ldx #0
@wait:
    dex
    bne @wait
    dey
    bne @outer
    rts
fast_unavailable:
    ; Only an ordinary read-only PRG name is eligible. No payload was
    ; accepted yet. Disarm the stale peer and reopen on conventional IEC.
    jsr control_close
    jsr file_close
    jsr restore_peer_ptr
    ldx reloc
    ldy reloc+1
    lda #0
    sta peer_unit
    sta $90
    jmp base_load
fast_fail:
    jsr control_close
    jsr file_close
    jsr restore_peer_ptr
    lda #0
    sta peer_unit
    lda #2
    sta $90
    lda #4
    sec
    rts
restore_peer_ptr:
    lda ptr_copy
    sta $c1
    lda ptr_copy+1
    sta $c2
    rts
valid_frame:
    lda hdr
    cmp #1
    bne @bad
    lda hdr+1
    cmp #2
    bcs @bad
    ldx #1
@id:
    lda hdr+2,x
    cmp token,x
    bne @bad
    lda hdr+4,x
    cmp seq,x
    bne @bad
    dex
    bpl @id
    ldx #2
@offset:
    lda hdr+6,x
    cmp offset,x
    bne @bad
    dex
    bpl @offset
    lda hdr+9
    beq @bad
    cmp #129
    bcs @bad
    cmp #128
    beq :+
    lda hdr+1
    beq @bad
:
    jsr crc_init
    ldy #0
@header:
    lda hdr,y
    jsr crc_byte
    iny
    cpy #10
    bne @header
    ldy #0
@payload:
    lda blockbuf,y
    jsr crc_byte
    iny
    cpy hdr+9
    bne @payload
    lda crc_lo
    cmp target_addr
    bne @bad
    lda crc_hi
    cmp target_addr+1
    bne @bad
    clc
    rts
@bad:
    sec
    rts
fast_receive:
    php
    lda $dd00
    and #7
    sta wire_latch
    ora #$10
    sta $dd00
    lda #8
    sta peer_total
    ldx #0
    ldy #0
@hand:
    bit $dd00
    bpl @ack
    dex
    bne @hand
    dey
    bne @hand
    dec peer_total
    bne @hand
    beq @bad
@ack:
    sei
    lda wire_latch
    sta $dd00
    ldx #0
@release:
    bit $dd00
    bmi @ready
    dex
    bne @release
    beq @bad
@ready:
    ldy #0
@header:
    jsr fast_byte
    bcs @bad
    sta hdr,y
    iny
    cpy #10
    bne @header
    lda hdr+9
    beq @bad
    cmp #129
    bcs @bad
    ldy #0
@payload:
    jsr fast_byte
    bcs @bad
    sta blockbuf,y
    iny
    cpy hdr+9
    bne @payload
    jsr fast_byte
    bcs @bad
    sta target_addr
    jsr fast_byte
    bcs @bad
    sta target_addr+1
    plp
    clc
    rts
@bad:
    lda wire_latch
    sta $dd00
    plp
    sec
    rts
fast_byte:
    lda #8
    sta wire_bits
@symbol:
    ldx #0
@wait:
    lda $dd00
    bpl @one
    and #$40
    beq @zero
    dex
    bne @wait
    beq @bad
@one:
    sec
    ror wire_data
    lda wire_latch
    ora #$10
    sta $dd00
    ldx #0
@wait_one:
    bit $dd00
    bmi @release
    dex
    bne @wait_one
    beq @bad
@zero:
    clc
    ror wire_data
    lda wire_latch
    ora #$20
    sta $dd00
    ldx #0
@wait_zero:
    bit $dd00
    bvs @release
    dex
    bne @wait_zero
    beq @bad
@release:
    lda wire_latch
    sta $dd00
    dec wire_bits
    bne @symbol
    lda wire_data
    clc
    rts
@bad:
    sec
    rts
