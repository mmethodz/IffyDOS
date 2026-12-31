// X64U and compatible mirrored 16 KiB drive maps.
.const formatId = 1
.const stageBase = $cf00
.const stageSize = $fa
.var layout = LoadBinary("payload.bin")
.import source "packer.asm"
