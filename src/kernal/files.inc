; Owned logical files carry their own secondary address and device number.
find_lfn:
    ldx #9
@look:
    cmp chlfns,x
    beq @found
    dex
    bpl @look
    sec
    rts
@found:
    clc
    rts
fileopen:
    lda unit
    cmp #4
    bcc @unsupported
    lda lfn
    cmp #$ff
    beq @invalid
    jsr find_lfn
    bcc @busy
    lda #$ff
    jsr find_lfn
    bcs @full
    stx channel
    jsr open_wire
    bcs io_fail
    ldx channel
    lda lfn
    sta chlfns,x
    lda unit
    sta chunits,x
    lda sa
    sta chsas,x
    clc
    rts
@busy:
    lda #2
    sec
    rts
@full:
    lda #1
    sec
    rts
@invalid:
    lda #3
    sec
    rts
@unsupported:
    jmp unsupported
io_fail:
    lda #5
    sec
    rts
open_wire:
    lda unit
    jsr listen
    bcs @ret
    lda sa
    and #15
    ora #$f0
    jsr second
    bcs @ret
    lda #0
    sta lastidx
@char:
    ldy lastidx
    cpy namlen
    beq @close
    lda (name),y
    jsr ciout
    bcs @ret
    inc lastidx
    bne @char
@close:
    jmp unlisten
@ret:
    rts
lastidx = work+$c5
fileclose:
    jsr find_lfn
    bcc :+
    clc
    rts
:   jsr select_lfn
    lda #$ff
    sta chlfns,x
close_wire:
    lda unit
    jsr listen
    bcs @err
    lda sa
    and #15
    ora #$e0
    jsr second
    bcs @err
    jmp unlisten
@err:
    jmp io_fail
@ok:
    clc
    rts
select_lfn:
    lda chunits,x
    sta unit
    lda chsas,x
    sta sa
    rts
chkin:
    txa
    jsr find_lfn
    bcs missing_lfn
    jsr select_lfn
    jsr start_read
    jcs io_fail
    lda unit
    sta inputdev
    clc
    rts
chkout:
    txa
    jsr find_lfn
    bcs missing_lfn
    jsr select_lfn
    jsr start_write
    jcs io_fail
    lda unit
    sta outputdev
    clc
    rts
missing_lfn:
    lda #3
    sec
    rts
start_read:
    lda unit
    jsr talk
    bcs @ret
    lda sa
    and #15
    ora #$60
    jmp tksa
@ret:
    rts
start_write:
    lda unit
    jsr listen
    bcs @ret
    lda sa
    and #15
    ora #$60
    jmp second
@ret:
    rts
clrchn:
    lda inputdev
    beq @output
    jsr untalk
@output:
    lda outputdev
    cmp #3
    beq @done
    jsr unlisten
@done:
    lda #0
    sta inputdev
    lda #3
    sta outputdev
    clc
    rts
clall:
    jsr clrchn
    ldx #9
@loop:
    stx closeidx
    lda chlfns,x
    cmp #$ff
    beq @next
    jsr fileclose
@next:
    ldx closeidx
    dex
    bpl @loop
    rts
closeidx = work+$c6
fileload:
    sta verifying
    stx savedx
    sty savedy
    lda sa
    sta addrmode
    lda #0
    sta sa
    jsr preserve_ptr
    lda namlen
    jeq @noname
    lda unit
    cmp #4
    jcc @bad
    jsr open_wire
    jcs @bad
    jsr start_read
    jcs @close_bad
    jsr acptr
    jcs @end_bad
    sta ptr
    lda status
    and #$40
    jne @end_bad
    jsr acptr
    jcs @end_bad
    sta ptr+1
    lda addrmode
    bne @header
    lda savedx
    sta ptr
    lda savedy
    sta ptr+1
@header:
    lda status
    and #$40
    bne @finish
@next:
    jsr acptr
    bcs @end_bad
    ldy #0
    ldx verifying
    bne @verify
    ; A load into the live firmware workspace or banked I/O cannot be safe.
    ldx ptr+1
    cpx #$ce
    beq @end_bad
    cpx #$cf
    beq @end_bad
    cpx #$d0
    bcc @write
    cpx #$e0
    bcc @end_bad
@write:
    sta (ptr),y
    jmp @advance
@verify:
    ldx ptr+1
    cpx #$a0
    bcc @visible
    cpx #$c0
    bcs @visible
    ; Read the application's RAM beneath BASIC for an ordinary VERIFY.
    sta outchar
    php
    sei
    ldx $01
    txa
    and #$fe
    sta $01
    lda (ptr),y
    stx $01
    plp
    cmp outchar
    jmp @compared
@visible:
    cmp (ptr),y
@compared:
    bne @different
@advance:
    inc ptr
    bne @header
    inc ptr+1
    bne @header
    jmp @end_bad
@different:
    lda #$10
    sta ioerror
    bne @cleanup
@end_bad:
    lda #$02
    sta ioerror
@cleanup:
    jsr untalk
@close_bad:
    jsr close_wire
@bad:
    lda ioerror
    bne @st
    lda #$80
@st:
    sta status
    lda #4
    bne @error
@noname:
    lda #8
@error:
    pha
    jsr restore_ptr
    pla
    sec
    rts
@finish:
    jsr untalk
    bcs @close_bad
    jsr close_wire
    bcs @bad
    lda #$40
    sta status
    jsr file_result
    clc
    rts
preserve_ptr:
    ldx #3
@save:
    lda ptr,x
    sta ptrsave,x
    dex
    bpl @save
    lda #0
    sta ioerror
    rts
restore_ptr:
    ldx #3
@save:
    lda ptrsave,x
    sta ptr,x
    dex
    bpl @save
    lda addrmode
    sta sa
    rts
file_result:
    lda ptr
    pha
    lda ptr+1
    pha
    jsr restore_ptr
    pla
    tay
    pla
    tax
    rts
ptrsave = work+$c7
filesave:
    sta addrmode_tmp
    stx savedx
    sty savedy
    lda sa
    sta addrmode
    jsr preserve_ptr
    ldx addrmode_tmp
    lda $00,x
    pha
    inx
    lda $00,x
    sta ptr+1
    pla
    sta ptr
    lda namlen
    beq @noname
    lda unit
    cmp #4
    bcc @bad
    lda #1
    sta sa
    jsr open_wire
    bcs @bad
    jsr start_write
    bcs @close
    lda ptr
    jsr ciout
    bcs @close
    lda ptr+1
    jsr ciout
    bcs @close
@next:
    lda ptr+1
    cmp savedy
    bcc @byte
    bne @done
    lda ptr
    cmp savedx
    bcs @done
@byte:
    ldy #0
    lda (ptr),y
    jsr ciout
    bcs @close
    inc ptr
    bne @next
    inc ptr+1
    jmp @next
@done:
    jsr unlisten
    bcs @close
    jsr close_wire
    bcs @bad
    jsr file_result
    clc
    rts
@close:
    jsr close_wire
@bad:
    jsr restore_ptr
    lda #5
    sec
    rts
@noname:
    jsr restore_ptr
    lda #8
    sec
    rts
addrmode_tmp = work+$cb
