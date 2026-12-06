; BASIC 10 SYS2061. Use public LOAD to bring the utility to $C000 without
; extending BASIC's program pointers into machine-code RAM.
.segment "HEADER"
    .word $0801
.segment "CODE"
    .word endline
    .word 10
    .byte $9e,"2061",0
endline:
    .word 0
run:
    .assert run=$080d, error, "SYS target moved"
    lda #7
    ldx #<filename
    ldy #>filename
    jsr $ffbd
    lda #1
    ldx $ba
    cpx #8
    bcs :+
    ldx #8
:   ldy #1
    jsr $ffba
    lda #0
    ldx #0
    ldy #$c0
    jsr $ffd5
    bcs @error
    jmp $c000
@error:
    ldx #0
@out:
    lda message,x
    beq @ret
    jsr $ffd2
    inx
    bne @out
@ret:
    rts
filename: .byte "IFFYDOS"
message: .byte 13,"?IFFYDOS UTILITY LOAD ERROR",13,0
