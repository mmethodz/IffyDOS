; Isolated fixture. Cascade CIA2 timer A Phi2 into timer B to measure an actual
; public LOAD. Output at $0f00: elapsed cycles (LE), end X/Y, carry, READST.
.setcpu "6502"
.segment "HEADER"
    .word $0c00
.segment "CODE"
    jmp small
    jmp large
small:
    lda #0
    sta mode
    lda #8
    ldx #<filename
    ldy #>filename
    jmp begin
large:
    lda #1
    sta mode
    lda #8
    ldx #<longname
    ldy #>longname
begin:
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
@count:
    lda $dd04,x
    eor #$ff
    sta $0f00,x
    dex
    bpl @count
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
    ldx mode
    beq :+
    lda #$10
:   sta $fc
    lda #19
    ldy #0
@verify:
    cmp ($fb),y
    bne @different
    clc
    adc #73
    iny
    beq @page
    cpy #128
    bne @limit
    beq @extra
@page:
    inc $fc
@extra:
    clc
    adc #1
@limit:
    ldx $fc
    cpx $0f05
    bne @verify
    cpy $0f04
    bne @verify
    beq @restore
@different:
    inc $0f08
@restore:
    pla
    sta $fc
    pla
    sta $fb
    pla
    sta $01
    rts
filename: .byte "IFFYTEST"
longname: .byte "BENCH177"
mode: .byte 0
