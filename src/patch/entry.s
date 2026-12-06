; Cold startup keeps the stock BASIC free-memory text. This short entry
; fetches only the original expansion bootstrap through the stock command channel.
.setcpu "6502"
.segment "COLD"
    jmp cold_ready           ; BASIC already initialized its vectors, memory and X=$FB
.segment "TITLE"
.org $e473
    .byte "C64",13,0
cold_ready:
    txs                      ; stock cold-start stack, after BASIC's NEW
    jsr activate
    jmp $e386                ; stock READY path on success or an unpaired drive
command: .byte "M-R",$00,$bf,$c0
channel:
    ldx #15
    jsr $ffc6
    bcs cleanup
    ldy #$40
@read:
    jsr $ffcf
    cpy #$46
    bcs @store
    cmp command-$40,y
    bne cleanup
@store:
    sta $02fc,y              ; $033c .. $03fb
    iny
    beq ready_stage
    ldx $90
    beq @read
cleanup:
    jsr $ffcc
    lda #15
    jmp $ffc3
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
ready_stage:
    jmp $0342
.segment "BORDER"
    .byte 0                  ; VIC-II $D020 cold-start color
