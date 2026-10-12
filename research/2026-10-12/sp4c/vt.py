"""Find the MSVC RTTI vtables of classes in S1 GameApp.exe and print their first N slots.
TypeDescriptor = '.?AV<Name>@@' string - 8; CompleteObjectLocator has the TD at +0xc;
the vtable starts one dword after a pointer to the COL.
usage: python3 -I vt.py <nslots> <ClassName> ...
Research aid (SP4c executor trace)."""
import re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
b = p.b
n = int(sys.argv[1])
for name in sys.argv[2:]:
    i = b.find(('.?AV%s@@' % name).encode() + b'\0')
    if i < 0:
        print(name, 'not found')
        continue
    td_va = p.off2va(i - 8)
    for m in re.finditer(re.escape(struct.pack('<I', td_va)), b):
        col_off = m.start() - 0xc
        sig, offs, _ = struct.unpack_from('<III', b, col_off)
        if sig != 0 or offs > 0x1000:
            continue
        col_va = p.off2va(col_off)
        for m2 in re.finditer(re.escape(struct.pack('<I', col_va)), b):
            vt_off = m2.start() + 4
            slots = struct.unpack_from('<%dI' % n, b, vt_off)
            print('%s off=%d vtable=%#x' % (name, offs, p.off2va(vt_off)))
            print('   ' + ' '.join('%d:%#x' % (k, v) for k, v in enumerate(slots)))
