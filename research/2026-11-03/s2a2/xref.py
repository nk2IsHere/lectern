# Lists rip-relative lea/mov references in Minecraft2.exe's .text to given VAs.
import struct, sys
d = open(sys.argv[1], 'rb').read()
targets = {int(x, 16) for x in sys.argv[2:]}
text_ra, text_va, text_sz = 1024, 0x140001000, 12614366
t = d[text_ra:text_ra + text_sz]
for i in range(len(t) - 7):
    if t[i] in (0x48, 0x4c) and t[i + 1] in (0x8d, 0x8b) and (t[i + 2] & 0xc7) == 5:
        disp = struct.unpack_from('<i', t, i + 3)[0]
        tgt = text_va + i + 7 + disp
        if tgt in targets:
            print(hex(text_va + i), hex(tgt))
