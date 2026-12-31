accept_name:
    lda cur_sa
    cmp #15
    jeq @cmd
    lda action
    cmp #$f0
    jne @readonly
    lda rxoverflow
    jne @invalid
    lda cur_sa
    cmp #14
    bne @disk
    jsr control_open
    bcc @ret
@disk:
    lda cur_sa
    cmp #1
    beq @readonly
    lda active
    cmp #$ff
    beq @take
    cmp cur_sa
    bne @busy
@take:
    lda cur_sa
    sta active
    lda #0
    sta statusid
    sta grant
    sta cached
    ldx #0
    ldy #0
    lda rxname
    cmp #'0'
    bne @copy
    lda rxname+1
    cmp #':'
    bne @copy
    ldx #2
@copy:
    cpx rxlen
    beq @end
    lda rxname,x
    cmp #','
    beq @suffix
.ifdef STOCK_PATCH
    cpy #19
    bcs @invalid
.else
    cpy #16
    beq @invalid
.endif
    sta filename,y
    iny
    inx
    bne @copy
@suffix:
    ; Only read access. Reject write/append requests even on a data channel.
    inx
    cpx rxlen
    beq @end
    lda rxname,x
    cmp #'W'
    beq @readonly
    cmp #'A'
    beq @readonly
    jmp @suffix
@end:
    sty fname_len
.ifdef STOCK_PATCH
    cpy #17
    bcc :+
    lda filename
    cmp #'$'
    bne @invalid
:
.endif
    cpy #0
    beq @invalid
    lda #1
    sta stream
@ret:
    rts
@invalid:
    lda #4
    bne @error
@readonly:
    lda #3
    bne @error
@busy:
    lda #5
@error:
    sta statusid
    rts
@cmd:
.ifdef STOCK_PATCH
    jsr boot_command
    bcc @ret
    lda rxlen
    cmp #5
    bne @help
    ldx #4
@about:
    lda rxname,x
    cmp about_command,x
    bne @writes
    dex
    bpl @about
    lda #8
    bne @error
@help:
    cmp #1
    bne @writes
    lda rxname
    cmp #'?'
    bne @writes
    lda #7
    bne @error
@writes:
    ldx #4
@mutating:
    lda rxname
    cmp write_commands,x
    beq @readonly
    dex
    bpl @mutating
.endif
    lda rxlen
    cmp #1
    bne @invalid
    lda rxname
    cmp #'I'
    bne @invalid
    lda #0
    sta statusid
    sta head
    sta stream
    sta control_kind
    lda #$ff
    sta active
    rts
.ifdef STOCK_PATCH
write_commands: .byte "SRCNV"
about_command: .byte "ABOUT"
.endif
status_text:
    ldx statusid
    lda statuslo,x
    sta rawptr
    lda statushi,x
    sta rawptr+1
    ldy #0
@copy:
    lda (rawptr),y
    sta statusbuf,y
    cmp #13
    beq @done
    iny
    bne @copy
@done:
    rts
statuslo: .lobytes msgok,msgboot,msgnofile,msgprotect,msgsyntax,msgbusy,msgread
.ifdef STOCK_PATCH
    .lobytes msghelp,msgabout
.endif
statushi: .hibytes msgok,msgboot,msgnofile,msgprotect,msgsyntax,msgbusy,msgread
.ifdef STOCK_PATCH
    .hibytes msghelp,msgabout
msghelp: .byte "F1 DIR  F3 LOAD  F5 LOAD/RUN  F7 ML",13
msgabout: .byte "COPYRIGHT SITELEDGER SOLUTIONS, 2026",13
.endif
msgok: .byte "00,OK,00,00",13
.ifdef STOCK_PATCH
msgboot: .byte "73,IFFYDOS 1541 0.3,00,00",13
.else
msgboot: .byte "73,IFFYDOS 1541 0.2,00,00",13
.endif
msgnofile: .byte "62,FILE NOT FOUND,00,00",13
msgprotect: .byte "26,WRITE PROTECT ON,00,00",13
msgsyntax: .byte "30,SYNTAX ERROR,00,00",13
msgbusy: .byte "70,NO CHANNEL,00,00",13
msgread: .byte "20,READ ERROR,00,00",13
prepare_stream:
    lda #18
    sta track
    lda #0
    sta sector
    sta last
    sta walking
    lda #3
    sta walking+1         ; Hard upper limit for a 35-track file chain.
    jsr read_sector
    jcs disk_read_bad
    lda decoded+1
    sta dirtrack
    lda decoded+2
    sta dirsector
    lda filename
    cmp #'$'
    beq @listing
@directory:
    jsr read_directory
    jcs disk_read_bad
@entry:
    ldx dirslot
    lda decoded+3,x
    and #$87
    cmp #$82
.ifdef STOCK_PATCH
    beq @check_name
    cmp #$81                 ; @T may also open a closed SEQ on channel 2
    bne @next
    lda active
    cmp #2
.endif
    bne @next
