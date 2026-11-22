# Each CSPK2 evaluation (0x14068acc0) of the clip whose time scale is @SCALE@: its caller, the mirror flag,
# the pose's skeleton bone count and the per-bone weights the caller passes (5th argument), for @FRAMES@ hits.
python
import gdb, struct
def rd(a, n):
    return bytes(gdb.selected_inferior().read_memory(a, n))
def q(a):
    return struct.unpack('<Q', rd(a, 8))[0]
def f(a):
    return struct.unpack('<f', rd(a, 4))[0]
def reg(r):
    return int(gdb.parse_and_eval('$' + r)) & ((1 << 64) - 1)
end
break *0x14068acc0
set $n = 0
while $n < @FRAMES@
  continue
  python
rcx = reg('rcx'); blob = q(rcx + 0x18)
if abs(f(blob + 0x48) - @SCALE@) < 0.01:
    sp = reg('rsp'); w = q(sp + 0x28); r8 = reg('r8'); rdx = reg('rdx')
    ws = ' '.join('%d:%.3f' % (i, f(w + 4 * i)) for i in range(53)) if w else 'none'
    print('HIT ret %x value %x flags44 %x pose %x weights %s' % (q(sp), rcx, struct.unpack('<I', rd(r8 + 0x44, 4))[0], rdx, ws))
    print('  bt', ' '.join('%x' % q(sp + 8 * i) for i in range(0, 40) if 0x140001000 <= q(sp + 8 * i) < 0x140d00000))
    sk = q(rdx + 0x38); n = struct.unpack('<i', rd(sk + 0x20, 4))[0]; e = q(sk + 0x28)
    syms = [q(e + 0x120 * i) for i in range(n)]
    print('  skeleton %x entries %d wrist_R at %s wrist_L at %s elbow_R at %s' % (sk, n,
        syms.index(0x35f49fbb806ff800) if 0x35f49fbb806ff800 in syms else None,
        syms.index(0x0d7d8e5c519d25a8) if 0x0d7d8e5c519d25a8 in syms else None,
        syms.index(0xe6ce74948c2c505a) if 0xe6ce74948c2c505a in syms else None))
    print('  syms', ' '.join('%x' % x for x in syms))
    gdb.set_convenience_variable('n', int(gdb.convenience_variable('n')) + 1)
end
end
delete
detach
quit
