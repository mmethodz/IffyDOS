; Build a one-track map from actual GCR block links. The planner assigns
; logical file ordinals; capture then takes the next useful physical sector.
link_track = $50                  ; one byte per legal sector, up to 21
link_sector = $65
ordinals = $7a
batch_track = $8f
batch_sector = $90
batch_left = $91
ordinal_next = $92
ordinal_now = $93
piece = $94
sector_bytes = $95
scan_left = $96
scan_budget = $97
observed = $98
track_count = $99
scan_data = $04e8
scan_plain = $04f0
burst_start:
    lda #0
    sta batch_left
    sta ordinal_now
    sta piece
    lda #1
    sta ordinal_next
    lda nexttrack
    sta batch_track
    lda nextsector
    sta batch_sector
burst_length:
    lda decoded+1
    beq @tail
    lda #254
    bne @save
@tail:
    lda decoded+2
    cmp #2
    bcc burst_bad
    sec
    sbc #1
@save:
    sta sector_bytes
    lda grant_command
    cmp #'G'
    bne @ready
    ldx #31
@legacy:
    .repeat 8,I
        lda decoded+3+32*I,x
        sta legacy_data+32*I,x
    .endrepeat
    dex
    bpl @legacy
@ready:
    clc
    rts
burst_bad:
    sec
    rts

burst_next_sector:
    lda #0
    sta piece
    lda batch_left
    bne select_sector
    lda batch_track
    beq burst_bad
    sta track
    cmp #36
    bcs burst_bad
    jsr seek
    bcs burst_bad
    ldx track
    lda sectors_per_track-1,x
    sta track_count
    jsr index_track
    bcs burst_bad
@chain:
    ldx batch_sector
    cpx track_count
    bcs burst_bad
    lda ordinals,x
    cmp #$ff
    bne burst_bad               ; repeated link within this track
    lda link_track,x
    cmp #$ff
    bne @known
    ; An unreadable unrelated block may leave the map incomplete. Resolve
    ; only a missing link that the actual file chain needs.
    stx sector
    jsr read_sector
    jcs burst_bad
    ldx sector
    lda decoded+1
    sta link_track,x
    lda decoded+2
    sta link_sector,x
@known:
    lda ordinal_next
    cmp #$ff
    beq burst_bad               ; exceeds the addressable LOAD span
    sta ordinals,x
    inc ordinal_next
    inc batch_left
    lda link_sector,x
    sta batch_sector
    lda link_track,x
    sta batch_track
    cmp track
    beq @chain
select_sector:
    node 1
    lda #92
    sta scan_budget
@find:
    node 1
    jsr capture_header
    bcs @again
    jsr sector_from_header
    bcs @again
    ldx observed
    lda ordinals,x
    cmp #$ff
    beq @again
    jsr capture_data
    bcs @again
    jsr decode_header
    bcs @again
    lda header+3
    cmp track
    bne @again
    lda header+2
    cmp observed
    bne @again
    jsr read_sector_body
    bcs @again
    ldx observed
    lda decoded+1
    cmp link_track,x
    jne burst_bad
    lda decoded+2
    cmp link_sector,x
    jne burst_bad
    lda ordinals,x
    sta ordinal_now
    lda #$ff
    sta ordinals,x
    dec batch_left
    jmp burst_length
@again:
    dec scan_budget
    bne @find
    sec
    rts

; The third decoded header byte straddles the third and fourth raw bytes.
sector_from_header:
    lda rawheader+3
    asl
    lda rawheader+2
    rol
    and #31
    tax
    lda gcr_inverse,x
    asl
    asl
    asl
    asl
    sta observed
    lda rawheader+3
    lsr
    lsr
    and #31
    tax
    lda gcr_inverse,x
    ora observed
    sta observed
    cmp track_count
    rts

index_track:
    ldx #20
    lda #$ff
index_clear:
    sta link_track,x
    sta ordinals,x
    dex
    bpl index_clear
    lda track_count
    sta scan_left
    lda #92
    sta scan_budget
index_header:
    node 7
    jsr capture_header
    bcs index_again
    ; Keep the data prefix before spending time validating the header.
    jsr next_sync
    bcs index_again
    ldx #0
index_prefix:
    rawbyte
    sta scan_data,x
    inx
    cpx #5
    bne index_prefix
    jsr decode_header
    bcs index_again
    lda header+3
    cmp track
    bne index_again
    ldx header+2
    cpx track_count
    bcs index_again
    lda link_track,x
    cmp #$ff
    bne index_again
    lda #<scan_data
    sta rawptr
    lda #>scan_data
    sta rawptr+1
    lda #<scan_plain
    sta destptr
    lda #>scan_plain
    sta destptr+1
    lda #1
    sta remain
    jsr decode
    bcs index_again
    lda scan_plain
    cmp #7
    bne index_again
    ldx header+2
    lda scan_plain+1
    sta link_track,x
    lda scan_plain+2
    sta link_sector,x
    dec scan_left
    beq index_done
index_again:
    dec scan_budget
    bne index_header
index_done:
    clc
    rts
