# Every distinct run-time skeleton the CSPK2 evaluator (0x14068acc0) poses into over @FRAMES@ hits: the pose's
# skeleton (+0x38), its entry count (+0x20) and the entries' joint symbols (+0x28, 0x120 bytes apart).
python
import gdb, struct
def rd(a, n):
    return bytes(gdb.selected_inferior().read_memory(a, n))
def q(a):
    return struct.unpack('<Q', rd(a, 8))[0]
def reg(r):
    return int(gdb.parse_and_eval('$' + r)) & ((1 << 64) - 1)
seen = set()
end
break *0x14068acc0
set $n = 0
while $n < @FRAMES@
  continue
  python
sk = q(reg('rdx') + 0x38)
if sk not in seen:
    seen.add(sk)
    n = struct.unpack('<i', rd(sk + 0x20, 4))[0]; e = q(sk + 0x28)
    print('SKEL %x %d %s' % (sk, n, ' '.join('%x' % q(e + 0x120 * i) for i in range(n))))
end
  set $n = $n + 1
end
delete
detach
quit
