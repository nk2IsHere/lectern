# Probe-lit meshes' probe lookups: after the draw has located the mesh's
# sample point (0x14036c9b7: rdi = the RenderObject_Mesh, rsi = its probe
# lookup), the point in the probe mesh's frame (mesh +0x35c) and the
# lookup's tetrahedron (+0x50), weights (+0x40), corners (+0x54) and count
# (+0x64); then at the interpolation job's scheduling (0x14036cc32, rbx =
# the job) the first time, the probe set's SH output to @OUT@/probe_sh.bin.
python
import gdb, struct
inf = gdb.selected_inferior()
def q(a):
    return struct.unpack('<Q', bytes(inf.read_memory(a, 8)))[0]
def reg(r):
    return int(gdb.parse_and_eval('$' + r)) & ((1 << 64) - 1)
hits = [0]
def hit():
    if reg('pc') == 0x14036cc32:
        if hits[0] == 0:
            ps = q(reg('rbx'))
            out = q(ps + 0x28)
            size = struct.unpack('<i', bytes(inf.read_memory(ps + 0x30, 4)))[0]
            open('@OUT@/probe_sh.bin', 'wb').write(bytes(inf.read_memory(out, size)))
            print('PROBESH %d bytes' % size)
            hits[0] = 1
        return
    rdi, rsi = reg('rdi'), reg('rsi')
    pb = bytes(inf.read_memory(rdi + 0x35c, 12)).hex()
    t = struct.unpack('<i', bytes(inf.read_memory(rsi + 0x50, 4)))[0]
    wb = bytes(inf.read_memory(rsi + 0x40, 16)).hex()
    idx = struct.unpack('<4I', bytes(inf.read_memory(rsi + 0x54, 16)))
    n = struct.unpack('<i', bytes(inf.read_memory(rsi + 0x64, 4)))[0]
    print('LOOKUP mesh=%x point=%s tetra=%d weights=%s idx=%s n=%d' % (rdi, pb, t, wb, ','.join(str(i) for i in idx), n))
end
break *0x14036c9b7
break *0x14036cc32
set $n = 0
while $n < @FRAMES@
  continue
  python hit()
  set $n = $n + 1
end
delete
detach
quit
