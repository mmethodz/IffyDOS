; IEC uses open collectors. CIA2 output bits assert low when set.
.macro bus_set mask
    lda bus
    ora #mask
    sta bus
    sta IEC
.endmacro
.macro bus_clear mask
    lda bus
    and #($ff-mask)
    sta bus
    sta IEC
.endmacro
.macro wait_phase mask, high, bad
    .local loop, done
    ldy #0
    ldx #32
loop:
    lda IEC
    and #mask
    .if high
        bne done
    .else
        beq done
    .endif
    dey
    bne loop
    dex
    bne loop
    jmp bad
done:
.endmacro

; A stock drive can perform a seek and directory search while holding a line.
.macro wait_device mask, high
    .local loop, done
    lda #8
    sta work+$dc
    ldy #0
    ldx #0
loop:
    lda IEC
    and #mask
    .if high
        bne done
    .else
        beq done
    .endif
    dey
    bne loop
    dex
    bne loop
    dec work+$dc
    bne loop
    jmp iec_fault
done:
.endmacro

bus_idle:
    bus_clear $38
    lda #0
    sta queued
    rts
iec_fault:
    jsr bus_idle
    lda status
    ora #$80
    sta status
    sec
    rts
delay_22:
    ldx #4
delay_22_more:
    dex
    bne delay_22_more
    rts
delay_70:
    ldx #13
delay_70_more:
    dex
    bne delay_70_more
    rts
settle_attention:
    ldy #12
@hold:
    jsr delay_70
    dey
    bne @hold
    rts
; A caller can have IRQs masked already. Restore that state on each exit.
.macro critical_call target
    php
    sei
    jsr target
    plp
    lda status
    and #$83
    beq :+
    sec
    rts
:   clc
    rts
.endmacro
listen:
    and #31
    sta listenunit
    ora #$20
    bne address
talk:
    and #31
    sta talkunit
    ora #$40
address:
    sta serialbyte
    lda #0
    sta status
    sta queued
    critical_call attention
attention:
    bus_clear $20
    bus_set $18
    wait_phase $80,0,iec_fault
    jsr settle_attention
    lda serialbyte
    jmp send_byte
second:
    pha
    lda status
    bmi second_failed
    pla
    sta serialbyte
    critical_call second_impl
second_failed:
    pla
    sec
    rts
second_impl:
    lda serialbyte
    jsr send_byte
    bcs second_impl_ret
    bus_clear $08
    jsr delay_70
    clc
second_impl_ret:
    rts
tksa:
    sta serialbyte
    lda status
    bpl :+
    sec
    rts
:
    critical_call turn_impl
; separate failure return to avoid modifying any command state
turn_impl:
    lda serialbyte
    jsr send_byte
    bcs turn_impl_ret
    bus_set $20
    bus_clear $18
    wait_device $40,0
    clc
turn_impl_ret:
    rts
; CIOUT queues the trailing byte so UNLSN can mark it with EOI.
ciout:
    pha
    lda queued
    beq ciout_first
    lda #0
    sta eoi
    php
    sei
    lda qbyte
    jsr send_byte
    plp
    lda status
    bmi ciout_error
ciout_first:
    pla
    sta qbyte
    lda #1
    sta queued
    clc
    rts
ciout_error:
    pla
    sec
    rts
unlisten:
    critical_call unlisten_impl
unlisten_impl:
    lda queued
    beq unlisten_impl_cmd
    sta eoi
    lda qbyte
    jsr send_byte
    bcs unlisten_impl_ret
unlisten_impl_cmd:
    lda #0
    sta eoi
    sta queued
    lda #$3f
    jsr termination
unlisten_impl_ret:
    rts
untalk:
    critical_call untalk_impl
untalk_impl:
    lda #$5f
termination:
    sta serialbyte
    jsr attention
    php
    jsr bus_idle
    jsr settle_attention
    plp
    rts
send_byte:
    sta serialbyte
    bus_clear $30
    wait_device $80,1
    lda eoi
    beq send_byte_bits
    lda #0
    sta eoi
    wait_phase $80,0,iec_fault
    wait_phase $80,1,iec_fault
send_byte_bits:
    bus_set $10
    lda #8
    sta bitcount
send_byte_bit:
    jsr delay_22
    lsr serialbyte
    bcs send_byte_one
    bus_set $20
    jmp send_byte_valid
send_byte_one:
    bus_clear $20
send_byte_valid:
    jsr delay_22
    bus_clear $10
    jsr delay_70
    bus_set $10
    dec bitcount
    bne send_byte_bit
    bus_clear $20
    wait_phase $80,0,iec_fault
    clc
    rts
acptr:
    php
    sei
    jsr receive_wire
    sta lastbyte
    plp
    lda status
    and #$83
    bne acptr_bad
    lda lastbyte
    clc
    rts
acptr_bad:
    lda #0
    sec
    rts
receive_wire:
    ; The drive can seek between bytes. Use a longer, still bounded wait.
    ldy #0
    ldx #0
    lda #8
    sta bitcount
receive_wire_ready:
    bit IEC
    bvs receive_wire_clock_high
    dey
    bne receive_wire_ready
    dex
    bne receive_wire_ready
    dec bitcount
    bne receive_wire_ready
    jmp iec_fault
receive_wire_clock_high:
    bus_clear $20
    ldx #26
receive_wire_eoitime:
    bit IEC
    bvc receive_wire_first
    dex
    bne receive_wire_eoitime
    bus_set $20
    jsr delay_70
    bus_clear $20
    lda status
    ora #$40
    sta status
    wait_phase $40,0,iec_fault
receive_wire_first:
    lda #8
    sta bitcount
receive_wire_bit:
    wait_phase $40,1,iec_fault
    lda IEC
    asl
    ror serialbyte
    wait_phase $40,0,iec_fault
    dec bitcount
    bne receive_wire_bit
    bus_set $20
    lda serialbyte
    clc
    rts
