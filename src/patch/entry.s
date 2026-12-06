; Only the ordinary sign-on text and the revision-3 spare area are used.
; All C64 calls go through Commodore's documented KERNAL jump table.
.setcpu "6502"
.segment "FOOT"
.org $e460
    .byte " FREE",0
command: .byte "M-R",$00,$bf,$c0
cleanup:
    jsr $ffcc
    lda #15
    bne close
.segment "TITLE"
.org $e479
    .byte "IFFYDOS",13,0
channel:
    ldx #15
    jsr $ffc6
    bcs cleanup
    ldy #0
@read:
    jsr $ffcf
    cpy #6
    bcs @store
    cmp command,y
    bne cleanup
@store:
    sta $033c,y
    iny
    cpy #$c0
    beq @ready
    lda $90
    beq @read
    bne cleanup
@ready:
    jmp $0342
.segment "ENTRY"
.org $e4b7
activate:
    lda #6
    ldx #<command
    ldy #>command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcc channel
    rts
close:
    jmp $ffc3
