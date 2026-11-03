# Whether the duster pass runs: per Enlighten update (0x1401e3280), each
# call of the pass (0x1401e53a0) with its per-light object (sixth argument)
# and that object's dispatch flag (+0x48), ring index (+0x44) and latest
# readback (+0x28).
python
import gdb, struct
def rd(a, n):
    return bytes(gdb.selected_inferior().read_memory(a, n))
def q(a):
    return struct.unpack('<Q', rd(a, 8))[0]
def reg(r):
    return int(gdb.parse_and_eval('$' + r)) & ((1 << 64) - 1)
end
break *0x1401e3280
break *0x1401e53a0
set $n = 0
while $n < @FRAMES@
  continue
  if $pc == 0x1401e3280
    printf "UPDATE %d\n", $n
    set $n = $n + 1
  end
  if $pc == 0x1401e53a0
    python
o = q(reg('rsp') + 0x30)
print('DUSTER obj %x flag %d ring %d readback %x' % (o, rd(o + 0x48, 1)[0], struct.unpack('<i', rd(o + 0x44, 4))[0], q(o + 0x28)))
end
  end
end
delete
detach
quit
