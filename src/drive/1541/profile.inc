; Diagnostic build only. A free-running serial VIA Timer 2 timestamps coarse
; stages. Header and word boundaries keep the sample interval under one wrap.
profile_totals = $0100
profile_clock = $a0
profile_now = $a2
profile_node = $a4
profile_delta = $a5
profile_new = $a7
profile_active = $a8
.macro node number
.ifdef DRIVE_PROFILE
    php
    pha
    txa
    pha
    lda #number
    jsr profile_tick
    pla
    tax
    pla
    plp
.endif
.endmacro
.ifdef DRIVE_PROFILE
profile_raw_start = $a9
.macro read_drive_timer dest
    .local sample
sample:
    lda $1809
    sta dest+1
    lda $1808
    sta dest
    lda $1809
    cmp dest+1
    bne sample
.endmacro
profile_raw_end:
    read_drive_timer profile_now
    lda profile_raw_start
    sec
    sbc profile_now
    sta profile_delta
    lda profile_raw_start+1
    sbc profile_now+1
    tay
    lda profile_totals+8
    clc
    adc profile_delta
    sta profile_totals+8
    tya
    adc profile_totals+9
    sta profile_totals+9
    bcc :+
    inc profile_totals+10
    bne :+
    inc profile_totals+11
:   rts
profile_begin:
    lda #255
    sta $1808
    sta $1809
    sta profile_clock
    sta profile_clock+1
    lda #0
    ldx #31
@clear:
    sta profile_totals,x
    dex
    bpl @clear
    sta profile_node
    inc profile_active
    rts
profile_tick:
    sta profile_new
    lda profile_active
    beq profile_tick_end
    read_drive_timer profile_now
    lda profile_clock
    sec
    sbc profile_now
    sta profile_delta
    lda profile_clock+1
    sbc profile_now+1
    sta profile_delta+1
    ldx profile_node
    lda profile_totals,x
    clc
    adc profile_delta
    sta profile_totals,x
    lda profile_totals+1,x
    adc profile_delta+1
    sta profile_totals+1,x
    bcc :+
    inc profile_totals+2,x
    bne :+
    inc profile_totals+3,x
:   lda profile_now
    sta profile_clock
    lda profile_now+1
    sta profile_clock+1
    lda profile_new
    asl
    asl
    sta profile_node
profile_tick_end:
    rts
.endif
