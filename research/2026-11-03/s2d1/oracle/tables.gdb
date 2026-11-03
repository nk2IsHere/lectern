# The tables Minecraft2.exe builds at start-up, dumped from the running game (no breakpoints):
#   the feature table (0x48-byte records at 0x1410d2680) and the effect table (0xa8-byte records at
#   0x1410d3e30), both filled by 0x140127f50; the effect-parameter tables filled by 0x14045c440
#   (0x14111a960 onwards). Pointers in them point into the exe's .rdata (names).
dump binary memory @OUT@/fx_tables.bin 0x1410d2000 0x1410dc000
dump binary memory @OUT@/param_tables.bin 0x14111a000 0x141120000
detach
quit