@check_name:
    jsr match_name
    bcs @next
    ldx dirslot
    lda decoded+4,x
    sta track
    lda decoded+5,x
    sta sector
    lda #2
    sta stream
    jmp read_file_sector
@next:
    jsr adv_directory
    bcc @entry
    lda dirtrack
    bne @directory
    lda #2
    sta statusid
    sec
    rts
@listing:
.ifdef STOCK_PATCH
    ; Normalize $, $:pattern and $0:pattern before filtering each entry.
    ldx #1
    cpx fname_len
    beq @pattern
    lda filename,x
    cmp #'0'
    bne :+
    inx
:   cpx fname_len
    beq @pattern
    lda filename,x
    cmp #':'
    bne @pattern
    inx
@pattern:
    ldy #0
@character:
    cpx fname_len
    beq @pattern_done
    lda filename,x
    sta filename,y
    iny
    inx
    bne @character
@pattern_done:
    sty fname_len
.endif
    lda #0
    sta free_blocks
    sta free_blocks+1
    ldx #4
@free:
    cpx #72                ; exclude the directory track
    beq @skip_track
    lda free_blocks
    clc
    adc decoded+1,x
    sta free_blocks
    bcc @skip_track
    inc free_blocks+1
@skip_track:
    txa
    clc
    adc #4
    tax
    cpx #144
    bne @free
    lda #1
    sta basic_next
    lda #8
    sta basic_next+1
    lda #3
    sta stream
    lda #0
    sta dirstate
    sta linepos
    lda #1
    sta linebuf
    lda #8
    sta linebuf+1
    ; A nonzero BASIC link, block count and the disk title.
.ifdef STOCK_PATCH
    lda #30                  ; bytes in the header line, excluding PRG address
    jsr dir_link
    sta linebuf+2
    stx linebuf+3
    lda #0
    sta linebuf+4
    sta linebuf+5
    lda #18                  ; reverse-video header, reset by the following CR
    sta linebuf+6
    lda #34
    sta linebuf+7
    ldx #0
@title:
    lda decoded+1+$90,x
    cmp #$a0
    bne :+
    lda #32
:   sta linebuf+8,x
    inx
    cpx #16
    bne @title
    lda #34
    sta linebuf+24
    lda #32
    sta linebuf+25
    sta linebuf+28
    lda decoded+1+$a2
    sta linebuf+26
    lda decoded+1+$a3
    sta linebuf+27
    lda decoded+1+$a5
    sta linebuf+29
    lda decoded+1+$a6
    sta linebuf+30
    lda #0
    sta linebuf+31
    lda #32
.else
    lda #23
    jsr dir_link
    sta linebuf+2
    stx linebuf+3
    lda #0
    sta linebuf+4
    sta linebuf+5
    lda #34
    sta linebuf+6
    ldx #0
@title:
    lda decoded+1+$90,x
    cmp #$a0
    bne :+
    lda #32
:   sta linebuf+7,x
    inx
    cpx #16
    bne @title
    lda #34
    sta linebuf+23
    lda #0
    sta linebuf+24
    lda #25
.endif
    sta linelen
    lda #$ff
    sta dirslot
    clc
    rts
read_directory:
    jsr count_sector
    bcs disk_read_bad
    lda dirtrack
    sta track
    lda dirsector
    sta sector
    jsr read_sector
    bcs disk_read_bad
    lda decoded+1
    sta dirtrack
    lda decoded+2
    sta dirsector
    lda #0
    sta dirslot
    clc
    rts
adv_directory:
    lda dirslot
    clc
    adc #32
    sta dirslot
    rts
count_sector:
    lda walking
    bne :+
    lda walking+1
    beq @end
    dec walking+1
:   dec walking
    clc
    rts
@end:
    sec
    rts
disk_read_bad:
    lda #6
    sta statusid
    lda #0
    sta head
    sec
    rts
match_name:
    ldy #0
@cmp:
    cpy fname_len
    beq @length
    lda filename,y
    cmp #'*'
    beq @yes
    cmp #'?'
    bne @literal
    lda decoded+6,x
    cmp #$a0
    beq @no
    jmp @next
@literal:
    cmp decoded+6,x
    bne @no
@next:
    inx
    iny
    bne @cmp
@length:
    cpy #16
    beq @yes
    lda decoded+6,x
    cmp #$a0
    bne @no
@yes:
    clc
    rts
@no:
    sec
    rts
read_file_sector:
    jsr count_sector
    bcs disk_read_bad
    jsr read_sector
    bcs disk_read_bad
    lda decoded+1
    sta nexttrack
    lda decoded+2
    sta nextsector
    lda #2
    sta filepos
    lda nexttrack
    bne @full
    lda nextsector
    cmp #2
    bcc disk_read_bad
    sta fileend             ; final sector last used index
    clc
    rts
@full:
    lda #$ff
    sta fileend
    clc
    rts
