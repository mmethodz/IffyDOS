; Cold startup keeps the stock BASIC free-memory text. This short entry
; fetches only the original expansion bootstrap through the stock command channel.
.setcpu "6502"
.segment "COLD"
    ; Replace only the initial title call. BASIC still validates memory,
    ; computes the free count, executes NEW and enters its own READY loop.
    jsr activate
    jsr header
    nop
.segment "TITLE"
.org $e473
header:
    lda #$c0
    ldy #$ce                 ; resident title at $CEC0, valid until first LOAD
    cpy $0331                ; a failed activation leaves stock LOAD at $F4xx
    bcc unavailable
    jmp $ab1e
.ifdef X64U
stage_count = $fa
stage_base = $cf00            ; above the incoming resident, before it initializes
.else
stage_count = $c0
stage_base = $033c
.endif
stage_index = $100-stage_count
command: .byte "M-R",$00,$bf,stage_count
channel:
    ldx #15
    jsr $ffc6
    bcs cleanup
    ldy #stage_index
@read:
    jsr $ffcf
    cpy #stage_index+6
    bcs @store
    cmp command-stage_index,y
    bne cleanup
@store:
    sta stage_base-stage_index,y
    iny
    beq ready_stage
    ldx $90
    beq @read
cleanup:
.ifdef X64U
    .assert cleanup = $e4a4, lderror, "X64U stage calls this channel cleanup"
.endif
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
unavailable:
    rts
ready_stage:
    jmp stage_base+6
