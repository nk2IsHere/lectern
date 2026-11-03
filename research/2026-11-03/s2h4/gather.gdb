# Which EnvLights reach Enlighten's gather and why the rest drop out: at
# each Enlighten update (0x1401e3280, r8 = the scene's render data) every
# record of the scene's light list (0x270 bytes from +0x1748, count
# +0x1860) as the filter reads it: the light, its block (+0x50) type,
# Enlighten intensity (+0xb4), intensity, dimmer, radius, groups (+0xa4)
# against the scene mask (+0x1764), flags (+0xa8), the per-view byte
# (sixth argument +0x62) and the light's per-view bit at +0x134 + 8 · view
# (+4). Lights are told apart by their Enlighten intensity, which the
# session's Lua sets per light (1 + k/128); the script logs the first two
# updates that see one and ends. Each light's +0x54, +0xe8 and +0xec (the
# fields whose setters re-arm the duster pass) are logged too.
python
import gdb, struct
def rd(a, n):
    return bytes(gdb.selected_inferior().read_memory(a, n))
def q(a):
    return struct.unpack('<Q', rd(a, 8))[0]
def i32(a):
    return struct.unpack('<i', rd(a, 4))[0]
def f(a):
    return struct.unpack('<f', rd(a, 4))[0]
def reg(r):
    return int(gdb.parse_and_eval('$' + r)) & ((1 << 64) - 1)
left = [2]
def update():
    r8 = reg('r8'); rsp = reg('rsp')
    n = i32(r8 + 0x1860); base = q(r8 + 0x1748)
    recs = [base + 0x270 * i for i in range(n)]
    if not any(f(r + 0x50 + 0xb4) > 1.001 for r in recs):
        return
    view = i32(r8 + 4)
    pv = rd(q(rsp + 0x30) + 0x62, 1)[0]
    print('UPDATE lights %d mask %x view %d perview %d' % (n, i32(r8 + 0x1764), view, pv))
    for r in recs:
        light = q(r); s = r + 0x50
        bit = rd(light + 0x134 + 8 * view, 1)[0] if light else -1
        extra = ' l54 %d le8 %.4f lec %.4f' % (i32(light + 0x54), f(light + 0xe8), f(light + 0xec)) if light else ''
        print('ENTRY light %x type %d EI %.4f I %.4f dimmer %.4f radius %.4f groups %x flags %x bit134 %x%s' % (
            light, i32(s), f(s + 0xb4), f(s + 0x58), f(s + 0x5c), f(s + 0x7c), i32(s + 0xa4), i32(s + 0xa8), bit, extra))
    left[0] -= 1
end
break *0x1401e3280
set $left = 2
while $left > 0
  continue
  python update(); gdb.execute('set $left = %d' % left[0])
end
delete
detach
quit
