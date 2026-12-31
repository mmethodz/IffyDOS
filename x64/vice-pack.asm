// VICE expanded drive. The writer prepends this bank to the local stock DOS.
.const formatId = 2
.const stageBase = $033c
.const stageSize = $c0
.var layout = LoadBinary("vice.bin")
.import source "packer.asm"
