; Shared by the KERNAL and the BASIC SYS utility. All conventional traffic
; below enters the published KERNAL table. Only granted frames drive CIA2.
.ifdef WEDGE
peerstate = peerwork
blockbuf = peerwork
hdr = peerstate+128
token = peerstate+138
.else
peerstate = peerwork+128
hdr = peerwork
blockbuf = peerwork+10
token = peerstate+252
.endif
.export hdr, blockbuf, token, seq, crc_lo, target_addr, peer_frames
seq = peerstate+140
offset = peerstate+142
nonce = peerstate+145
peer_unit = peerstate+149
peer_request = peerstate+150
peer_index = peerstate+151
peer_size = peerstate+152
peer_op = peerstate+153
peer_try = peerstate+154
peer_total = peerstate+155
crc_lo = peerstate+156
crc_hi = peerstate+157
wire_data = peerstate+158
wire_bits = peerstate+159
wire_latch = peerstate+160
target_addr = peerstate+161
reloc = peerstate+163
ptr_copy = peerstate+165
peer_eof = peerstate+167
peer_err = peerstate+168
pair_serial = peerstate+169
peer_frames = peerstate+170
file_base = peerstate+171         ; address corresponding to byte 0 (PRG prefix)
file_end = peerstate+173
span_end = peerstate+175
ordinal_twice = peerstate+177
sector_seen = peerstate+179       ; two fragment bits per logical sector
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
    cmp #2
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
.if .defined(WEDGE) .or .defined(STOCK_PATCH)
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
.ifdef PROMPT_CRC
    lda peer_size
    sec
    sbc #2
    ldy #<blockbuf
    jsr resident_crc
    cmp blockbuf+1,y
    bne @bad
    txa
    cmp blockbuf,y
    bne @bad
.else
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
.endif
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
    cmp #'T'
    beq @send
    lda seq+1
    jsr hex_append
    lda seq
    jsr hex_append
@send:
    jsr control_open
    bcs @bad
    lda #10
.ifdef DRIVE_PROFILE
    ldx peer_op
    cpx #'D'
    bne :+
    lda #42
:
.endif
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
    .ifdef DRIVE_PROFILE
        ldx peer_op
        cpx #'D'
        bne :+
        ldx #31
@stats:
        lda blockbuf+8,x
        sta $0e80,x
        dex
        bpl @stats
:
    .endif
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
    lda $d015
    bne @ordinary
    lda $d01a                 ; an active raster IRQ owns video timing
    and #1
    bne @ordinary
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
.if .defined(WEDGE) .or .defined(STOCK_PATCH)
    jmp (previous_load)
.else
    jmp fileload
.endif
fast_load:
.if !(.defined(WEDGE) .or .defined(STOCK_PATCH))
    jsr group_video_standard
.endif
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
.ifndef WEDGE
    sta peerstate+254
    sta peerstate+255
.endif
    ldx #63
@clear_seen:
    sta sector_seen,x
    dex
    bpl @clear_seen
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
    .ifdef WEDGE
        lda #'G'
    .else
        lda #'T'
    .endif
    jsr receipt
    jcs fast_unavailable
.ifdef STOCK_PATCH
    bit $9d                 ; direct-mode messages follow the KERNAL SETMSG flag
    bpl :+
    ldx #0
@message:
    lda loading_message,x
    jsr $ffd2
    inx
    cpx #loading_end-loading_message
    bne @message
:
    jsr group_video_standard
.endif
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
.ifndef WEDGE
    inc peerstate+254
    bne :+
    inc peerstate+255
:
.endif
    jsr $ffab
    dec peer_try
    bne @again
    jmp fast_fail
@commit:
    ldy #0
    lda seq
    ora seq+1
    bne @position
    lda hdr+6
    ora hdr+8
    jne fast_fail
    lda hdr+9
    cmp #2
    jcc fast_fail
    ldx blockbuf
    lda blockbuf+1
    ldy $b9
    bne :+
    ldx reloc
    lda reloc+1
:   sta file_end+1
    stx file_end
    txa
    sec
    sbc #2
    sta file_base
    lda file_end+1
    sbc #0
    jcc fast_fail
    sta file_base+1
    ldy #2
