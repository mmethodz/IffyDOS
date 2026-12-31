; Public 1541 mechanism signals and Commodore GCR on-disk encoding.
diskpb = $1c00
diskpa = $1c01
dt1lo = $1c04
dt1hi = $1c05
difr = $1c0d
raw = $0300
rawheader = $04d0
decoded = $0507               ; sector payload lands at frame+10
legacy_data = $06f0
header = $04e0
rawptr = $20
destptr = $22
codes = $24
bitbuf = $25
bitsleft = $26
pairs = $27
group = $28
track = $29
sector = $2a
head = $2b
motor = $2c
zones = $2d
searches = $2e
remain = $2f
attempt = $30
media_init:
    ; Read driven stepper outputs. On power-up an input-configured VIA
    ; returns pull-ups here, which would move the head onto a half-track.
    lda #$6f
    sta $1c02
.ifdef STOCK_PATCH
    ; Stock DOS may have left the head at any track. Keep the two stepper
    ; outputs stable across M-E so the next header is on a whole track.
    lda diskpb
    and #3
    pha
.endif
    lda #0
    sta $1c03
    sta $1c0b
    sta head
    lda #$ee
    sta $1c0c
.ifdef STOCK_PATCH
    pla
    ora #$40
.else
    lda #$40
.endif
    sta motor
    sta diskpb
    rts
media_stop:
    lda motor
    and #$f3
    sta motor
    sta diskpb
    rts
spin:
    lda motor
    ora #$0c
    sta motor
    sta diskpb
    rts
density:
    lda #$60
    cpx #18
    bcc density_set
    lda #$40
    cpx #25
    bcc density_set
    lda #$20
    cpx #31
    bcc density_set
    lda #0
density_set:
    sta zones
    lda motor
    and #$9f
    ora zones
    sta motor
    sta diskpb
    rts
; Catch the trailing edge of the current or next SYNC. Timer 1 bounds the wait even on no disk.
next_sync:
    lda #$ff
    sta dt1lo
    sta dt1hi
next_sync_enter:
    lda difr
    and #$40
    bne media_fail
    lda diskpb
    bmi next_sync_enter
next_sync_edge:
    clv
    lda difr
    and #$40
    bne media_fail
    lda diskpb
    bpl next_sync_edge
    clc
    rts
media_fail:
    sec
    rts
.macro rawbyte
    .local wait,ready
wait:
    bvs ready
    lda difr
    and #$40
    beq wait
    jmp media_fail
ready:
    clv
    lda diskpa
.endmacro
; Preserve X as the five-byte GCR group index. Frequent V tests make byte
; sampling cheap; the VIA deadline still bounds a lost disk clock.
.macro lane_byte
    .local wait,ready
wait:
    .repeat 4
        bvs ready
    .endrepeat
    lda difr
    and #$40
    beq wait
    jmp media_fail
ready:
    clv
    lda diskpa
.endmacro
capture_first = $b0
lane0 = raw
lane1 = raw+65
lane2 = raw+130
lane3 = raw+195
lane4 = raw+260
lane_a = $0250
lane_d = lane_a+65
capture_header:
    jsr next_sync
    bcs capture_header_ret
    rawbyte
    cmp #$52            ; first eight encoded bits of the public $08 block ID
    bne media_fail
    sta rawheader
    ldx #1
capture_header_byte:
    rawbyte
    sta rawheader,x
    inx
    cpx #10
    bne capture_header_byte
    clc
capture_header_ret:
    rts
capture_data:
.ifdef DRIVE_PROFILE
    read_drive_timer profile_raw_start
.endif
    jsr next_sync
    jcs capture_data_ret
    lda #0
    sta rawptr
    ldx #$ff
