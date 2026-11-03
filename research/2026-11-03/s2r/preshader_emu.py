#!/usr/bin/env python3
"""preshader_emu.py <slice dir> <cases.json> [random programs]: runs Minecraft2.exe's material
pre-shader interpreter (0x1409406e0) in unicorn on every pre-shader program of a slice
(materials/*.json and the meshes/*.glb material extras) and on random programs that use every
opcode, with plain and random inputs, and writes the cases the Dart port is checked against
(packages/mcsm_look/test/s2/preshader_test.dart).

It stands in for the interpreter's caller 0x1407b9240: one state (input pointer, a 64-entry stack
of four floats, the count) for all of a material's programs, the result vec4 zeroed before each
program, then the result's first 1-4 floats (by value type, table 0x1410e6d28) written to
parameter buffer 0 when flag bit 1 is set, else buffer 1, at the scalar offset when it is >= 0.

The UCRT calls (sinf ... modff) are answered by this script and recorded per case, so the check
tests the interpreter's own steps and argument order; mcsm_math's UCRT is checked against the
exe on its own (formats/s2/lua.md). Default MXCSR (no FTZ/DAZ), as the render thread runs.

Run with `python3 -P` (dis.py beside it would shadow the standard library's dis).
Needs: unicorn, pefile, numpy. The exe is $MCSM_S2_EXE or s2/Minecraft2.exe in the nearest
parent directory that has one (gitignored; never commit it or its data).
"""
import base64
import glob
import json
import math
import os
import random
import struct
import sys

import numpy as np
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE, UC_HOOK_MEM_UNMAPPED
from unicorn.x86_const import (UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8,
                               UC_X86_REG_R9, UC_X86_REG_RSP, UC_X86_REG_RIP, UC_X86_REG_MXCSR,
                               UC_X86_REG_XMM0, UC_X86_REG_XMM1)

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
INTERP = 0x1409406e0
UCRT = {0x140b43c90: 'sin', 0x140b43790: 'cos', 0x140b4f9d0: 'tan', 0x140b524f8: 'asin',
        0x140b4b76c: 'acos', 0x140b55c48: 'atan', 0x140b50044: 'atan2', 0x140b50f90: 'pow',
        0x140b55b9c: 'modf'}
COOKIE = 0x140b30900
HEAP, STACK, STOP = 0x200000000, 0x7fe000000000, 0x7fc000000000
WIDTH = {0: 1, 1: 2, 2: 3, 3: 4, 4: 4}


def _find_exe():
    d = REPO
    while True:
        p = os.path.join(d, 's2', 'Minecraft2.exe')
        if os.path.exists(p) or os.path.dirname(d) == d:
            return p
        d = os.path.dirname(d)


