; Copyright Siteledger Solutions, 2026
; Assemble at execution addresses. Build the packing target to export.
RESIDENT_CRC = 0
; Stage one runs in the 192-byte cassette buffer after drive identification.
; Stock DOS supplies the C64 receiver through its ordinary M-R command.
; Cold startup keeps the stock BASIC free-memory text. This short entry
; fetches only the original expansion bootstrap through the stock command channel.

; Stock DOS bootstrap
.org $033c
    .byte $4d, $2d, $52, 0, 191, 192  ; .byte "M-R", 0, 191, 192
    jsr boot_finish
    lda $98  ; do not change drive mode with open logical files
    beq boot_anon_1
    rts
boot_anon_1:
    lda $0331  ; a LOAD hook already owns this RAM window
    cmp #$c0
    bcc boot_anon_2
    cmp #$d0
    bcs boot_anon_2
    rts
boot_anon_2:
    lda #$ff
    sta boot_crc
    sta boot_crc+1
boot_next:
    lda #6
    ldx #<boot_read_command
    ldy #>boot_read_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcs boot_done
    ldx #15
    jsr $ffc6
    bcs boot_finish
    ldy #0
boot_read:
    jsr $ffcf
boot_destination:
    sta $c000,y
    eor boot_crc+1
    sta boot_crc+1
    ldx #8
boot_bitloop:
    asl boot_crc
    rol boot_crc+1
    bcc boot_anon_3
    lda boot_crc
    eor #$21
    sta boot_crc
    lda boot_crc+1
    eor #$10
    sta boot_crc+1
boot_anon_3:
    dex
    bne boot_bitloop
    iny
    cpy #32
    beq boot_advance
    lda $90
    beq boot_read
    bne boot_finish
boot_advance:
    jsr boot_finish
    lda boot_destination+1
    clc
    adc #32
    sta boot_destination+1
    sta boot_read_command+3
    bcc boot_next
    inc boot_read_command+4
    inc boot_destination+2
    lda boot_destination+2
    cmp #$cf
    bne boot_next
    lda boot_crc
boot_crc_low:
    cmp #<RESIDENT_CRC
    bne boot_done
    lda boot_crc+1
boot_crc_high:
    cmp #>RESIDENT_CRC
    bne boot_done
    jmp $c000
boot_finish:
    jsr $ffcc
    lda #15
    jmp $ffc3
boot_done:
    rts
boot_read_command:
    .byte $4d, $2d, $52, 0, 176, 32  ; .byte "M-R", 0, 176, 32
boot_crc:
    .word 0
    .fill $03fc-*, $00

; 1541-II firmware
.include "drive.asm"
drive_closing_channel:
    lda drive_cur_sa
    cmp #15
    bne drive_anon_97
    ldx #0
    stx drive_boot_length  ; discard any unfinished command-channel reply
drive_anon_97:
    rts

drive_boot_command:
    lda #0
    sta drive_boot_length
    lda drive_rxname
    cmp #$4d
    bne drive_boot_command_local_other
    lda drive_rxname+1
    cmp #$2d
    bne drive_boot_command_local_other
    lda drive_rxlen
    cmp #5
    bne drive_boot_command_local_read
    lda drive_rxname+2
    cmp #$45
    bne drive_boot_command_local_other
    lda drive_rxname+3
    bne drive_boot_command_local_other
    lda drive_rxname+4
    cmp #$80
    beq drive_boot_command_local_restart
drive_boot_command_local_other:
    sec
    rts
drive_boot_command_local_restart:
    jmp drive_reset  ; the sole entry is our own drive cold start
drive_boot_command_local_read:
    cmp #6
    bne drive_boot_command_local_other
    lda drive_rxname+2
    cmp #$52
    bne drive_boot_command_local_other
    lda drive_rxname+4
    cmp #$bf
    beq drive_boot_command_local_stage
    bcs drive_boot_command_local_other
    cmp #$b0
    bcc drive_boot_command_local_other
    lda drive_rxname+3
    and #31
    bne drive_boot_command_local_other
    lda #32  ; aligned receiver chunks in $B000..$BEFF
    bne drive_boot_command_local_length
drive_boot_command_local_stage:
    lda drive_rxname+3
    bne drive_boot_command_local_other
    lda #$c0  ; the 192-byte stage at $BF00
drive_boot_command_local_length:
    cmp drive_rxname+5
    bne drive_boot_command_local_other
    sta drive_boot_length
    lda drive_rxname+3
    sta drive_boot_pointer
    lda drive_rxname+4
    sta drive_boot_pointer+1
    clc
    rts

drive_talk_boot_rom:
    ldy drive_replypos
    iny
    cpy drive_boot_length
    bne drive_anon_98
    inc drive_last
drive_anon_98:
    dey
    lda (drive_boot_pointer),y
    jsr drive_transmit
    inc drive_replypos
    lda drive_last
    beq drive_talk_boot_rom
    lda #0
    sta drive_boot_length
    jmp drive_talk_finished
    .word drive_reset,drive_reset,drive_reset
    .fill $b000-*, $ff
.org $cffa
    .word boot_crc_low+1, boot_crc_high+1

; KERNAL cold start
.org $e429
; Replace only the initial title call. BASIC still validates memory,
; computes the free count, executes NEW and enters its own READY loop.
    jsr kernal_activate
    jsr kernal_header
    nop
    .fill $e430-*, $00

; KERNAL title
.org $e473
kernal_header:
    lda #$c0
    ldy #$ce  ; resident title at $CEC0, valid until first LOAD
    cpy $0331  ; a failed activation leaves stock LOAD at $F4xx
    bcc kernal_unavailable
    jmp $ab1e
kernal_stage_count = $c0
kernal_stage_base = $033c
kernal_stage_index = $100-kernal_stage_count
kernal_command:
    .byte $4d, $2d, $52, 0, 191, 192  ; .byte "M-R", 0, 191, 192
kernal_channel:
    ldx #15
    jsr $ffc6
    bcs kernal_cleanup
    ldy #kernal_stage_index
kernal_channel_local_read:
    jsr $ffcf
    cpy #kernal_stage_index+6
    bcs kernal_channel_local_store
    cmp kernal_command-kernal_stage_index,y
    bne kernal_cleanup
kernal_channel_local_store:
    sta kernal_stage_base-kernal_stage_index,y
    iny
    beq kernal_ready_stage
    ldx $90
    beq kernal_channel_local_read
kernal_cleanup:
    jsr $ffcc
    lda #15
    jmp $ffc3
    .fill $e4ac-*, $00

; KERNAL activation
.org $e4b7
kernal_activate:
    lda #6
    ldx #<kernal_command
    ldy #>kernal_command
    jsr $ffbd
    lda #15
    ldx #8
    tay
    jsr $ffba
    jsr $ffc0
    bcc kernal_channel
kernal_unavailable:
    rts
kernal_ready_stage:
    jmp kernal_stage_base+6
    .fill $e4d3-*, $00