@position:
    sty peer_index
    ; A 1541 sector contributes 254 file bytes. File byte zero is the
    ; two-byte PRG prefix, immediately before the caller's load address.
    lda hdr+6
    asl
    sta ordinal_twice
    lda #0
    rol
    sta ordinal_twice+1
    lda file_base
    sec
    sbc ordinal_twice
    sta $c1
    lda file_base+1
    sbc ordinal_twice+1
    clc
    adc hdr+6
    jcs fast_fail
    sta $c2
    lda hdr+8
    beq @bounds
    lda $c1
    clc
    adc #128
    sta $c1
    bcc @bounds
    inc $c2
    jeq fast_fail
@bounds:
    lda $c1
    clc
    adc peer_index
    lda $c2
    adc #0
    cmp #8
    jcc fast_fail
    lda $c1
    clc
    adc hdr+9
    sta span_end
    lda $c2
    adc #0
    jcs fast_fail
    sta span_end+1
.if .defined(WEDGE) .or .defined(STOCK_PATCH)
    cmp #$c0
.else
    cmp #$ce
.endif
    bcc @range_ok
    jne fast_fail
    lda span_end
    jne fast_fail
@range_ok:
    lda hdr+6
    and #3
    asl
    ora hdr+8
    tax
    lda seen_bits,x
    sta ordinal_twice
    lda hdr+6
    lsr
    lsr
    tax
    lda sector_seen,x
    and ordinal_twice
    jne fast_fail
    lda sector_seen,x
    ora ordinal_twice
    sta sector_seen,x
    ldy peer_index
@copy:
    cpy hdr+9
    beq @end
    lda blockbuf,y
    sta ($c1),y
    iny
    bne @copy
@end:
    lda file_end
    cmp span_end
    lda file_end+1
    sbc span_end+1
    bcs @advance
    lda span_end
    sta file_end
    lda span_end+1
    sta file_end+1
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
    lda file_end
    sec
    sbc file_base
    cmp offset
    jne fast_fail
    ; CMP changes carry, so compute the word difference again.
    lda file_end
    sec
    sbc file_base
    lda file_end+1
    sbc file_base+1
    cmp offset+1
    jne fast_fail
    lda offset+2
    jne fast_fail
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
    ldx file_end
    ldy file_end+1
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
    ; No payload was accepted. Reopen through conventional IEC. The stock
    ; patch keeps its paired drive available for the next filename.
    jsr control_close
    jsr file_close
    jsr restore_peer_ptr
    ldx reloc
    ldy reloc+1
    lda #0
.ifndef STOCK_PATCH
    sta peer_unit
.endif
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
.ifndef WEDGE
    lda display_saved
    beq :+
    sta $d011
    lda #0
    sta display_saved
:
.endif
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
    lda hdr+7
    bne @bad
    lda hdr+8
    cmp #2
    bcs @bad
    tax
    lda hdr+9
    beq @bad
.ifdef WEDGE
    cmp fragment_limit,x
    bcs @bad
.else
    cpx #0
    bne @bad
    cmp #255
    beq @bad
.endif
.ifndef WEDGE
    jsr packet_crc
    cpx target_addr
    bne @bad
    cmp target_addr+1
    bne @bad
.else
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
.endif
    clc
    rts
@bad:
    sec
    rts
.ifndef WEDGE
; A holds the high CRC byte and X the low byte. The full-sector receiver
; already has a contiguous staging buffer; neither pass touches user RAM.
packet_crc:
.ifdef PROMPT_CRC
    ldy #<hdr
    lda hdr+9
resident_crc:
    ; Packets start at $CE00 and control replies at $CE0A. Both end at
    ; $CE0A + A, exclusive. Index the source through a private RAM operand
    ; so X and Y can index the nibble tables and A can retain the high CRC.
    .assert <hdr = 0 .and blockbuf = hdr+10, error, "CRC buffer layout"
    sty @read+1
    sta @length+1
    clc
    adc #10
    sta @limit+1
    lda #>hdr
    sta @read+2
    adc #0
    sta @page+1
    lda #$ff
    sta crc_lo