def fbits(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def bitsf(b):
    return struct.unpack('<f', struct.pack('<I', b))[0]


def f32(x):
    with np.errstate(all='ignore'):
        return float(np.float32(x))


def _math(name, a, b):
    """A float32 answer for a UCRT call (any consistent value will do: it is recorded)."""
    with np.errstate(all='ignore'):
        x, y = np.float64(a), np.float64(b)
        r = {'sin': np.sin, 'cos': np.cos, 'tan': np.tan, 'asin': np.arcsin, 'acos': np.arccos,
             'atan': np.arctan}.get(name)
        if r is not None:
            return f32(r(x))
        if name == 'atan2':
            return f32(np.arctan2(x, y))
        if name == 'pow':
            return f32(np.power(x, y))
        frac, whole = np.modf(x)
        return f32(frac), f32(whole)


class Emu:
    def __init__(self, exe):
        pe = pefile.PE(exe, fast_load=True)
        base = pe.OPTIONAL_HEADER.ImageBase
        img = pe.get_memory_mapped_image()
        size = (max(s.VirtualAddress + max(s.Misc_VirtualSize, s.SizeOfRawData) for s in pe.sections)
                + 0xfff) & ~0xfff
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_64)
        mu.mem_map(base, size)
        mu.mem_write(base, bytes(img[:size]))
        mu.mem_map(HEAP, 0x1000000)
        mu.mem_map(STACK, 0x100000)
        mu.mem_map(STOP, 0x1000)
        for a in list(UCRT) + [COOKIE]:
            mu.hook_add(UC_HOOK_CODE, self._on_hook, begin=a, end=a)
        mu.hook_add(UC_HOOK_CODE, lambda m, *_: m.emu_stop(), begin=STOP, end=STOP + 0x10)
        mu.hook_add(UC_HOOK_MEM_UNMAPPED, self._unmapped)
        self.calls = {}
        self.state = HEAP           # [0] inputs*, +8 stack[64] of vec4, +0x408 count
        self.out = HEAP + 0x1000
        self.time = HEAP + 0x1100
        self.inputs = HEAP + 0x2000
        self.code = HEAP + 0x10000

    def _unmapped(self, mu, access, addr, size, value, _):
        raise RuntimeError('unmapped access 0x%x at 0x%x' % (addr, mu.reg_read(UC_X86_REG_RIP)))

    def _xmm(self, reg):
        return self.mu.reg_read(reg) & 0xffffffff

    def _on_hook(self, mu, addr, size, _):
        name = UCRT.get(addr)
        if name is not None:
            a = self._xmm(UC_X86_REG_XMM0)
            b = self._xmm(UC_X86_REG_XMM1) if name in ('atan2', 'pow') else 0
            r = _math(name, bitsf(a), bitsf(b))
            if name == 'modf':
                r, whole = r
                mu.mem_write(mu.reg_read(UC_X86_REG_RDX), struct.pack('<f', whole))
            rb = fbits(r)
            self.calls[(name, a, b)] = rb
            mu.reg_write(UC_X86_REG_XMM0, rb)
        rsp = mu.reg_read(UC_X86_REG_RSP)
        mu.reg_write(UC_X86_REG_RSP, rsp + 8)
        mu.reg_write(UC_X86_REG_RIP, struct.unpack('<Q', mu.mem_read(rsp, 8))[0])

    def run(self, code, shaders, inputs, time, buffers):
        """The caller's loop over one material's programs; returns the buffers it wrote."""
        mu = self.mu
        self.calls = {}
        mu.mem_write(self.state, struct.pack('<Q', self.inputs) + b'\0' * 0x408)
        mu.mem_write(self.inputs, b'\0' * 0x800)
        mu.mem_write(self.inputs, struct.pack('<%dI' % len(inputs), *inputs))
        mu.mem_write(self.time, struct.pack('<I', time))
        mu.mem_write(self.code, bytes(code) + b'\x01' * 32)
        bufs = [list(b) for b in buffers]
        for vt, flags, off, so in shaders:
            mu.mem_write(self.out, b'\0' * 16)
            rsp = STACK + 0x80000
            mu.mem_write(rsp, struct.pack('<Q', STOP))
            for reg, v in ((UC_X86_REG_RSP, rsp), (UC_X86_REG_RCX, self.out),
                           (UC_X86_REG_RDX, self.state), (UC_X86_REG_R8, self.time),
                           (UC_X86_REG_R9, self.code + off), (UC_X86_REG_MXCSR, 0x1f80)):
                mu.reg_write(reg, v)
            mu.emu_start(INTERP, STOP, count=200000)
            if mu.reg_read(UC_X86_REG_RIP) != STOP:
                raise RuntimeError('did not return')
            if so >= 0:
                k = 0 if (flags >> 1) & 1 else 1
                res = struct.unpack('<4I', mu.mem_read(self.out, 16))
                for c in range(WIDTH.get(vt, 4)):
                    if so + c < len(bufs[k]):
                        bufs[k][so + c] = res[c]
        return bufs, [[n, a, b, r] for (n, a, b), r in sorted(self.calls.items())]


def _compiled(o):
    if isinstance(o, dict):
        if o.get('mPreShaders'):
            yield o
        for v in o.values():
            yield from _compiled(v)
    elif isinstance(o, list):
        for v in o:
            yield from _compiled(v)


