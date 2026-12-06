; IffyDOS host. All implementation addresses are chosen by this linker.
.setcpu "6502"
.include "branches.inc"
status = $90
namlen = $b7
lfn = $b8
sa = $b9
unit = $ba
name = $bb
ptr = $c1
endptr = $c3
screenptr = $d1
column = $d3
row = $d6
keycount = $c6
keyboard = $0277
jiffy = $a0
; Published editor and channel workspace.
ink = $0286
inputdev = $99
outputdev = $9a
; Firmware-owned RAM above BASIC. $CE00-$CFFF is reserved while this ROM runs.
work = $cf00
lines = $0200
matrix = work+$80
held = work+$88
modifier = work+$89
keyindex = work+$8a
qbyte = work+$8b
queued = work+$8c
serialbyte = work+$8d
bus = work+$8e
bitcount = work+$8f
addrmode = work+$90
verifying = work+$91
savedx = work+$92
savedy = work+$93
lastbyte = work+$94
eoi = work+$95
ioerror = work+$96
channel = work+$97
savedunit = work+$98
savedsa = work+$99
chunits = work+$a0
chsas = work+$aa
chlfns = work+$b4
bottom = $0281
top = $0283
outchar = work+$be
listenunit = work+$bf
talkunit = work+$c0
opened = work+$c1
linecnt = work+$c2
msgflag = $9d
tmo = $0285
CIA = $dc00
IEC = $dd00
.segment "CODE"
reset:
    sei
    cld
    ldx #$ff
    txs
    lda #$37
    sta $01
    lda #$2f
    sta $00
    ldx #4
@cart:
    lda $8004,x
    cmp cartridge_id,x
    bne @init
    dex
    bpl @cart
    jmp ($8000)
@init:
    jsr ram_init
    jsr io_init
    jsr restore
    jsr console_init
    cli
    lda $a001
    cmp #$a0
    bcc @dos
    cmp #$c0
    bcs @dos
    jmp ($a000)             ; independent BASIC with a self-contained cold entry
@dos:
    jmp shell
cartridge_id: .byte $c3,$c2,$cd,$38,$30

ram_init:
    lda #0
    tax
@zero:
    sta work,x
    inx
    bne @zero
    sta keycount
    sta jiffy
    sta jiffy+1
    sta jiffy+2
    sta bottom
    sta top
    lda #8
    sta bottom+1
    lda #0
    sta peer_unit
    sta pair_serial
    lda #$a0
    sta top+1
    lda #$ff
    sta held
    ldx #9
@files:
    sta chlfns,x
    dex
    bpl @files
    lda #0
    sta status
    sta inputdev
    lda #3
    sta outputdev
    rts
io_init:
    lda #$7f
    sta CIA+13
    sta IEC+13
    lda CIA+13
    lda IEC+13
    lda #0
    sta CIA+3
    sta $d01a
    lda #$ff
    sta CIA+2
    sta CIA
    lda IEC
    and #$c4
    ora #3
    sta bus
    sta IEC
    lda #$3f
    sta IEC+2
    lda #0
    sta CIA+14
    lda #$25
    sta CIA+4
    lda #$40
    sta CIA+5
    lda #$81
    sta CIA+13
    lda #$11
    sta CIA+14
    rts
restore:
    ldx #31
@next:
    lda defaults,x
    sta $0314,x
    dex
    bpl @next
    rts
vector:
    stx ptr
    sty ptr+1
    ldy #31
    bcs @get
@set:
    lda (ptr),y
    sta $0314,y
    dey
    bpl @set
    rts
@get:
    lda $0314,y
    sta (ptr),y
    dey
    bpl @get
    rts
defaults:
    .word irq_default, brk_default, nmi_default
    .word fileopen, fileclose, chkin, chkout, clrchn, chrin, chrout
    .word stop, getin, clall, unsupported, load_dispatch, filesave
nmi:
    jmp ($0318)
nmi_default:
    pha
    lda IEC+13
    pla
    rti
irq:
    pha
    txa
    pha
    tya
    pha
    tsx
    lda $0104,x
    and #$10
    bne @break
    jmp ($0314)
@break:
    jmp ($0316)
irq_default:
    lda CIA+13
    and #1
    beq brk_default
    jsr time_tick
    jsr scan_keys
brk_default:
    pla
    tay
    pla
    tax
    pla
    rti
time_tick:
    inc jiffy+2
    bne @ok
    inc jiffy+1
    bne @ok
    inc jiffy
@ok:
    lda jiffy
    cmp #$4f
    bne @ret
    lda jiffy+1
    cmp #$1a
    bne @ret
    lda jiffy+2
    cmp #0
    bne @ret
    sta jiffy
    sta jiffy+1
@ret:
    rts
time_set:
    php
    sei
    sta jiffy+2
    stx jiffy+1
    sty jiffy
    plp
    rts
time_get:
    php
    sei
    lda jiffy+2
    ldx jiffy+1
    ldy jiffy
    plp
    rts
mem_top:
    bcs @get
    stx top
    sty top+1
@get:
    ldx top
    ldy top+1
    rts
mem_bottom:
    bcs @get
    stx bottom
    sty bottom+1
@get:
    ldx bottom
    ldy bottom+1
    rts
set_msg:
    sta msgflag
    rts
set_tmo:
    sta tmo
    rts
set_lfs:
    sta lfn
    stx unit
    sty sa
    rts
set_nam:
    sta namlen
    stx name
    sty name+1
    rts
read_st:
    lda status
    rts
screen_size:
    ldx #40
    ldy #25
    rts
iobase:
    ldx #0
    ldy #$dc
    rts
unsupported:
    lda #$05
    sec
    rts
.include "console.inc"
.include "iec.inc"
.include "files.inc"
shellwork = work+$d0
peerwork = $ce00
.include "shell.inc"
.include "peer.inc"
.include "keyboard.inc"

.segment "JUMPS"
    jmp console_init
    jmp io_init
    jmp ram_init
    jmp restore
    jmp vector
    jmp set_msg
    jmp second
    jmp tksa
    jmp mem_top
    jmp mem_bottom
    jmp scan_keys
    jmp set_tmo
    jmp acptr
    jmp ciout
    jmp untalk
    jmp unlisten
    jmp listen
    jmp talk
    jmp read_st
    jmp set_lfs
    jmp set_nam
    jmp ($031a)
    jmp ($031c)
    jmp ($031e)
    jmp ($0320)
    jmp ($0322)
    jmp ($0324)
    jmp ($0326)
    jmp ($0330)
    jmp ($0332)
    jmp time_set
    jmp time_get
    jmp ($0328)
    jmp ($032a)
    jmp ($032c)
    jmp time_tick
    jmp screen_size
    jmp plot
    jmp iobase
.segment "VECTORS"
    .word nmi,reset,irq
