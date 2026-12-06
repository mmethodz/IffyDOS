.setcpu "6502"
.include "branches.inc"
WEDGE = 1
.segment "HEADER"
    .word $c000
.segment "CODE"
    jmp start_wedge
start_wedge:
    lda hook_magic
    cmp #$a7
    beq :+
    lda #0
    sta peer_unit
    sta pair_serial
:   jmp shell
install_hook:
    php
    sei
    lda $0330
    cmp #<load_dispatch
    bne @install
    lda $0331
    cmp #>load_dispatch
    beq @done
@install:
    lda $0330
    sta previous_load
    lda $0331
    sta previous_load+1
    lda #<load_dispatch
    sta $0330
    lda #>load_dispatch
    sta $0331
    lda #$a7
    sta hook_magic
@done:
    plp
    rts
uninstall_hook:
    php
    sei
    lda $0330
    cmp #<load_dispatch
    bne @done
    lda $0331
    cmp #>load_dispatch
    bne @done
    lda previous_load
    sta $0330
    lda previous_load+1
    sta $0331
    lda #0
    sta hook_magic
@done:
    plp
    rts
previous_load: .word 0
hook_magic: .byte 0
.include "shell.inc"
.include "peer.inc"
.segment "WORK"
shellwork: .res 16
linecnt: .res 1
peerwork: .res 243
lines: .res 80
