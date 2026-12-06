; Original DOS console. Also assembled as an optional SYS utility using only
; public KERNAL entry points, so the same commands can run under stock BASIC.
sh_index = shellwork
sh_number = shellwork+1
sh_device = shellwork+3
sh_mode = shellwork+4
sh_start = shellwork+5
sh_length = shellwork+6
sh_lastend = shellwork+7
sh_have = shellwork+9
sh_dirpos = shellwork+10
sh_decimal = shellwork+11
sh_default = shellwork+14
.macro say msg
    ldx #<msg
    ldy #>msg
    jsr say_string
.endmacro
shell:
    lda #8
    sta sh_device
    sta sh_default
    lda #0
    sta sh_have
    say greeting
.ifndef WEDGE
    lda top
    sec
    sbc bottom
    sta sh_number
    lda top+1
    sbc bottom+1
    sta sh_number+1
    lda sh_number
    bne :+
    dec sh_number+1
:   dec sh_number
    jsr print_number
    say free_msg
.endif
shell_next:
    lda sh_default
    sta sh_device
    say ready
    lda #0
    sta linecnt
@input:
    jsr $ffe4
    beq @input
    cmp #3
    beq shell_next
    cmp #133
    bne :+
    ldx linecnt
    bne @input
    lda #13
    jsr $ffd2
    ldx #0
    stx lines
    jmp shell_dir
:   cmp #134
    bne :+
    ldx linecnt
    bne @input
    lda #'/'
    bne @add
:
    cmp #$0d
    beq @line
    cmp #20
    bne @add
    ldx linecnt
    beq @input
    dec linecnt
    jsr $ffd2
    jmp @input
@add:
    cmp #32
    bcc @input
    ldx linecnt
    cpx #79
    bcs @input
    sta lines,x
    inc linecnt
    jsr $ffd2
    jmp @input
@line:
    jsr $ffd2
    ldx linecnt
    lda #0
    sta lines,x
    sta sh_index
    ldx #0
    jsr sh_spaces
    beq shell_next
    lda lines,x
    cmp #'@'
    jeq at_command
    cmp #'/'
    jeq short_file
    cmp #'%'
    jeq short_file
    cmp #'!'
    bne :+
    inx
:   stx sh_index
    ldy #0
@match:
    ldx sh_index
    lda keywords,y
    beq shell_syntax
@letter:
    lda keywords,y
    beq @dispatch
    cmp lines,x
    bne @skip
    iny
    inx
    jmp @letter
@skip:
    lda keywords,y
    iny
    cmp #0
    bne @skip
    iny
    iny
    jmp @match
@dispatch:
    iny
    lda keywords+1,y
    pha
    lda keywords,y
    pha
    jsr sh_spaces
    rts
shell_syntax:
    say syntax_msg
    jmp shell_next
at_command:
    inx
    lda lines,x
    jeq shell_status
    cmp #'$'
    bne @device
    inx
    jmp shell_dir
@device:
    cmp #'#'
    bne @dos
    inx
    jsr sh_parse_unit
    jcs shell_syntax
    lda lines,x
    jne shell_syntax
    lda #0
    sta $90
    lda sh_device
    jsr $ffb1
    jsr $ffb7
    bmi @absent
    jsr $ffae
    lda sh_device
    sta sh_default
    jmp shell_next
@absent:
    say absent_msg
    jmp shell_next
@dos:
    jsr short_name
    jcs shell_syntax
    jsr sh_named
    lda #15
    sta sh_mode
    jmp shell_channel
short_file:
    lda lines,x
    cmp #'%'
    beq @absolute
    lda #0
    beq @mode
@absolute:
    lda #1
@mode:
    sta sh_secondary
    lda #0
    sta sh_mode
    inx
    jsr short_name
    jcs shell_syntax
    jmp shell_named_file
short_name:
    lda lines,x
    cmp #34
    bne @bare
    jsr sh_quote
    bcs @ret
    lda lines,x
    beq @ok
    cmp #','
    bne @bad
    inx
    jsr sh_parse_unit
    bcs @ret
    lda lines,x
    bne @bad
@ok:
    clc
@ret:
    rts
@bare:
    stx sh_start
@scan:
    lda lines,x
    beq @end
    inx
    bne @scan
@end:
    txa
    sec
    sbc sh_start
    sta sh_length
    bne @ok
@bad:
    sec
    rts
keywords:
    .asciiz "LOAD"
    .word shell_load-1
    .asciiz "VERIFY"
    .word shell_verify-1
    .asciiz "SAVE"
    .word shell_save-1
    .asciiz "DIR"
    .word shell_dir-1
    .asciiz "STATUS"
    .word shell_status-1
    .asciiz "DOS"
    .word shell_command-1
    .asciiz "SYS"
    .word shell_sys-1
    .asciiz "PRINT"
    .word shell_print-1
.ifndef WEDGE
    .asciiz "VISIBLE"
    .word shell_visible-1
.endif
    .asciiz "PAIR"
    .word shell_pair-1
    .asciiz "OFF"
    .word shell_off-1
    .asciiz "HELP"
    .word shell_help-1
    .asciiz "ABOUT"
    .word shell_about-1