capture_group:
    lane_byte
    inx
    cpx #65
    jeq capture_last
    sta capture_first
    sta lane0,x
    lane_byte
    sta lane1,x
    tay
    lda gcr_page_a,y
    sta rawptr+1
    lane_byte
    sta lane2,x
    ldy capture_first
    lda (rawptr),y
    sta lane_a,x
    lane_byte
    sta lane3,x
    tay
    lda gcr_page_d,y
    sta rawptr+1
    lane_byte
    sta lane4,x
    tay
    lda (rawptr),y
    sta lane_d,x
    jmp capture_group
capture_last:
    clc
capture_data_ret:
.ifdef DRIVE_PROFILE
    php
    jsr profile_raw_end
    plp
.endif
    rts

; Each group of five disk bytes contains eight five-bit symbols. Direct bit
; extraction keeps decoding comfortably below a revolution per sector.
decode:
    ldy #0
@next_group:
    .repeat 5,I
        lda (rawptr),y
        sta gcr_bytes+I
        iny
    .endrepeat
    ldy #0
    lda gcr_bytes
    lsr
    lsr
    lsr
    tax
    lda gcr_inverse,x
    cmp #$ff
    jeq @bad
    asl
    asl
    asl
    asl
    sta group
    lda gcr_bytes+1
    rol
    rol
    rol
    and #3
    sta codes
    lda gcr_bytes
    and #7
    asl
    asl
    ora codes
    jsr put_low
    jcs @bad
    lda gcr_bytes+1
    lsr
    and #31
    jsr put_high
    jcs @bad
    lda gcr_bytes+1
    lsr
    lda gcr_bytes+2
    ror
    lsr
    lsr
    lsr
    and #31
    jsr put_low
    jcs @bad
    lda gcr_bytes+3
    asl
    lda gcr_bytes+2
    rol
    and #31
    jsr put_high
    jcs @bad
    lda gcr_bytes+3
    lsr
    lsr
    and #31
    jsr put_low
    jcs @bad
    lda gcr_bytes+4
    rol
    rol
    rol
    rol
    and #7
    sta codes
    lda gcr_bytes+3
    and #3
    asl
    asl
    asl
    ora codes
    jsr put_high
    jcs @bad
    lda gcr_bytes+4
    and #31
    jsr put_low
    bcs @bad
    clc
    lda rawptr
    adc #5
    sta rawptr
    bcc :+
    inc rawptr+1
:   clc
    lda destptr
    adc #4
    sta destptr
    bcc :+
    inc destptr+1
:   ldy #0
    dec remain
    jne @next_group
    clc
@bad:
    rts
put_high:
    tax
    lda gcr_inverse,x
    cmp #$ff
    beq @bad
    asl
    asl
    asl
    asl
    sta group
    clc
    rts
@bad:
    sec
    rts
put_low:
    tax
    lda gcr_inverse,x
    cmp #$ff
    beq @bad
    ora group
    sta (destptr),y
    iny
    clc
    rts
@bad:
    sec
    rts
gcr_inverse:
    .byte $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,8,0,1,$ff,12,4,5
    .byte $ff,$ff,2,3,$ff,15,6,7,$ff,9,10,11,$ff,13,14,$ff
decode_header:
    jsr unpack_header
    bcs decode_header_ret
    lda header+2
    eor header+3
    eor header+4
    eor header+5
    cmp header+1
    bne decode_header_bad
    lda header
    cmp #8
    bne decode_header_bad
    lda header+3
    beq decode_header_bad
    cmp #36
    bcs decode_header_bad
    clc
decode_header_ret:
    rts
decode_header_bad:
    sec
    rts
seek:
    jsr spin
    lda head
    bne seek_move
    ; Identify the current track from a valid on-disk header at its density.
    lda #80
    sta searches
seek_discover:
    jsr capture_header
    bcs seek_another
    jsr decode_header
    bcs seek_another
    lda header+3
    sta head
    ; A controller reset can clear the phase latch while the physical head
    ; stays put. A verified whole-track header identifies the coil phase.
    ; Restore that phase before issuing relative half-step movements.
    lsr
    lda motor
    and #$fc
    bcs :+
    ora #2
