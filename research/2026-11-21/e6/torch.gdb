# Fred Town's basement under Jesse's torch: per Enlighten update (0x1401e3280),
# every gathered light entry with its shadow object (entry +0x10) and that
# object's +0x92 (bit 0: the duster gate) and layer byte +0x7a, and every call
# of the duster pass (0x1401e53a0) with its per-light object's dispatch flag.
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
break *0x1401e53a0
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
line = 'LIGHT %x type %d mobility %d EI %.4f radius %.4f pos %.3f %.3f %.3f shadow %x' % (q(rbx), struct.unpack('<i', rd(s, 4))[0], struct.unpack('<i', rd(s + 4, 4))[0], f(s + 0xb4), f(s + 0x7c), f(s + 0x30), f(s + 0x34), f(s + 0x38), rax)
if rax:
    line += ' flags92 %02x layer7a %02x type50 %d moved %.4f %.4f %.4f' % (rd(rax + 0x92, 1)[0], rd(rax + 0x7a, 1)[0], struct.unpack('<i', rd(rax + 0x50, 4))[0], f(rax + 0x2c), f(rax + 0x30), f(rax + 0x34))
print(line)
end
  end
  if $pc == 0x1401e53a0
    python
o = q(reg('rsp') + 0x30)
rb = q(o + 0x28)
# The latest read-back copy, as long as Fred Town's largest system's
# (1,439 words), written to out/ by object and call for comparing offline.
k = int(gdb.convenience_variable('dk') or 0)
gdb.set_convenience_variable('dk', k + 1)
bits = -1
if rb:
    b = rd(rb, 4 * 1439)
    open('out/rb_%x_%d.bin' % (o, k), 'wb').write(b)
    bits = sum(bin(x).count('1') for x in b)
print('DUSTER call %d obj %x flag %d ring %d readback %x bits(1439 words) %d' % (k, o, rd(o + 0x48, 1)[0], struct.unpack('<i', rd(o + 0x44, 4))[0], rb, bits))
end
  end
end
delete
detach
quit
