; IffyDOS benchmark - X64 Native
; Copyright Siteledger Solutions, 2026
; Export this target as a PRG, then use tools/benchmark_disk.py.
; LOAD"BENCH",8,1 then SYS3075 runs the 177-block timing test.
.org $0801
    .byte $0b, $08, $0a, $00, $9e, $32, $30, $36, $31, $00, $00, $00
start:
    rts
; Isolated fixture. Cascade CIA2 timer A Phi2 into timer B to measure an actual
; public LOAD. Output at $0f00: elapsed cycles (LE), end X/Y, carry, READST.
.org $0c00
    jmp bench_small
    jmp bench_large
bench_small:
    lda #0
    sta bench_mode
    lda #8
    ldx #<bench_filename
    ldy #>bench_filename
    jmp bench_begin
bench_large:
    lda #1
    sta bench_mode
    lda #8
    ldx #<bench_longname
    ldy #>bench_longname
bench_begin:
    jsr $ffbd
    lda #1
    ldx #8
    ldy #1
    jsr $ffba
    lda #0
    sta $dd0e
    sta $dd0f
    lda #$ff
    sta $dd04
    sta $dd05
    sta $dd06
    sta $dd07
    lda #$51
    sta $dd0f
    lda #$11
    sta $dd0e
    lda #0
    tax
    tay
    jsr $ffd5
    php
    lda #0
    sta $dd0e
    sta $dd0f
    stx $0f04
    sty $0f05
    pla
    and #1
    sta $0f06
    jsr $ffb7
    sta $0f07
    ldx #3
bench_begin_local_count:
    lda $dd04,x
    eor #$ff
    sta $0f00,x
    dex
    bpl bench_begin_local_count
; Inspect the actual bytes after the timer stops. The benchmark temporarily
; exposes RAM beneath BASIC and restores the original processor port.
    lda #0
    sta $0f08
    lda $01
    pha
    and #$fe
    sta $01
    lda $fb
    pha
    lda $fc
    pha
    lda #0
    sta $fb
    lda #$20
    ldx bench_mode
    beq bench_anon_1
    lda #$10
bench_anon_1:
    sta $fc
    lda #19
    ldy #0
bench_begin_local_verify:
    cmp ($fb),y
    bne bench_begin_local_different
    clc
    adc #73
    iny
    beq bench_begin_local_page
    cpy #128
    bne bench_begin_local_limit
    beq bench_begin_local_extra
bench_begin_local_page:
    inc $fc
bench_begin_local_extra:
    clc
    adc #1
bench_begin_local_limit:
    ldx $fc
    cpx $0f05
    bne bench_begin_local_verify
    cpy $0f04
    bne bench_begin_local_verify
    beq bench_begin_local_restore
bench_begin_local_different:
    inc $0f08
bench_begin_local_restore:
    pla
    sta $fc
    pla
    sta $fb
    pla
    sta $01
    rts
bench_filename:
    .byte $49, $46, $46, $59, $54, $45, $53, $54  ; .byte "IFFYTEST"
bench_longname:
    .byte $42, $45, $4e, $43, $48, $31, $37, $37  ; .byte "BENCH177"
bench_mode:
    .byte 0
bench_end:
