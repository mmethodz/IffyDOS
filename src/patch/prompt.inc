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
quoted: .res 1
listing_end: .res 1
.segment "TAPE"              ; the installer consumes these addresses just once
crunch_address: .word prompt_crunch
keys_address: .word prompt_keys
input_address: .word prompt_input
.segment "CODE"
autorun: .byte 0
editing: .byte 0
keys_off: .byte 0
commands_off: .byte 0

prompt_input:
    pha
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
    cmp #$83                ; the editor's shifted RUN/STOP token
    beq @first
    sec
    sbc #$85
    cmp #8
    bcs @done
    tay
    beq @directory
    ; A directory name starts after the block count. Put the action at
    ; column zero even if the user moved into the name or the file type.
    tya
    pha
    ldy #6
@find:
    lda ($d1),y
    and #$7f
    cmp #34
    beq @row
    dey
    cpy #3
    bne @find
    beq @insert
@row:
    lsr $cf                 ; remove a flashing cursor before changing $D3
    bcc :+
    lda $ce
    ldx $0287
    jsr $ea13
    ldx $c6
:   lda #0
    sta $d3
@insert:
    pla
    tay
@directory:
    lda key_offsets,y
    tay
    bpl @copy
@first:
    ldy #first_prg-macros
@copy:
    lda macros,y
    beq @queued
    cpx #11
    bcs @done
    sta $0276,x
    inx
    iny
    bne @copy
@queued:
    dex
    stx $c6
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
key_offsets:
    .byte dir_key-macros,basic_key-macros,run_key-macros,ml_key-macros
    .byte list_key-macros,type_key-macros,save_key-macros,scratch_key-macros
macros:
dir_key: .byte "@$:*",13,0
basic_key: .byte '/',0
run_key: .byte $5e,0
ml_key: .byte '%',0
list_key: .byte "@D",0
type_key: .byte "@T",0
save_key: .byte $5f,0
scratch_key: .byte "@ ",34,"S:",0
first_prg: .byte $5e,"*",13,0

prompt_load:
    jsr load_dispatch
    php
    pha
    bcs @clear
    lda autorun
    beq @done
    txa
    pha
    ldx #4
    stx $c6
@run:
    lda run_line-1,x
    sta $0276,x
    dex
    bne @run
    pla
    tax
@clear:
    lda #0
    sta autorun
@done:
    pla
    plp
    rts
run_line: .byte "RUN",13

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
    cmp #'S'
    beq @sys
    ldy commands_off
    bne @chain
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
; Only consume the two complete V6 SYS commands at the direct prompt.
; The underlying stock SYS58451 restores Commodore BASIC's vectors.
@sys:
    ldy #0
    sty dir_low
@match:
    cmp @sys_restore,y
    beq @next
    cpy #5
    bne @chain
    cmp #'4'
    bne @chain
    inc dir_low             ; SYS58451 leaves the keys off
@next:
    inx
    jsr skip_spaces
    iny
    cpy #8
    bne @match
    cmp #0
    bne @chain
    sta commands_off
    lda dir_low
    sta keys_off
    jmp @handled
@sys_restore: .byte "SYS58551"
@command:
    sty operation
    lda default_unit
    sta unit
    inx
    jsr skip_spaces
    cpy #0
    bne @name
    cmp #'D'
    beq @display
    cmp #'T'
    bne @device
@display:
    sta operation
    inx
    jsr skip_spaces
    cmp #':'
    bne @name
    inx
    jsr skip_spaces
    jmp @name
@device:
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
    beq @dos
    cpy #6
    bcc @file
    lda name_len
    beq @syntax
@dos:
    jsr dos_command
    jmp @handled
@file:
    lda name_len
    beq @handled            ; a prefix alone cancels
    cmp #19                 ; 16 filename characters and optional drive prefix
    bcs @syntax
    cpy #4
    bne :+
    lda unit                ; the original IffyDOS disk backend is read-only
    cmp #8
    bne :+
    lda #<protected_text
    ldy #>protected_text
    jsr $ab1e
    jmp @handled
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
protected_text: .byte "26,WRITE PROTECT ON,00,00",13,0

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
    ; Only the filename belongs to the command. Devices may also print a
    ; locked flag, a compact file type and a timestamp after the quotes.
    cmp #'P'
    beq @row
    cmp #'S'
    bne @bad
@row:
    ; Output below the listing. Otherwise a queued RUN can acquire the
    ; remaining letters of READY or another file on that screen line.
    ldx listing_end
    cpx $d6                 ; a typed row can be below an old or cleared listing
    bcc @end                ; never move output above the current command
    sty name_len
    ldy #0
    clc
    jsr $fff0
    clc
    rts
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
    jsr set_name
    lda operation
    beq @normal
    ldy #0
    cmp #'D'
    beq @channel
    ldy #2
    bne @channel
@normal:
    lda name_len
    cmp #1
    bne :+
    lda namebuf
    cmp #'Q'
    bne @function
    sta commands_off
    beq @off
@function:
    cmp #'F'
    bne :+
@off:
    sta keys_off
    rts
:
    ldy #15
    lda name_len
    beq @open
    lda namebuf
    cmp #'$'
    bne @open
    ldy #0
@open:
    sty operation
@channel:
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
@return:
    tax
    jmp ($0300)
@incoming:
    lda operation
    beq @directory
    cmp #'D'
    beq @directory
@status:
    jsr listing_key
    beq @close
    jsr $ffcf
    jsr $ffd2
    jsr $ffb7
    beq @status
    bne @close
@directory:
    jsr $ffcf
    jsr $ffcf
@line:
    jsr listing_key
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
    lda #0
    sta quoted
@text:
    jsr $ffb7
    bne @close
    jsr $ffcf
    beq @newline
    jsr list_char
    jmp @text
@newline:
    lda #13
    jsr $ffd2
    jmp @line
@close:
    lda $d6
    clc
    adc #2                  ; BASIC adds a blank line and READY
    cmp #25
    bcc :+
    lda #24
:   sta listing_end
    jsr $ffcc
    lda #121
    jmp $ffc3

; GETIN would read the selected disk channel. Let the IRQ scan the keys
; while paused, consume CTRL-S and the resume key, and leave STOP active.
listing_key:
    jsr $ffe1
    beq @done
    lda $c6
    beq @control
    lda $0277
    cmp #$13
    bne @control
    lda #0
    sta $c6
@frozen:
    jsr $ffe1
    beq @done
    lda $c6
    beq @frozen
    lda $0277               ; a STOP key can arrive before the next UDTIM
    cmp #3
    bne :+
    lda #0
    sta $c6
    rts
:   dec $c6
@control:
    lda $028d
    and #4
    bne listing_key
    lda #1
@done:
    rts

; Stream a BASIC listing without disturbing TXTTAB, variables or strings.
; Directory lines are already PETSCII. Decode tokens only for @D and only
; outside quotes, using the installed BASIC V2 keyword table.
list_char:
    ldx operation
    beq @literal
    cmp #34
    bne :+
    inc quoted
:   cmp #$80
    bcc @literal
    cmp #$cc
    bcs @literal
    pha
    lda quoted
    lsr
    pla
    bcs @literal
    and #$7f
    tax
    ldy #$ff
@find:
    dex
    bmi @print
@skip:
    iny
    lda $a09e,y
    bpl @skip
    bmi @find
@print:
    iny
    lda $a09e,y
    bmi @last
    jsr $ffd2
    jmp @print
@last:
    and #$7f
@literal:
    jmp $ffd2
