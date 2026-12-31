; Copyright Siteledger Solutions, 2026
; The KERNAL reads this only once, before the first sector uses the buffer.
; Two line breaks before each line leave READY on row 5 (counting from zero).
.segment "BOOTDATA"
title: .byte 147,13,"    IFFYDOS V0.3 (C)2026 SITELEDGER",13,13," C-64 BASIC V2   ",0
.assert title = $cec0, lderror, "KERNAL title pointer must match"
.segment "CODE"
