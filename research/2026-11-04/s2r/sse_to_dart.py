#!/usr/bin/env python3
"""sse_to_dart.py <exe> <start> <end> [<skip_from>:<skip_to> ...]: a straight-line scalar SSE
function of Minecraft2.exe (movss/movaps/mulss/addss/subss/divss/xorps on low lanes, inputs
through rcx and r8, output through rdx, spills on the stack) as Dart statements, every operation
one float32 rounding (`_f`), in the exe's operand order. Ranges after the bounds are skipped
(branches handled by hand). Needs capstone and pefile."""
import struct
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_MEM, X86_OP_REG, X86_REG_R8, X86_REG_R11, X86_REG_RAX, X86_REG_RCX, \
    X86_REG_RDX, X86_REG_RIP, X86_REG_RSP

exe = sys.argv[1]
b, e = int(sys.argv[2], 0), int(sys.argv[3], 0)
skips = [tuple(int(x, 0) for x in s.split(':')) for s in sys.argv[4:]]
pe = pefile.PE(exe, fast_load=True)
img = pe.get_memory_mapped_image()
B = pe.OPTIONAL_HEADER.ImageBase
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
reg = {}
stack = {}
n = [0]
lines = []
NEG = 'NEG'


def new(expr):
    n[0] += 1
    v = 't%d' % n[0]
    lines.append('  final %s = %s;' % (v, expr))
    return v


def mem_read(ins, op):
    m = op.mem
    if m.base == X86_REG_RIP:
        a = ins.address + ins.size + m.disp
        bits = struct.unpack('<I', img[a - B:a - B + 4])[0]
        if bits == 0x80000000:
            return NEG
        return 'f32(0x%08x)' % bits
    if m.base == X86_REG_RCX:
        return 'a[%d]' % (m.disp // 4)
    if m.base == X86_REG_R8:
        return 'b[%d]' % (m.disp // 4)
    if m.base == X86_REG_RSP:
        return stack[m.disp]
    raise SystemExit('read %x %s' % (ins.address, ins.op_str))


for ins in md.disasm(img[b - B:e - B], b):
    if any(s <= ins.address < t for s, t in skips):
        continue
    mn = ins.mnemonic
    ops = ins.operands
    if mn == 'ucomiss':
        lines.append('  // compared with zero: %s' % reg[ops[0].reg])
        continue
    if mn in ('ret', 'push', 'pop', 'lea', 'sub', 'add', 'mov', 'xor', 'jne', 'jmp', 'je'):
        if mn == 'mov' and ops[0].type == X86_OP_MEM and ops[0].mem.base == X86_REG_RDX:
            raise SystemExit('integer store to the output at %x' % ins.address)
        continue
    if mn in ('movaps', 'movups') and ops[0].type == X86_OP_MEM:
        continue  # register saves
    if mn in ('movaps', 'movups') and ops[1].type == X86_OP_MEM:
        if ops[1].mem.base in (X86_REG_RAX, X86_REG_R11) or (ops[1].mem.base == X86_REG_RSP and ops[1].mem.disp not in stack):
            continue  # restores
    d = ops[0]
    if mn == 'movss' and d.type == X86_OP_MEM:
        src = reg[ops[1].reg]
        if d.mem.base == X86_REG_RDX:
            lines.append('  out[%d] = %s;' % (d.mem.disp // 4, src))
        elif d.mem.base == X86_REG_RSP:
            stack[d.mem.disp] = src
        else:
            raise SystemExit('store %x %s' % (ins.address, ins.op_str))
        continue
    if mn in ('movss', 'movaps') and d.type == X86_OP_REG:
        s = ops[1]
        reg[d.reg] = mem_read(ins, s) if s.type == X86_OP_MEM else reg[s.reg]
        continue
    if mn == 'xorps':
        s = ops[1]
        if s.type == X86_OP_REG and s.reg == d.reg:
            reg[d.reg] = '0.0'
        elif (s.type == X86_OP_REG and reg.get(s.reg) == NEG) or (s.type == X86_OP_MEM and mem_read(ins, s) == NEG):
            reg[d.reg] = new('-%s' % reg[d.reg])
        else:
            raise SystemExit('xorps %x %s' % (ins.address, ins.op_str))
        continue
    if mn in ('mulss', 'addss', 'subss', 'divss'):
        s = ops[1]
        x = mem_read(ins, s) if s.type == X86_OP_MEM else reg[s.reg]
        sym = {'mulss': '*', 'addss': '+', 'subss': '-', 'divss': '/'}[mn]
        reg[d.reg] = new('_f(%s %s %s)' % (reg[d.reg], sym, x))
        continue
    raise SystemExit('unhandled %x %s %s' % (ins.address, mn, ins.op_str))
print('\n'.join(lines))