def slice_programs(slice_dir):
    """Each distinct (code, pre-shaders, input size) of the slice's compiled materials."""
    seen, elided = {}, set()
    docs = [(f, json.load(open(f))) for f in sorted(glob.glob(slice_dir + '/materials/*.json'))]
    for f in sorted(glob.glob(slice_dir + '/meshes/*.glb')):
        b = open(f, 'rb').read()
        n = struct.unpack_from('<I', b, 12)[0]
        docs.append((f, [m.get('extras') for m in json.loads(b[20:20 + n]).get('materials', [])]))
    for f, doc in docs:
        for c in _compiled(doc):
            data = c['mPreShaderBuffer']['$extra']['data']
            if '$base64' not in data:
                elided.add(os.path.basename(f))     # the glbs carry the size only
                continue
            code = base64.b64decode(data['$base64'])
            sh = tuple((p['mValueType'], p['mFlags'], p['mPreShaderOffset'], p['mScalarParameterOffset'])
                       for p in c['mPreShaders'])
            key = (code, sh, c.get('mPreShaderParameterBufferScalarSize', 0))
            seen.setdefault(key, os.path.basename(f))
    if elided:
        print('%d files carry pre-shader buffers by size only (skipped)' % len(elided))
    return seen


SPECIAL = [0.0, -0.0, 1.0, -1.0, 0.5, 2.0, 1e-6, 1e-7, 1e-40, -1e-40, 3.4e38, -3.4e38,
           float('inf'), float('-inf'), float('nan'), 2147483648.0, -2147483648.0, 2147483520.0,
           -2.5, 2.5, 1e10, -1e10]


def rand_float(rng, wild=True):
    p = rng.random()
    if wild and p < 0.15:
        return rng.choice(SPECIAL)
    if p < 0.5:
        return rng.uniform(-2, 2)
    if p < 0.7:
        return float(rng.randint(-8, 8)) + rng.choice([0, 0.5, 0.25])
    if wild and p < 0.8:
        return bitsf(rng.getrandbits(32))
    return rng.uniform(-100, 100)


PUSH = [0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x23]
UNARY = list(range(0x0a, 0x14)) + [0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22] + list(range(0x24, 0x2e))
BINARY = list(range(0x14, 0x1b)) + [0x1c, 0x2e, 0x2f, 0x30, 0x31, 0x32]
TERNARY = [0x1b, 0x33]
QUATERNARY = [0x34, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b]
ENDS = [0x01, 0x35, 0x3c, 0xff]


def rand_program(rng, n_inputs, length):
    out, depth = bytearray(), 0
    for _ in range(length):
        kinds = ['push'] if depth == 0 else ['push', 'u', 'u'] + (['b', 'b'] if depth >= 2 else []) + \
            (['t'] if depth >= 3 else []) + (['q'] if depth >= 4 else [])
        if depth > 12:
            kinds = [k for k in kinds if k != 'push']
        k = rng.choice(kinds)
        if rng.random() < 0.03:
            out.append(0x00)
        if k == 'push':
            op = rng.choice(PUSH)
            out.append(op)
            if op <= 0x05:
                for _ in range(1 if op == 2 else op - 1):
                    out += struct.pack('<f', rand_float(rng))
            elif op != 0x23:
                out.append(rng.randrange(n_inputs - 3))
            depth += 1
        elif k == 'u':
            op = rng.choice(UNARY)
            out.append(op)
            if op == 0x1d:
                out += bytes(rng.randrange(8) for _ in range(4))
            elif op == 0x22:
                out += bytes([rng.randrange(n_inputs - 3), rng.randrange(n_inputs - 3)])
        else:
            op = rng.choice({'b': BINARY, 't': TERNARY, 'q': QUATERNARY}[k])
            out.append(op)
            depth -= {'b': 1, 't': 2, 'q': 3}[k]
    out.append(rng.choice(ENDS))
    return bytes(out)


