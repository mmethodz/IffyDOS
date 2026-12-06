; Loaded from the 1541-II expansion into C64 RAM outside BASIC's workspace.
.setcpu "6502"
.include "branches.inc"
STOCK_PATCH = 1
peerwork = $ce00
.segment "CODE"
enable:
    lda #8
    sta peer_request
    jsr unit_idle
    bcs @return
    lda #0
    sta pair_serial
    sta visible_requested
    sta peer_unit
    ; M-E is sent only after the ROM bootstrap identified the expansion.
    lda #5
    ldx #<enter_command
    ldy #>enter_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs @return
    lda #15
    jsr $ffc3
    bcs @return
    ldx #8
    jsr pair_unit
    bcs @return
    php
    sei
    lda $0330
    sta previous_load
    lda $0331
    sta previous_load+1
    lda #<load_dispatch
    sta $0330
    lda #>load_dispatch
    sta $0331
    plp
    ldx #0
@message:
    lda paired,x
    beq @return
    jsr $ffd2
    inx
    bne @message
@return:
    rts
enter_command: .byte "M-E",$00,$80
paired: .byte "IFFYDOS PEER",13,0
previous_load: .word 0
.include "peer.inc"
