; The stock BASIC memory pointers give the same total at a cold boot even
; with a different BASIC memory ceiling. Never clear a BASIC program to draw it.
welcome:
    lda #<title
    ldy #>title
    jsr $ab1e
    lda $37
    sec
    sbc $2b
    tax
    lda $38
    sbc $2c
    jsr $bdcd
    lda #<$e460             ; the installed KERNAL supplies its own suffix
    ldy #>$e460
    jsr $ab1e               ; BASIC V2 STROUT
    lda #<after_count
    ldy #>after_count
    jmp $ab1e
.segment "BOOTDATA"          ; used once, before the first sector enters the buffer
title: .byte 147,13,"    **** COMMODORE 64 BASIC V2 ****",13,13," 64K RAM SYSTEM  ",0
.segment "TAPE"
after_count: .byte 13," IFFYDOS PEER   F1 DIRECTORY   @? HELP",13,0
.segment "CODE"