@read:
    eor hdr
    tay
    and #15
    tax
    tya
    lsr
    lsr
    lsr
    lsr
    tay
    lda crc_lo
    eor crc_low_hi,x
    eor crc_high_hi,y
    pha
    lda crc_low_lo,x
    eor crc_high_lo,y
    sta crc_lo
    pla
    inc @read+1
    bne :+
    inc @read+2
:   ldy @read+1
@limit:
    cpy #0
    bne @read
    ldy @read+2
@page:
    cpy #0
    bne @read
@length:
    ldy #0
    ldx crc_lo
    rts
.else
    lda #<blockbuf
    sta $c1
    lda #>blockbuf
    sta $c2
    lda hdr+9
    lsr
    lsr
    lsr
    sta peer_total
    lda hdr+9
    and #7
    sta peer_index
    lda #$ff
    ldx #$ff
    .repeat 10,I
        eor hdr+I
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    ldy peer_total
    beq @last
@eight:
    .repeat 8,I
        ldy #I
        eor ($c1),y
        tay
        txa
        eor crc_table_hi,y
        ldx crc_table_lo,y
    .endrepeat
    tay
    lda $c1
    clc
    adc #8
    sta $c1
    bcc :+
    inc $c2
:   tya
    dec peer_total
    bne @eight
@last:
    ldy #0
@tail:
    cpy peer_index
    beq @done
    sty peer_total
    eor ($c1),y
    tay
    txa
    eor crc_table_hi,y
    ldx crc_table_lo,y
    ldy peer_total
    iny
    bne @tail
@done:
    rts
.endif
.endif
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
    jeq @bad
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
    jeq @bad
@ready:
.ifndef WEDGE
    lda $dd00
    and #$3f
    sta group_xor
    lsr
    lsr
    eor group_xor
    ; All driven lower bits are 0..2; the same latch is present in every cell.
    sta group_xor
    ldy #0
    sty group_cursor
    lda #34
    sta group_limit
@group:
    jsr group_receive
    jcs @bad
    tya
    clc
    adc #8
    tay
@count:
    dec group_limit
    beq @received
    cpy #0
    bne @group
    ldx #15
@preserve:
    lda hdr,x
    sta spill_header,x
    dex
    bpl @preserve
    inc group_cursor
    bne @group
@received:
    ldy #11
@spill:
    lda hdr,y
    eor group_xor
    sta hdr+256,y
    dey
    bpl @spill
    ldy #15
@restore_header:
    lda spill_header,y
    sta hdr,y
    dey
    bpl @restore_header
    ldy #0
@page:
    dey
@unmask:
    lda hdr,y
    eor group_xor
    sta hdr,y
    dey
    cpy #$ff
    bne @unmask
    ldx hdr+9
    lda blockbuf,x
    sta target_addr
    lda blockbuf+1,x
    sta target_addr+1
.else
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
.endif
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
.ifndef WEDGE
.include "group.inc"
.else
    lda wire_latch
    ora #$10
    sta $dd00
    ldx #0
@offer:
    bit $dd00
    bpl @ready
    dex
    bne @offer
    beq @bad
@ready:
    ; Arm only where the next two raster lines cannot steal a character row.
    ; Sprites use the fully paced ordinary LOAD path.
@raster:
    lda $d012
    sec
    sbc $d011
    and #7
    beq @raster
    cmp #6
    bcs @raster
    lda wire_latch
    sta $dd00
    .repeat 13
        nop
    .endrepeat
    lda $dd00
    and #$c0
    lsr
    lsr
    sta wire_data
    .repeat 5
        nop
    .endrepeat
    .repeat 2
        lda $dd00
        and #$c0
        ora wire_data
        lsr
        lsr
        sta wire_data
        nop
        nop
        nop
    .endrepeat
    lda $dd00
    and #$c0
    ora wire_data
    sta wire_data
    ldx #0
@idle:
    lda $dd00
    cmp #$c0
    bcs @done
    dex
    bne @idle
@bad:
    sec
    rts
@done:
    lda wire_data
    clc
    rts
.endif
seen_bits: .byte 1,2,4,8,16,32,64,128
fragment_limit: .byte 129,127
