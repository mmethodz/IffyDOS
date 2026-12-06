; Copyright Siteledger Solutions, 2026
; Stock BASIC owns the editor, tokenizer and program storage. Only complete
; direct-mode shortcut lines are translated, before BASIC tokenizes filenames.
basic_line = $0200
namebuf = $cf80             ; 80-byte direct input, outside the transfer state
.segment "PROMPTVARS"        ; above the 80-byte name, below the header spill
old_crunch: .res 2
old_keys: .res 2
old_input: .res 2
unit: .res 1
operation: .res 1
name_len: .res 1
name_start: .res 1
dir_low: .res 1
default_unit: .res 1         ; initialized by start_pair
.segment "TAPE"              ; the installer consumes these addresses just once
crunch_address: .word prompt_crunch
keys_address: .word prompt_keys
input_address: .word prompt_input
.segment "CODE"
autorun: .byte 0
editing: .byte 0
keys_off: .byte 0
key_request: .byte 0
saved_input: .byte 0
key_line: .byte 0

prompt_input:
    pha
    lda saved_input
    beq @check
    pla
    lda saved_input
    pha
    lda #0
    sta saved_input
    pla
    clc
    rts
@check:
    lda $99                 ; default input device, zero is the keyboard
    bne @pass
    ; Stock BASIC MAIN calls INLIN at $A483. Its return address identifies
    ; prompt input even immediately after RUN, when $3A still holds a line
    ; number. BASIC INPUT and machine-language CHRIN have different callers.
    txa
    pha
    tsx
    lda $0107,x             ; saved A, X, two return addresses, then MAIN
    cmp #<$a485
    bne @other_caller
    lda $0108,x
    cmp #>$a485
    bne @other_caller
    pla
    tax
    inc editing
    jsr queued_key          ; also recognize a key already waiting at READY
    pla
    jsr ordinary_input
    php
    dec editing
    pha
    lda key_request
    beq @done
    ; The editor has accepted RETURN. Supply the DOS action to BASIC
    ; before the edited line, including its first character or empty CR.
    pla
    sta saved_input
    lda key_request
    pha
    lda #0
    sta key_request
    inc key_line
@done:
    pla
    plp
    rts
@other_caller:
    pla
    tax
@pass:
    pla
ordinary_input:
    jmp (old_input)

prompt_keys:
    jsr original_keys
queued_key:
    php
    sei                     ; foreground and keyboard IRQ share the stock queue
    pha
    txa
    pha
    tya
    pha
    ldx editing
    beq @done
    lda keys_off
    ora $d4                 ; function codes are literal in quoted strings
    bne @done
    ldx $c6
    beq @done
    lda $0276,x             ; newest byte from the stock keyboard scanner
    sec
    sbc #$85
    cmp #4
    bcs @done
    tay
    bne @prefix
    cpx #9
    bcs @done
    lda #'@'
    sta $0276,x
    lda #'$'
    sta $0277,x
    lda #13
    sta $0278,x
    inc $c6
    inc $c6
    bne @done
@prefix:
    lda prefixes,y
    sta key_request
    lda #13
    sta $0276,x
@done:
    pla
    tay
    pla
    tax
    pla
    plp
    rts
original_keys:
    jmp (old_keys)

prompt_load:
    jsr load_dispatch
    php
    pha
    bcs @clear
    lda autorun
    beq @done
    lda #'R'
    sta $0277
    lda #'U'
    sta $0278
    lda #'N'
    sta $0279
    lda #13
    sta $027a
    lda #4
    sta $c6
@clear:
    lda #0
    sta autorun
@done:
    pla
    plp
    rts

prompt_crunch:
    php
    pha
    txa
    pha
    tya
    pha
    ldx #0
    stx autorun
    jsr skip_spaces
    ldy #5
@recognize:
    cmp prefixes,y
    beq @command
    dey
    bpl @recognize
@chain:
    pla
    tay
    pla
    tax
    pla
    plp
    jmp (old_crunch)
@command:
    sty operation
    lda default_unit
    sta unit
    inx
    jsr skip_spaces
    cpy #0
    bne @name
    cmp #'#'
    bne @name
    inx
    jsr parse_unit
    jcs @syntax
    lda #0
    sta $90
    lda unit
    jsr $ffb1
    lda #$6f
    jsr $ff93               ; require an addressed listener to acknowledge
    jsr $ffb7
    pha
    jsr $ffae
    pla
    and #$83
    bne @absent
    lda unit
    sta default_unit
    jmp @handled