next_stream_byte:
    lda stream
    cmp #3
    beq next_dir_byte
    lda filepos
    bne @have
    lda nexttrack
    beq @bad
    sta track
    lda nextsector
    sta sector
    jsr read_file_sector
    bcs @bad
@have:
    ldx filepos
    inc filepos
    lda nexttrack
    bne @byte
    cpx fileend
    bne @byte
    lda #1
    sta last
@byte:
    lda decoded+1,x
    clc
    rts
@bad:
    sec
    rts
next_dir_byte:
    ldx linepos
    cpx linelen
    jne @emit
    lda dirstate
    cmp #1
    jeq @terminal
    cmp #2
    jeq @bad
@find:
    lda dirslot
    cmp #$ff
    bne @inspect
    lda dirtrack
.ifdef STOCK_PATCH
    jeq @end
.else
    beq @end
.endif
    jsr read_directory
    jcs @bad
@inspect:
    ldx dirslot
    lda decoded+3,x
.ifndef STOCK_PATCH
    and #7
    beq @skip
.else
    jeq @skip
.endif
    sta dtype
.ifdef STOCK_PATCH
    lda fname_len
    beq @matched
    jsr match_name
    jcs @skip
    ldx dirslot
@matched:
.endif
    lda decoded+31,x
    sta linebuf+2
    lda decoded+32,x
    sta linebuf+3
.ifdef STOCK_PATCH
    ; LINPRT prints the block count and one space. Pad small counts so the
    ; opening quote stays in column four throughout a normal 1541 directory.
    ldy #4
    lda linebuf+3
    bne @quote
    lda linebuf+2
    cmp #100
    bcs @quote
    pha
    lda #32
    sta linebuf,y
    iny
    pla
    cmp #10
    bcs @quote
    lda #32
    sta linebuf,y
    iny
@quote:
    lda #34
    sta linebuf,y
    iny
    lda #16
    sta wildpos              ; remaining filename cells, including name padding
@name:
    lda decoded+6,x
    cmp #$a0
    beq @close_quote
    sta linebuf,y
    inx
    iny
    dec wildpos
    bne @name
@close_quote:
    lda #34
    sta linebuf,y
    iny
    lda #32
@padding:
    ldx wildpos
    beq @flags
    sta linebuf,y
    iny
    dec wildpos
    bne @padding
@flags:
    lda #32
    bit dtype
    bmi :+
    lda #'*'                 ; bit 7 clear denotes an unclosed file
:   sta linebuf,y
    iny
    lda dtype
    and #7
    tax
    lda typ1,x
    sta linebuf,y
    lda typ2,x
    sta linebuf+1,y
    lda typ3,x
    sta linebuf+2,y
    ; The drive's byte-ready signal can set V asynchronously. Test bit 6
    ; using the accumulator so an ordinary file never gains a spurious '<'.
    lda dtype
    and #$40
    tax
    lda #32
    cpx #0
    beq :+
    lda #'<'
:   sta linebuf+3,y
    lda #0
    sta linebuf+4,y
    tya
    clc
    adc #5
.else
    lda #34
    sta linebuf+4
    ldy #0
@name:
    lda decoded+6,x
    cmp #$a0
    beq @suffix
    sta linebuf+5,y
    inx
    iny
    cpy #16
    bne @name
@suffix:
    lda #34
    sta linebuf+5,y
    lda #32
    sta linebuf+6,y
    ldx dtype
    lda typ1,x
    sta linebuf+7,y
    lda typ2,x
    sta linebuf+8,y
    lda typ3,x
    sta linebuf+9,y
    lda #0
    sta linebuf+10,y
    tya
    clc
    adc #11
.endif
    sta linelen
    jsr dir_link
    sta linebuf
    stx linebuf+1
    jsr next_slot
    jmp @restart
@skip:
    jsr next_slot
    jmp @find
@end:
    lda #17
    sta linelen
    jsr dir_link
    sta linebuf
    stx linebuf+1
    lda free_blocks
    sta linebuf+2
    lda free_blocks+1
    sta linebuf+3
    ldx #12
@free_msg:
    lda free_msg,x
    sta linebuf+4,x
    dex
    bpl @free_msg
    inc dirstate
    jmp @restart
@terminal:
    lda #0
    sta linebuf
    sta linebuf+1
    inc dirstate
    lda #2
    sta linelen
@restart:
    ldx #0
    stx linepos
@emit:
    inc linepos
    lda dirstate
    cmp #2
    bne @out
    lda linepos
    cmp linelen
    bne @out
    inc last
@out:
    lda linebuf,x
    clc
    rts
@bad:
    sec
    rts
next_slot:
    jsr adv_directory
    bcc :+
    lda #$ff
    sta dirslot
:   rts
typ1: .byte "DSPUR???"
typ2: .byte "EERSE???"
typ3: .byte "LQGRL???"
free_msg: .byte "BLOCKS FREE.",0
dir_link:
    clc
    adc basic_next
    sta basic_next
    bcc :+
    inc basic_next+1
:   ldx basic_next+1
    rts
