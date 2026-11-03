# Which gathered point and spot lights carry a shadow for the duster pass:
# per Enlighten update (0x1401e3280), each light entry that passes the
# filter with its shadow object (entry +0x10; kept when its +0x92 bit 0 is
# set and its layer byte +0x7a is not 0xff) and, per record at the duster
# test (0x1401e3fb1), the record's +0x10/+0x18 and the GPU context
# (frame +0x260). Pointers are read in gdb's Python.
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
break *0x1401e3280
break *0x1401e355e
break *0x1401e3fb1
set $n = 0
while $n < @FRAMES@
  continue
  if $pc == 0x1401e3280
    printf "UPDATE %d\n", $n
    set $n = $n + 1
  end
  if $pc == 0x1401e355e
    python
rbx = reg('rbx'); rax = reg('rax'); s = rbx + 0x50
line = 'LIGHT %x type %d I %.4f EI %.4f radius %.4f shadow %x' % (q(rbx), struct.unpack('<i', rd(s, 4))[0], f(s + 0x58), f(s + 0xb4), f(s + 0x7c), rax)
if rax:
    line += ' flags92 %02x layer7a %02x' % (rd(rax + 0x92, 1)[0], rd(rax + 0x7a, 1)[0])
print(line)
end
  end
  if $pc == 0x1401e3fb1
    python
rbx = reg('rbx'); rbp = reg('rbp')
print('RECORD light %x s10 %x s18 %x ctx %x' % (q(rbx + 8), q(rbx + 0x10), q(rbx + 0x18), q(rbp + 0x260)))
end
  end
end
delete
detach
quit