@name:
    jsr read_name
    bcs @syntax
    ldy operation
    bne @file
    jsr dos_command
    jmp @handled
@file:
    lsr key_line            ; consume the one-shot filename request
    bcc @length
    jsr ask_filename
    bcs @syntax
    lda name_len
    beq @handled            ; empty RETURN cancels when there was no selection
    ldy operation
@length:
    lda name_len
    beq @syntax
    cmp #19                 ; 16 filename characters and optional drive prefix
    bcs @syntax
    cpy #4
    bne :+
    lda unit                ; the original IffyDOS disk backend is read-only
    cmp #8
    bne :+
    ldx #0
@protected:
    lda protected_text,x
    jsr $ffd2
    inx
    cpx #protected_end-protected_text
    bne @protected
    beq @handled
:
    cpy #3
    bne @basic
    jsr set_name
    lda #1
    ldx unit
    ldy #1
    jsr $ffba
    lda #0
    jsr $ffd5               ; absolute ML load leaves BASIC pointers alone
    bcc @handled
    tax
    jmp ($0300)             ; BASIC's public error vector resets its input loop
@basic:
    cpy #2
    bne :+
    inc autorun
:   jsr basic_file
    jmp @rewritten
@absent:
    ldx #5
    jmp ($0300)
@handled:
    lda #':'
    bne @single
@syntax:
    lsr key_line
    lda #')'                ; let BASIC report its normal SYNTAX ERROR
@single:
    sta basic_line
    lda #0
    sta basic_line+1
@rewritten:
    lda #<basic_line
    sta $7a
    lda #>basic_line
    sta $7b
    jmp @chain
prefixes: .byte '@','/',$5e,'%',$5f,$27
protected_text: .byte "26,WRITE PROTECT ON,00,00",13
protected_end:

; Always run the filename dialogue in foreground BASIC. The IRQ only
; wakes the screen editor. A directory row supplies an editable default.
ask_filename:
    ldx operation
    lda action_lo-1,x
    ldy #>basic_title
    jsr $ab1e
    lda name_len
    beq @blank
    lda #32
    jsr $ffd2
    lda #34
    jsr $ffd2
    ldx #0
@echo:
    lda namebuf,x
    jsr $ffd2
    inx
    cpx name_len
    bne @echo
    lda #34
    jsr $ffd2
    lda #<confirm_name
    ldy #>confirm_name
    bne @question
@blank:
    lda #<enter_name
    ldy #>enter_name
@question:
    jsr $ab1e
    ldx #0
@read:
    jsr ordinary_input
    cmp #13
    beq @entered
    cpx #80
    bcs @read
    sta basic_line,x
    inx
    bne @read
@entered:
    cpx #80
    bcs @return
    lda #0
    sta basic_line,x
    ldx #0
    jsr skip_spaces
    beq @use_default
    jmp read_name
@use_default:
    clc
@return:
    rts
action_lo: .lobytes basic_title,run_title,ml_title
basic_title: .byte "LOAD BASIC",0
run_title: .byte "LOAD AND RUN",0
ml_title: .byte "LOAD MACHINE CODE",0
.assert >basic_title = >ml_title, lderror, "Function key titles must share a page"
enter_name: .byte " - FILENAME? ",0
confirm_name: .byte 13,"RETURN OR NEW NAME? ",0

skip_spaces:
    lda basic_line,x
    cmp #32
    bne :+
    inx
    bne skip_spaces
:   cmp #0
    rts

parse_unit:
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcs @bad
    sta unit
    inx
    lda basic_line,x
    beq @range
    lda unit
    cmp #4
    bcs @bad
    asl
    asl
    adc unit
    asl
    sta unit
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcs @bad
    adc unit
    sta unit
    inx
    lda basic_line,x
    bne @bad
@range:
    lda unit
    cmp #8
    bcc @bad
    cmp #31
    rts
@bad:
    sec
    rts

read_name:
    stx name_start
    ldy #0
    cmp #34
    beq @quoted
    ; A directory row can retain part of the block count after the user
    ; types a prefix at column zero. Only a following quote makes it a row.