.ifdef WEDGE
    .asciiz "EXIT"
    .word shell_exit-1
.endif
    .byte 0
sh_spaces:
    lda lines,x
    cmp #32
    bne @done
    inx
    bne sh_spaces
@done:
    cmp #0
    rts
say_string:
    lda $c3
    pha
    lda $c4
    pha
    stx $c3
    sty $c4
    ldy #0
@out:
    lda ($c3),y
    beq @end
    jsr $ffd2
    iny
    bne @out
@end:
    pla
    sta $c4
    pla
    sta $c3
    rts
shell_help:
    say helptext
    jmp shell_next
shell_about:
    say abouttext
    jmp shell_next
shell_print:
    jsr sh_quote
    jcs shell_syntax
    ldx sh_start
    ldy sh_length
@loop:
    cpy #0
    beq @end
    lda lines,x
    jsr $ffd2
    inx
    dey
    bne @loop
@end:
    jmp shell_next
sh_quote:
    lda lines,x
    cmp #34
    bne @bad
    inx
    stx sh_start
@scan:
    lda lines,x
    beq @bad
    cmp #34
    beq @ok
    inx
    bne @scan
@ok:
    txa
    sec
    sbc sh_start
    sta sh_length
    inx
    clc
    rts
@bad:
    sec
    rts
sh_parse_unit:
    jsr sh_spaces
    beq @ok
    jsr sh_integer
    bcs @bad
    lda sh_number+1
    bne @bad
    lda sh_number
    cmp #4
    bcc @bad
    cmp #31
    bcs @bad
    sta sh_device
@ok:
    clc
    rts
@bad:
    sec
    rts
sh_integer:
    lda #0
    sta sh_number
    sta sh_number+1
    lda lines,x
    cmp #'0'
    bcc @bad
    cmp #('9'+1)
    bcs @bad
@digit:
    and #$0f
    pha
    lda sh_number
    sta sh_decimal
    lda sh_number+1
    sta sh_decimal+1
    .repeat 2
        asl sh_number
        rol sh_number+1
        bcs @overflow
    .endrepeat
    clc
    lda sh_decimal
    adc sh_number
    sta sh_number
    lda sh_decimal+1
    adc sh_number+1
    bcs @overflow
    sta sh_number+1
    asl sh_number
    rol sh_number+1
    bcs @overflow
    pla
    adc sh_number
    sta sh_number
    bcc :+
    inc sh_number+1
    beq @bad
:   inx
    lda lines,x
    cmp #'0'
    bcc @done
    cmp #('9'+1)
    bcc @digit
@done:
    clc
    rts
@overflow:
    pla
@bad:
    sec
    rts
shell_sys:
    jsr sh_integer
    jcs shell_syntax
    lda lines,x
    jne shell_syntax
    jsr @exec
    jmp shell_next
@exec:
    jmp (sh_number)
shell_load:
    lda #0
    beq shell_file
shell_verify:
    lda #1
    bne shell_file
shell_save:
    lda #2
shell_file:
    sta sh_mode
    jsr sh_quote
    jcs shell_syntax
    lda #0
    sta sh_secondary
    lda lines,x
    beq shell_named_file
    cmp #','
    jne shell_syntax
    inx
    jsr sh_parse_unit
    jcs shell_syntax
    lda lines,x
    beq shell_named_file
    cmp #','
    jne shell_syntax
    inx
    jsr sh_integer
    jcs shell_syntax
    lda sh_number+1
    jne shell_syntax
    lda sh_number
    sta sh_secondary
    lda lines,x
    jne shell_syntax
shell_named_file:
    jsr sh_named
    lda #1
    ldx sh_device
    ldy sh_secondary
    jsr $ffba
    lda sh_mode
    cmp #2
    beq @save
    ldx #1
    ldy #8
    jsr $ffd5
    bcs shell_error
    stx sh_lastend
    sty sh_lastend+1
    lda sh_mode
    bne @ok
    lda sh_secondary
    bne @absolute
    lda #1
    sta sh_have
    bne @ok
@absolute:
    lda #0
    sta sh_have
@ok:
    say oktext
    jmp shell_next
@save:
    lda sh_have
    jeq shell_syntax
    lda $c1
    pha
    lda $c2
    pha
    lda #1
    sta $c1
    lda #8
    sta $c2
    lda #$c1
    ldx sh_lastend
    ldy sh_lastend+1
    jsr $ffd8
    pla
    sta $c2
    pla
    sta $c1
    bcs shell_error
    ; A completed IEC write can still report WRITE PROTECT or FILE EXISTS
    ; on the drive. Present that result to the user on an explicit SAVE.
    jmp shell_read_status
shell_error:
    say diskerror
    jmp shell_next
sh_secondary = shellwork+13
sh_named:
    lda #<lines
    clc
    adc sh_start
    tax
    lda #>lines
    adc #0
    tay
    lda sh_length
    jmp $ffbd
shell_dir:
    jsr sh_parse_unit
    jcs shell_syntax
    lda #1
    ldx #<dirfile
    ldy #>dirfile
    jsr $ffbd
    lda #0
    sta sh_mode
    beq shell_channel
