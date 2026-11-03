# Who reads a probe set's SH output: access watchpoints on the first probe
# set's output pointer and size (RenderEnlightenProbeSet +0x28, +0x30),
# which every reader of the SH loads (the scene's Enlighten
# object holds its probe sets as a DCArray at +0x30: count +0x48, data
# +0x50), each hit's code address, thread and a few stack words. Pointers
# are followed in gdb's Python (the CLI's casts lose 64-bit values here).
python
import gdb, struct
def q(a):
    return struct.unpack('<Q', bytes(gdb.selected_inferior().read_memory(a, 8)))[0]
end
break *0x1401e3280
set $found = 0
set $k = 0
while $found == 0 && $k < 200
  continue
  printf "UPDATE probesets %d\n", *(int*)($rcx + 0x48)
  if *(int*)($rcx + 0x48) > 0
    set $found = 1
  end
  set $k = $k + 1
end
python
rcx = int(gdb.parse_and_eval('$rcx')) & ((1 << 64) - 1)
ps = q(q(rcx + 0x50))
out = q(ps + 0x28)
n = struct.unpack('<i', bytes(gdb.selected_inferior().read_memory(ps + 0x30, 4)))[0]
print('PROBESET %x out %x count %d' % (ps, out, n))
gdb.execute('delete')
gdb.execute('awatch *(int*)0x%x' % (ps + 0x28))
gdb.execute('awatch *(int*)0x%x' % (ps + 0x30))
end
set $n = 0
while $n < @FRAMES@
  continue
  python print('HIT pc=%x' % (int(gdb.parse_and_eval('$pc')) & ((1 << 64) - 1)))
  printf "thread %d\n", $_thread
  x/8gx $rsp
  set $n = $n + 1
end
delete
detach
quit