@blocks:
    cmp #'0'
    bcc @plain
    cmp #':'
    bcs @plain
    inx
    jsr skip_spaces
    cmp #34
    bne @blocks
    beq @quoted
@plain:
    ldx name_start
@bare:
    lda basic_line,x
    beq @end
    cmp #34
    beq @bad
    sta namebuf,y
    iny
    inx
    bne @bare
@quoted:
    inx
    lda basic_line,x
    beq @bad
    cmp #34
    beq @suffix
    sta namebuf,y
    iny
    bne @quoted
@suffix:
    inx
    jsr skip_spaces
    beq @end
    cmp #','
    beq @device
    cmp #'P'
    bne @bad
    lda basic_line+1,x
    cmp #'R'
    bne @bad
    lda basic_line+2,x
    cmp #'G'
    bne @bad
    lda basic_line+3,x
    beq @end
    bne @bad
@device:
    inx
    jsr skip_spaces
    jsr parse_unit
    bcs @bad
@end:
    sty name_len
    clc
    rts
@bad:
    sec
    rts
loading_message: .byte 13,"LOADING",13
loading_end:

basic_file:
    ldx #0
    lda operation
    cmp #4
    bcc @word
    ldx #5
    cmp #4
    beq @word
    ldx #10
@word:
    ldy #0
@copy:
    lda keywords_basic,x
    sta basic_line,y
    inx
    iny
    cmp #34
    bne @copy
    ldx #0
@file:
    lda namebuf,x
    sta basic_line,y
    iny
    inx
    cpx name_len
    bne @file
    lda #34
    sta basic_line,y
    lda #','
    sta basic_line+1,y
    iny
    iny
    lda unit
    ldx #'0'
@tens:
    cmp #10
    bcc @digits
    sbc #10
    inx
    bne @tens
@digits:
    cpx #'0'
    beq :+
    pha
    txa
    sta basic_line,y
    iny
    pla
:   ora #'0'
    sta basic_line,y
    iny
    lda operation
    cmp #5
    bne :+
    lda #','
    sta basic_line,y
    lda #'1'
    sta basic_line+1,y
    iny
    iny
:   lda #0
    sta basic_line,y
    rts
keywords_basic: .byte "LOAD",34,"SAVE",34,"VERIFY",34

set_name:
    lda name_len
    ldx #<namebuf
    ldy #>namebuf
    jmp $ffbd
dos_command:
    lda name_len
    cmp #1
    bne :+
    lda namebuf
    cmp #'F'
    bne :+
    lda keys_off
    eor #1
    sta keys_off
    rts
:
    jsr set_name
    ldy #15
    lda name_len
    beq @open
    lda namebuf
    cmp #'$'
    bne @open
    ldy #0
@open:
    sty operation
    lda #121
    ldx unit
    jsr $ffba
    jsr $ffc0
    bcs @return
    jsr peer_gap            ; allow the drive to finish OPEN before reversing the bus
    ldx #121
    jsr $ffc6
    bcs @channel_error
    jsr peer_status         ; CHKIN can leave a serial error in READST
    bcc @incoming
    lda #5                  ; BASIC DEVICE NOT PRESENT
@channel_error:
    pha
    jsr @close
    pla
    bne @return
@incoming:
    lda operation
    beq @directory
@status:
    jsr $ffcf
    jsr $ffd2
    jsr $ffb7
    beq @status
    bne @close
@directory:
    jsr $ffcf
    jsr $ffcf
@line:
    jsr $ffe1
    beq @close
    jsr $ffb7
    bne @close
    jsr $ffcf
    sta dir_low
    jsr $ffcf
    ora dir_low
    beq @close
    jsr $ffcf
    sta dir_low
    jsr $ffcf
    ldx dir_low
    jsr $bdcd               ; BASIC V2 LINPRT prints unsigned A:X
    lda #32
    jsr $ffd2
@text:
    jsr $ffb7
    bne @close
    jsr $ffcf
    beq @newline
    jsr $ffd2
    jmp @text
@newline:
    lda #13
    jsr $ffd2
    jmp @line
@close:
    jsr $ffcc
    lda #121
    jmp $ffc3
@return:
    tax
    jmp ($0300)