ARGS = {0x02: 4, 0x03: 8, 0x04: 12, 0x05: 16, 0x06: 1, 0x07: 1, 0x08: 1, 0x09: 1, 0x1d: 4, 0x22: 2}


def opcodes(code, offsets):
    """The opcodes each program runs (byte code has no branches), its end included."""
    ops = set()
    for pc in offsets:
        while pc < len(code):
            op = code[pc]
            ops.add(op)
            if op in (0x01, 0x35) or op > 0x3b:
                break
            pc += 1 + ARGS.get(op, 0)
    return ops


def plain_inputs(rng, n):
    """Values a material's inputs take: colours and factors in [0, 1], small scales, a few
    negatives (the slice's parameter values are not resolved by name yet)."""
    return [fbits(f32(rng.choice([0.0, 1.0, 0.5, rng.random(), rng.uniform(0, 4), -rng.random()])))
            for _ in range(n)]


def main():
    slice_dir, out_path = sys.argv[1], sys.argv[2]
    n_rand = int(sys.argv[3]) if len(sys.argv) > 3 else 400
    rng = random.Random(20261103)
    emu = Emu(os.environ.get('MCSM_S2_EXE') or _find_exe())
    cases, ops_seen = [], {}
    progs = slice_programs(slice_dir)

    def add(name, code, shaders, n_in, inputs, time):
        nb = [max([so + WIDTH.get(vt, 4) for vt, fl, off, so in shaders
                   if so >= 0 and ((fl >> 1) & 1) == 1 - k] + [1]) for k in (0, 1)]
        init = [[fbits(12345.0)] * nb[0], [fbits(-6789.0)] * nb[1]]
        bufs, calls = emu.run(code, shaders, inputs, time, init)
        cases.append({'name': name, 'code': code.hex(), 'shaders': [list(s) for s in shaders],
                      'inputs': inputs, 'time': time, 'init': init, 'math': calls, 'buffers': bufs})

    for i, ((code, shaders, size), src) in enumerate(sorted(progs.items(), key=lambda kv: kv[1])):
        n_in = max(size, 1)
        for j in range(6):
            time = fbits(f32(rng.choice([0.0, 3.5, rng.uniform(0, 600), 1e5 + rng.random()])))
            inputs = plain_inputs(rng, n_in) if j < 3 else [fbits(f32(rand_float(rng))) for _ in range(n_in)]
            add('%s#%d/%d' % (src, i, j), code, shaders, n_in, inputs, time)
    n_slice = len(cases)
    for i in range(n_rand):
        n_in = 64
        code, shaders = bytearray(), []
        for _ in range(rng.randint(1, 4)):
            off = len(code)
            code += rand_program(rng, n_in, rng.randint(1, 24))
            shaders.append((rng.randrange(5), rng.randrange(4), off,
                            rng.choice([-1, rng.randrange(8)])))
        inputs = [fbits(f32(rand_float(rng))) for _ in range(n_in)]
        time = fbits(f32(rand_float(rng)))
        if time & 0x7f800000 == 0x7f800000 and time & 0x7fffff:
            time |= 0x400000            # a clock is never a signalling NaN
        add('random#%d' % i, bytes(code), shaders, n_in, inputs, time)
    slice_ops, all_ops = set(), set()
    for c in cases:
        ops = opcodes(bytes.fromhex(c['code']), [s[2] for s in c['shaders']])
        all_ops |= ops
        if not c['name'].startswith('random#'):
            slice_ops |= ops
    json.dump({'slice_programs': len(progs), 'slice_cases': n_slice, 'slice_ops': sorted(slice_ops),
               'ops': sorted(all_ops), 'cases': cases}, open(out_path, 'w'))
    print('%d slice programs, %d cases (%d from the slice)' % (len(progs), len(cases), n_slice))
    print('slice opcodes (%d): %s' % (len(slice_ops), ' '.join('%02x' % o for o in sorted(slice_ops))))
    print('all opcodes (%d): %s' % (len(all_ops), ' '.join('%02x' % o for o in sorted(all_ops))))


if __name__ == '__main__':
    main()