:
    sta motor
    sta diskpb
    bne seek_move
seek_another:
    dec searches
    beq seek_bad
    lda searches
    and #3
    bne seek_discover
    lda motor
    clc
    adc #$20
    and #$7f
    sta motor
    sta diskpb
    jmp seek_discover
seek_move:
    lda head
    cmp track
    beq seek_zone
    bcc seek_out
    ldx #$ff
    dec head
    jmp seek_two
seek_out:
    ldx #1
    inc head
seek_two:
    stx stepdir
    jsr halfstep
    jsr halfstep
    jmp seek_move
seek_zone:
    ldx track
    jsr density
    clc
    rts
seek_bad:
    sec
    rts
halfstep:
    lda motor
    clc
    adc stepdir
    and #3
    sta zones
    lda motor
    and #$fc
    ora zones
    sta motor
    sta diskpb
    ldy #6
halfstep_ms:
    ldx #0
halfstep_wait:
    dex
    bne halfstep_wait
    dey
    bne halfstep_ms
    rts
; On success decoded+1..decoded+256 contains one checksum-verified sector.
read_sector:
    lda track
    beq read_sector_bad
    cmp #36
    bcs read_sector_bad
    tax
    lda sector
    cmp sectors_per_track-1,x
    bcs read_sector_bad
    jsr seek
    bcs read_sector_bad
    jsr wanted_header
    lda #90
    sta searches
read_sector_search:
    node 1
    jsr capture_header
    bcs read_sector_again
    lda rawheader+2
    and #15
    cmp wanted
    bne read_sector_again
    lda rawheader+3
    cmp wanted+1
    bne read_sector_again
    lda rawheader+4
    cmp wanted+2
    bne read_sector_again
    ; Decode only on the following revolution if necessary. Capture the paired
    ; data before decoding so no software decoding deadline depends on rotation.
    jsr capture_data
    bcs read_sector_again
    jsr decode_header
    bcs read_sector_again
    lda header+3
    cmp track
    bne read_sector_again
    lda header+2
    cmp sector
    beq read_sector_body
read_sector_again:
    dec searches
    bne read_sector_search
read_sector_bad:
    sec
    rts
read_sector_body:
    node 3
    jsr decode_sector
    bcs read_sector_bad
    lda decoded
    cmp #7
    bne read_sector_bad
    ldx #0
    lda #0
read_sector_xor:
    .repeat 16,I
        eor decoded+1+I*16,x
    .endrepeat
    inx
    cpx #16
    bne read_sector_xor
    cmp decoded+257
    bne read_sector_bad
    clc
    rts
sectors_per_track:
    .repeat 17
        .byte 21
    .endrepeat
    .repeat 7
        .byte 19
    .endrepeat
    .repeat 6
        .byte 18
    .endrepeat
    .repeat 5
        .byte 17
    .endrepeat

; The last twenty bits of each header's first GCR group encode sector and
; track. Match those before capturing an entire data block. This also keeps
; the acquisition loop fast enough to visit every header in one revolution.
wanted_header:
    lda sector
    lsr
    lsr
    lsr
    lsr
    tax
    lda disk_code,x
    lsr
    sta wanted
    lda #0
    ror
    sta wanted+1
    lda sector
    and #15
    tax
    lda disk_code,x
    asl
    asl
    ora wanted+1
    sta wanted+1
    lda track
    lsr
    lsr
    lsr
    lsr
    tax
    lda disk_code,x
    lsr
    lsr
    lsr
    ora wanted+1
    sta wanted+1
    lda disk_code,x
    .repeat 5
        asl
    .endrepeat
    sta wanted+2
    lda track
    and #15
    tax
    lda disk_code,x
    ora wanted+2
    sta wanted+2
    rts
disk_code: .byte 10,11,18,19,14,15,22,23,9,25,26,27,13,29,30,21