shell_status:
    jsr sh_parse_unit
    jcs shell_syntax
shell_read_status:
    lda #0
    tax
    tay
    jsr $ffbd
    lda #15
    sta sh_mode
    bne shell_channel
shell_command:
    jsr sh_parse_unit
    jcs shell_syntax
    lda lines,x
    cmp #','
    jne shell_syntax
    inx
    jsr sh_quote
    jcs shell_syntax
    jsr sh_named
    lda #15
    sta sh_mode
shell_channel:
    lda #12
    ldx sh_device
    ldy sh_mode
    jsr $ffba
    jsr $ffc0
    jcs shell_error
    ldx #12
    jsr $ffc6
    bcs @close_error
    lda sh_mode
    beq @dir
@status:
    jsr $ffcf
    bcs @close_error
    jsr $ffd2
    jsr $ffb7
    beq @status
    cmp #$40
    beq @done
    bne @close_error
@dir:
    ; Discard PRG start, then parse BASIC directory records. The link value is
    ; a nonzero marker. Consume its bytes without following it into RAM.
    jsr sh_read
    bcs @close_error
    jsr sh_read
    bcs @close_error
@record:
    jsr sh_read
    bcs @close_error
    sta sh_dirpos
    jsr sh_read
    bcs @close_error
    ora sh_dirpos
    beq @done
    jsr sh_read
    bcs @close_error
    sta sh_number
    jsr sh_read
    bcs @close_error
    sta sh_number+1
    jsr print_number
    lda #32
    jsr $ffd2
@text:
    jsr sh_read
    bcs @close_error
    cmp #0
    beq @next
    jsr $ffd2
    jmp @text
@next:
    lda #13
    jsr $ffd2
    jmp @record
@close_error:
    jsr sh_close
    jmp shell_error
@done:
    jsr sh_close
    jmp shell_next
sh_read:
    jsr $ffb7
    bne @bad
    jmp $ffcf
@bad:
    sec
    rts
sh_close:
    jsr $ffcc
    lda #12
    jmp $ffc3
print_number:
    ldx #0
    stx sh_dirpos
@place:
    ldy #'0'
@sub:
    lda sh_number
    sec
    sbc positions_lo,x
    pha
    lda sh_number+1
    sbc positions_hi,x
    bcc @smaller
    sta sh_number+1
    pla
    sta sh_number
    iny
    bne @sub
@smaller:
    pla
    cpy #'0'
    bne @print
    cpx #4
    beq @print
    lda sh_dirpos
    beq @next
@print:
    inc sh_dirpos
    tya
    jsr $ffd2
@next:
    inx
    cpx #5
    bne @place
    rts
positions_lo: .lobytes 10000,1000,100,10,1
positions_hi: .hibytes 10000,1000,100,10,1
.ifndef WEDGE
shell_visible:
    lda #1
    bne shell_pair_mode
.endif
shell_pair:
.ifndef WEDGE
    lda #0
shell_pair_mode:
    sta visible_requested
.endif
    jsr sh_parse_unit
    jcs shell_syntax
    ldx sh_device
    jsr pair_unit
    bcs @no
    say paired_msg
    jmp shell_next
@no:
    say ordinary_msg
    jmp shell_next
shell_off:
.ifdef WEDGE
    jsr uninstall_hook
.endif
    lda #0
    sta peer_unit
    say ordinary_msg
    jmp shell_next
.ifdef WEDGE
shell_exit:
    rts
.endif
dirfile: .byte "$"
.ifdef WEDGE
greeting: .byte 13,"IFFYDOS 0.2  -  HELP FOR COMMANDS",13,0
.else
greeting: .byte 13,"         **** IFFYDOS 0.2 ****",13,13," 64K RAM SYSTEM  ",0
free_msg: .byte " BYTES FREE",13,13," HELP FOR COMMANDS",13,0
.endif
ready: .byte 13,"READY.",13,0
diskerror: .byte "?DISK ERROR",13,0
syntax_msg: .byte "?SYNTAX",13,0
oktext: .byte "OK",13,0
.ifdef WEDGE
helptext: .byte "LOAD  VERIFY  SAVE  SYS  PRINT  ABOUT",13,"!DIR  !STATUS  !DOS  !PAIR  !OFF",13
.else
helptext: .byte "LOAD VERIFY SAVE SYS PRINT ABOUT",13,"!DIR !STATUS !DOS !PAIR !VISIBLE !OFF",13
.endif
    .byte "@$  @  @#8  /FILENAME  %FILENAME",13,0
abouttext: .byte "COPYRIGHT SITELEDGER SOLUTIONS, 2026",13,"NO JIFFYDOS ROM WAS DISASSEMBLED.",13,"WRITTEN FROM SCRATCH.",13,"PUBLICLY AVAILABLE DOCUMENTATION",13,"WAS THE SOLE TECHNICAL REFERENCE.",13,0
absent_msg: .byte "?DEVICE NOT PRESENT",13,0
paired_msg: .byte "IFFYDOS PEER",13,0
ordinary_msg: .byte "STANDARD IEC",13,0
