"""Minecraft2.exe's engine bindings that S2's Lua calls and the port has
not bound: for each, the C body's size and calls (Lua C API names where
known) and a first classification (no-op, constant, real), and its call
sites in S2's script views and dialog flows.

usage: python3 -I bindings_scan.py <Minecraft2.exe> <s2_lua_bindings.tsv>
           <s2_engine_names.json> <s2_view dir> <flows dir> > out.tsv
Needs pefile and capstone. Output is derived from the exe and the game's
scripts: keep it under $MCSM_DATA."""
import csv, glob, json, os, re, struct, sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs

exe, tsv, names_json, views, flows = sys.argv[1:6]
pe = pefile.PE(exe, fast_load=True)
img = pe.get_memory_mapped_image()
BASE = pe.OPTIONAL_HEADER.ImageBase

API = {
    0x14095b860: 'gettop', 0x14095b880: 'settop', 0x14095b8d0: 'pushvalue',
    0x14095bf00: 'type', 0x14095bfa0: 'tonumberx', 0x14095c070: 'tointegerx',
    0x14095c140: 'tounsignedx', 0x14095c240: 'toboolean',
    0x14095c2e0: 'tolstring', 0x14095caa0: 'pushnil',
    0x14095cac0: 'pushnumber', 0x14095cae0: 'pushinteger',
    0x14095cb50: 'pushlstring', 0x14095cbc0: 'pushstring',
    0x14095cdc0: 'pushboolean', 0x14095cf70: 'getfield',
    0x14095d270: 'createtable', 0x14095d610: 'setfield',
    0x14095ef30: 'checknumber', 0x14095f030: 'checkinteger',
    0x14095f130: 'checkunsigned', 0x14095ee20: 'checklstring',
    0x14095f2d0: 'checkany', 0x14095ed00: 'argerror', 0x14095f580: 'error',
}

# Function bounds from .pdata.
pd = next(s for s in pe.sections if s.Name.startswith(b'.pdata'))
bounds = {}
for i in range(pd.Misc_VirtualSize // 12):
    b, e, _ = struct.unpack_from('<III', img, pd.VirtualAddress + 12 * i)
    if b:
        bounds[BASE + b] = BASE + e

md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
WRITABLE = [(BASE + x.VirtualAddress, BASE + x.VirtualAddress + x.Misc_VirtualSize)
            for x in pe.sections if x.Characteristics & 0x80000000]


def globals_touched(i):
    """(reads, writes) of writable globals by instruction i."""
    from capstone.x86 import X86_OP_MEM, X86_REG_RIP
    r = w = False
    for k, op in enumerate(i.operands):
        if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
            t = i.address + i.size + op.mem.disp
            if any(a <= t < b for a, b in WRITABLE):
                if k == 0 and i.mnemonic.startswith(('mov', 'add', 'sub', 'inc', 'dec', 'or', 'and')) and len(i.operands) == 2:
                    w = True
                else:
                    r = True
    return r, w


def body(addr):
    end = bounds.get(addr, addr + 0x400)
    out = []
    for ins in md.disasm(img[addr - BASE:end - BASE], addr):
        out.append(ins)
    return out


READS = {'gettop', 'settop', 'tolstring', 'toboolean', 'tonumberx',
         'tointegerx', 'type', 'checklstring', 'checknumber', 'checkany'}
PUSH = {'pushboolean', 'pushnil', 'pushnumber', 'pushinteger', 'pushstring'}


def push_value(ins, k):
    """The constant a push at ins[k] pushes, read from the instructions
    just before it (edx for booleans, xmm1 for numbers)."""
    name = API[int(ins[k].op_str, 16)]
    if name == 'pushnil':
        return 'nil'
    for i in reversed(ins[max(0, k - 4):k]):
        if name == 'pushboolean' and i.op_str.startswith('edx'):
            if i.mnemonic == 'xor':
                return 'false'
            if i.mnemonic == 'mov' and i.op_str.split(', ')[1].startswith('0x') or i.op_str.endswith(', 1'):
                return 'true' if int(i.op_str.split(', ')[1], 0) else 'false'
            if i.mnemonic == 'lea':
                return 'boolean'
        if name == 'pushnumber' and i.op_str.startswith('xmm1'):
            if i.mnemonic in ('xorps', 'pxor'):
                return '0'
            m = re.search(r'rip \+ (0x[0-9a-f]+)', i.op_str)
            if m:
                t = i.address + i.size + int(m.group(1), 16)
                return repr(struct.unpack_from('<f', img, t - BASE)[0])
    return name[4:]


def classify(addr):
    """The body's size, its kind (no-op, constant <value>, real), the
    functions it calls and how many Lua values it can return."""
    ins = body(addr)
    calls = []
    pushes = []
    reads = writes = False
    for i in ins:
        rr, ww = globals_touched(i)
        reads |= rr
        writes |= ww
    for k, i in enumerate(ins):
        if i.mnemonic in ('call', 'jmp') and i.op_str.startswith('0x'):
            t = int(i.op_str, 16)
            if not (addr <= t < bounds.get(addr, addr)):
                name = API.get(t, hex(t))
                calls.append(name)
                if name in PUSH:
                    pushes.append(push_value(ins, k))
    effective = [c for c in calls if c not in READS]
    if not effective and 'settop' not in calls:
        kind = 'returns its arguments'
    elif not effective:
        kind = 'stores an engine flag' if writes else 'no-op'
    elif all(c in PUSH for c in effective) and len(effective) == 1:
        kind = ('returns engine state ' if reads or writes else 'constant ') + pushes[0]
    else:
        kind = 'real'
    return len(ins), kind, effective


names = json.load(open(names_json))
rows = {r['name']: r for r in csv.DictReader(open(tsv), delimiter='\t')}
unbound = sorted(set(names['new_unbound']) | set(names['s1_called_unbound']))
new = set(names['new_unbound'])

sites = {n: {} for n in unbound}
call = re.compile(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\(')
for f in glob.glob(os.path.join(views, '*.lua')) + glob.glob(
        os.path.join(flows, '*.json')):
    base = os.path.basename(f)
    for m in call.finditer(open(f, encoding='latin1').read()):
        n = m.group(1)
        if n in sites:
            sites[n][base] = sites[n].get(base, 0) + 1

print('name\tgroup\tfunction\tinstructions\tkind\tcalls\tsites\tscripts')
for n in unbound:
    group = 'new' if n in new else 's1-known'
    if n not in rows:
        print(f'{n}\t{group}\t-\t-\tnot an engine function\t-\t'
              f'{sum(sites[n].values())}\t{",".join(sorted(sites[n]))}')
        continue
    a = int(rows[n]['function'], 16)
    count, kind, calls = classify(a)
    print(f'{n}\t{group}\t{hex(a)}\t{count}\t{kind}\t{",".join(calls[:12])}\t'
          f'{sum(sites[n].values())}\t{",".join(sorted(sites[n]))}')
