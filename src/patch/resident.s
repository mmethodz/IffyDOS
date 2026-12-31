; Loaded from the 1541-II expansion into C64 RAM outside BASIC's workspace.
.setcpu "6502"
.include "branches.inc"
STOCK_PATCH = 1
PROMPT_CRC = 1
peerwork = $ce00
.segment "CODE"
enable:
    .import __TAPE_LOAD__, __TAPE_RUN__, __TAPE_SIZE__
    ldx #<__TAPE_SIZE__
@cassette:
    dex
    lda __TAPE_LOAD__,x
    sta __TAPE_RUN__,x
    cpx #0
    bne @cassette
    jmp start_pair
.segment "TAPE"
start_pair:
    lda #8
    sta peer_request
    jsr unit_idle
    jcs @return
    lda #0
    sta pair_serial
    sta visible_requested
    sta display_saved
    sta peer_unit
    sta peer_frames
    lda #24
    sta listing_end
    lda #8
    sta default_unit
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
    lda #<prompt_load
    sta $0330
    lda #>prompt_load
    sta $0331
    ldx #1
@vectors:
    lda $0304,x
    sta old_crunch,x
    lda $028f,x
    sta old_keys,x
    lda $0324,x
    sta old_input,x
    lda crunch_address,x
    sta $0304,x
    lda keys_address,x
    sta $028f,x
    lda input_address,x
    sta $0324,x
    dex
    bpl @vectors
    plp
@return:
    rts
enter_command: .byte "M-E",$00,$80
.segment "CODE"
previous_load: .word 0
.include "welcome.inc"
.include "peer.inc"
.include "prompt.inc"
