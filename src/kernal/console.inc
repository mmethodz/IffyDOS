console_init:
    lda #$1b
    sta $d011
    lda #$c8
    sta $d016
    lda #$14
    sta $d018
    lda #0
    sta $d015
    sta $d020
    lda #6
    sta $d021
    lda #14
    sta ink
clear_screen:
    ldx #0
@page:
    lda #$20
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $06e8,x
    lda ink
    sta $d800,x
    sta $d900,x
    sta $da00,x
    sta $dae8,x
    inx
    bne @page
    stx row
    stx column
    jmp row_pointer
row_pointer:
    ldx row
    lda rowlo,x
    sta screenptr
    lda rowhi,x
    sta screenptr+1
    rts
rowlo: .repeat 25,I
    .byte <($400+40*I)
.endrepeat
rowhi: .repeat 25,I
    .byte >($400+40*I)
.endrepeat
plot:
    bcs @get
    cpx #25
    bcs @get
    cpy #40
    bcs @get
    sty column
    stx row
    jsr row_pointer
@get:
    ldx row
    ldy column
    rts
newline:
    lda #0
    sta column
down:
    lda row
    cmp #24
    bcs @scroll
    inc row
    jmp row_pointer
@scroll:
    ldx #0
@copy:
    .repeat 3,I
        lda $0428+I*$100,x
        sta $0400+I*$100,x
        lda $d828+I*$100,x
        sta $d800+I*$100,x
    .endrepeat
    inx
    bne @copy
@tail:
    lda $0728,x
    sta $0700,x
    lda $db28,x
    sta $db00,x
    inx
    cpx #192
    bne @tail
    ldx #39
@last:
    lda #32
    sta $07c0,x
    lda ink
    sta $dbc0,x
    dex
    bpl @last
    jmp row_pointer
chrout:
    stx chr_save_x
    sty chr_save_y
    pha
    ldx outputdev
    cpx #3
    beq @screen
    jsr ciout
    jmp @exit
@screen:
    jsr display
@exit:
    pla
    ldx chr_save_x
    ldy chr_save_y
    rts
chr_save_x = work+$c3
chr_save_y = work+$c4
display:
    cmp #$0d
    beq newline
    cmp #$93
    jeq clear_screen
    cmp #$13
    bne @del
    lda #0
    sta row
    sta column
    jmp row_pointer
@del:
    cmp #20
    bne @left
    jsr cursor_left
    lda #32
    bne paint
@left:
    cmp #157
    beq cursor_left
    cmp #29
    beq cursor_right
    cmp #17
    jeq down
    cmp #145
    bne @case
    ldx row
    beq display_done
    dec row
    jmp row_pointer
@case:
    cmp #14
    bne @upper
    lda #$16
    sta $d018
    rts
@upper:
    cmp #142
    bne @printable
    lda #$14
    sta $d018
    rts
@printable:
    cmp #32
    bcc display_done
    cmp #$80
    bcc @low
    cmp #$a0
    bcc display_done
    cmp #$c0
    bcc @mid
    cmp #$ff
    bne @high
    lda #$5e
    bne @draw
@high:
    and #$7f
    jmp @draw
@mid:
    sec
    sbc #$40
    jmp @draw
@low:
    cmp #$40
    bcc @draw
    and #$3f
@draw:
    jsr paint
cursor_right:
    inc column
    lda column
    cmp #40
    jcs newline
display_done:
    rts
cursor_left:
    lda column
    bne @back
    lda row
    beq @ret
    dec row
    lda #40
    sta column
    jsr row_pointer
@back:
    dec column
@ret:
    rts
paint:
    ldy column
    sta (screenptr),y
    lda screenptr+1
    clc
    adc #$d4
    sta screenptr+1
    lda ink
    sta (screenptr),y
    lda screenptr+1
    sec
    sbc #$d4
    sta screenptr+1
    rts
scan_keys:
    ldx #0
@sample:
    lda select_row,x
    sta CIA
    lda CIA+1
    eor #$ff
    sta matrix,x
    inx
    cpx #8
    bne @sample
    lda #$ff
    sta CIA
    lda matrix+1
    and #$80
    sta modifier
    lda matrix+6
    and #$10
    ora modifier
    sta modifier
    lda #0
    sta keyindex
    ldx #0
@row:
    lda matrix,x
    and useful_keys,x
    beq @skip
    ldy #0
@find:
    lsr
    bcs @found
    iny
    bne @find
@found:
    tya
    ora keyindex
    tax
    cpx held
    beq @done
    stx held
    lda matrix+7
    and #$20
    bne @alt
    lda modifier
    bne @shift
    lda keys_plain,x
    jmp @push
@shift:
    lda keys_shift,x
    jmp @push
@alt:
    lda keys_cbm,x
    cmp #$a1
    bcc @push
    cmp #$aa
    bcs @push
    ldy modifier
    beq @push
    clc
    adc #$10
@push:
    ora #0
    beq @done
    ldx keycount
    cpx #10
    bcs @done
    sta keyboard,x
    inc keycount
@done:
    rts
@skip:
    lda keyindex
    clc
    adc #8
    sta keyindex
    inx
    cpx #8
    bne @row
    lda #$ff
    sta held
    rts
select_row: .byte $fe,$fd,$fb,$f7,$ef,$df,$bf,$7f
useful_keys: .byte $ff,$7f,$ff,$ff,$ff,$ff,$ef,$db
getin:
    lda inputdev
    bne chrin
    php
    sei
    ldx keycount
    beq @empty
    lda keyboard
    pha
    ldy #0
@pull:
    iny
    cpy keycount
    beq @last
    lda keyboard,y
    sta keyboard-1,y
    jmp @pull
@last:
    dec keycount
    pla
    plp
    ora #0
    clc
    rts
@empty:
    plp
    lda #0
    clc
    rts
chrin:
    lda inputdev
    jne acptr
@wait:
    jsr getin
    beq @wait
    rts
stop:
    lda matrix+7
    and #$80
    beq @no
    lda #0
    rts
@no:
    lda #$ff
    rts
