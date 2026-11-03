#!/usr/bin/env python3
"""Runs Minecraft2.exe's own Enlighten code in a CPU emulator (unicorn) on the
shipped .enl data: a local stand-in for the S2 oracle while porting. It maps the exe at its preferred base, runs the SDK constants'
static initialisers, loads a scene's systems as the exe's loader does (blobs
16-byte aligned, block pointers fixed up as 0x1401f9740/0x1401f9590/
0x1401e4b80), builds each system's buffers with the exe's own Calc*/Create*
calls in the order RenderEnlightenSystem's constructor 0x1401e24e0 makes them,
and runs the per-frame jobs' SDK calls (DoDirectInputLighting 0x1401e5d20, the
bounce add 0x1401ef900, SolveIrradianceTask 0x140b17230, the bounce update
0x140b15970) with the arguments the jobs 0x1401f8ba0 / 0x1401f9040 pass.

The emulator's floating point is plain IEEE (QEMU softfloat); its solve
matches the S2 oracle's dumps within +-1 level in a handful of RGBM bytes,
the tolerance the port is held to (docs/memory/rules.md, middleware numerics).

Needs: pip install unicorn pefile.  The exe is $MCSM_S2_EXE or s2/Minecraft2.exe
in the nearest parent directory that has one (gitignored; never commit it or
its data).
"""
import os
import struct
import sys

import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE, UC_HOOK_MEM_UNMAPPED, UcError
from unicorn.x86_const import (UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8,
                               UC_X86_REG_R9, UC_X86_REG_RSP, UC_X86_REG_RIP, UC_X86_REG_MXCSR,
                               UC_X86_REG_GS_BASE, UC_X86_REG_XMM0, UC_X86_REG_XMM1,
                               UC_X86_REG_XMM2, UC_X86_REG_XMM3)

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..'))


def _find_exe():
    d = REPO
    while True:
        p = os.path.join(d, 's2', 'Minecraft2.exe')
        if os.path.exists(p) or os.path.dirname(d) == d:
            return p
        d = os.path.dirname(d)


EXE = os.environ.get('MCSM_S2_EXE') or _find_exe()

HEAP = 0x200000000
HEAP_SIZE = 0x40000000          # 1 GB, pages touched lazily
STACK = 0x7fe000000000
STACK_SIZE = 0x200000
TEB = 0x7fd000000000
STOP = 0x7fc000000000           # return address sentinel

ALL_GUID = 0x141044608          # the SDK's "all materials" GUID (-1, -1)


def align(x, a):
    return (x + a - 1) & ~(a - 1)


class Emu:
    def __init__(self, exe=EXE, verbose=False):
        pe = pefile.PE(exe, fast_load=True)
        self.base = pe.OPTIONAL_HEADER.ImageBase
        img = pe.get_memory_mapped_image()
        self.img = img
        self.pe = pe
        self.verbose = verbose
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_64)
        size = align(max(s.VirtualAddress + max(s.Misc_VirtualSize, s.SizeOfRawData) for s in pe.sections), 0x1000)
        mu.mem_map(self.base, size)
        mu.mem_write(self.base, bytes(img[:size]))
        mu.mem_map(HEAP, HEAP_SIZE)
        mu.mem_map(STACK, STACK_SIZE)
        mu.mem_map(TEB, 0x10000)
        mu.mem_map(STOP, 0x1000)
        self.heap = HEAP
        # TEB: gs:[0x58] = TLS array; TLS block's +4 = the thread's magic-static epoch
        tls_block = TEB + 0x1000
        tls_array = TEB + 0x800
        mu.mem_write(TEB + 0x58, struct.pack('<Q', tls_array))
        mu.mem_write(tls_array, struct.pack('<Q', tls_block) * 8)
        mu.mem_write(tls_block + 4, struct.pack('<i', -0x80000000))
        mu.reg_write(UC_X86_REG_GS_BASE, TEB)
        self.hooks = {}
        self.errors = []
        self._hook(0x140b31110, self._init_thread_header)
        self._hook(0x140b310b0, self._init_thread_footer)
        self._hook(0x140b5ff64, self._controlfp)
        self._hook(0x140ae2630, lambda: 0)          # timer (QueryPerformanceCounter)
        self._hook(0x140ae2610, lambda: 1)          # timer frequency
        self._hook(0x140adf1e0, self._error)        # SDK error report
        self._hook(0x140b30900, lambda: None)       # stack cookie check (keeps rax)
        mu.hook_add(UC_HOOK_CODE, self._on_code, begin=STOP, end=STOP + 0x10)
        mu.hook_add(UC_HOOK_MEM_UNMAPPED, self._unmapped)
        self.mxcsr = 0x1f80
        self._run_static_initialisers()

    # ------------------------------------------------------------ plumbing
    def _hook(self, addr, fn):
        self.hooks[addr] = fn
        self.mu.hook_add(UC_HOOK_CODE, self._on_hook, begin=addr, end=addr)

    def _on_hook(self, mu, addr, size, _):
        fn = self.hooks.get(addr)
        if fn is None:
            return
        r = fn()
        if r is not None:
            mu.reg_write(UC_X86_REG_RAX, r & 0xffffffffffffffff)
        rsp = mu.reg_read(UC_X86_REG_RSP)
        ret = struct.unpack('<Q', mu.mem_read(rsp, 8))[0]
        mu.reg_write(UC_X86_REG_RSP, rsp + 8)
        mu.reg_write(UC_X86_REG_RIP, ret)

    def _on_code(self, mu, addr, size, _):
        mu.emu_stop()

    def _unmapped(self, mu, access, addr, size, value, _):
        print('unmapped access 0x%x at rip 0x%x' % (addr, mu.reg_read(UC_X86_REG_RIP)), file=sys.stderr)
        return False

    def _init_thread_header(self):
        g = self.mu.reg_read(UC_X86_REG_RCX)
        if self.r32(g) == 0:
            self.w32(g, 0xffffffff)

    def _init_thread_footer(self):
        g = self.mu.reg_read(UC_X86_REG_RCX)
        self.w32(g, 0x80000000)     # <= the thread epoch: never initialised again

    def _controlfp(self):
        new = self.mu.reg_read(UC_X86_REG_RCX) & 0xffffffff
        mask = self.mu.reg_read(UC_X86_REG_RDX) & 0xffffffff
        mx = self.mu.reg_read(UC_X86_REG_MXCSR)
        old = 0x01000000 if mx & 0x8040 == 0x8040 else 0
        if mask & 0x03000000:
            mx &= ~0x8040
            if new & 0x03000000 == 0x01000000:
                mx |= 0x8040            # _DN_FLUSH: FTZ + DAZ
            self.mu.reg_write(UC_X86_REG_MXCSR, mx)
        return old

    def _error(self):
        rdx = self.mu.reg_read(UC_X86_REG_RDX)
        msg = self.cstr(rdx)
        self.errors.append(msg)
        print('SDK error:', msg, file=sys.stderr)

    def _run_static_initialisers(self):
        """Runs the C++ dynamic initialisers (the CRT table 0x140c0a1b0..
        0x140c17240) that are leaf functions writing .data: the SDK's and the
        engine's vector constants (e.g. 0x141167f40, 0x1410eabd0)."""
        from capstone import Cs, CS_ARCH_X86, CS_MODE_64
        from capstone.x86 import X86_OP_MEM, X86_REG_RIP
        md = Cs(CS_ARCH_X86, CS_MODE_64)
        md.detail = True
        img, base = self.img, self.base
        n = 0
        self.init_failures = []
        for a in range(0x140c0a1b0, 0x140c17240, 8):
            v = struct.unpack_from('<Q', img, a - base)[0]
            if not v:
                continue
            hit = calls = False
            for ins in md.disasm(img[v - base:v - base + 0x800], v):
                if ins.mnemonic == 'call' or (ins.mnemonic == 'jmp' and ins.operands and ins.operands[0].type != 2):
                    calls = True
                for op in ins.operands:
                    if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
                        t = ins.address + ins.size + op.mem.disp
                        if 0x14101f000 <= t < 0x14116b000 and ins.operands[0].type == X86_OP_MEM:
                            hit = True
                if ins.mnemonic in ('ret', 'jmp'):
                    break
            if hit and not calls:
                try:
                    self.call(v, count=5000)
                    n += 1
                except RuntimeError as x:
                    self.init_failures.append((v, str(x)))
        self.n_initialisers = n

    # ------------------------------------------------------------ memory
    def alloc(self, n, a=16, zero=True):
        p = align(self.heap, a)
        self.heap = p + max(n, 1)
        if zero and n:
            self.mu.mem_write(p, b'\0' * n)
        return p

    def put(self, data, a=16):
        p = self.alloc(len(data), a, zero=False)
        self.mu.mem_write(p, bytes(data))
        return p

    def read(self, a, n):
        return bytes(self.mu.mem_read(a, n))

    def write(self, a, b):
        self.mu.mem_write(a, bytes(b))

    def r32(self, a):
        return struct.unpack('<I', self.mu.mem_read(a, 4))[0]

    def r64(self, a):
        return struct.unpack('<Q', self.mu.mem_read(a, 8))[0]

    def w32(self, a, v):
        self.mu.mem_write(a, struct.pack('<I', v & 0xffffffff))

    def w64(self, a, v):
        self.mu.mem_write(a, struct.pack('<Q', v & 0xffffffffffffffff))

    def cstr(self, a):
        b = self.read(a, 256)
        return b[:b.find(b'\0')].decode('latin1')

    # ------------------------------------------------------------ calls
    def call(self, addr, *args, xmm=None, count=0):
        """Calls addr with the Windows x64 convention (integer args; xmm =
        {index: 32-bit float bits} for float args in xmm0-3)."""
        mu = self.mu
        regs = (UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8, UC_X86_REG_R9)
        sp = STACK + STACK_SIZE - 0x1000
        nstack = max(0, len(args) - 4)
        sp -= align(8 * nstack, 16) + 0x20
        sp &= ~0xf
        for i, a in enumerate(args[:4]):
            mu.reg_write(regs[i], a & 0xffffffffffffffff)
        for i, a in enumerate(args[4:]):
            self.w64(sp + 0x20 + 8 * i, a)
        sp -= 8
        self.w64(sp, STOP)
        mu.reg_write(UC_X86_REG_RSP, sp)
        for k, v in (xmm or {}).items():
            mu.reg_write((UC_X86_REG_XMM0, UC_X86_REG_XMM1, UC_X86_REG_XMM2, UC_X86_REG_XMM3)[k], v)
        try:
            mu.emu_start(addr, STOP, count=count)
        except UcError as e:
            raise RuntimeError('emulation failed at 0x%x: %s' % (mu.reg_read(UC_X86_REG_RIP), e))
        return mu.reg_read(UC_X86_REG_RAX)


def f32(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


# ---------------------------------------------------------------- .enl loading

def _blob(d, o):
    bs, ln = struct.unpack_from('<II', d, o)
    assert bs == ln + 8
    return o + bs, d[o + 8:o + 8 + ln]


def read_enl(path):
    """The systems' and probe sets' blobs of an .enl (layout: docs/formats/s2/enlighten.md)."""
    d = open(path, 'rb').read()
    n = struct.unpack_from('<I', d, 16)[0]
    o = 20 + 12 * n
    o += struct.unpack_from('<I', d, o)[0]          # signature
    o += struct.unpack_from('<I', d, o)[0]          # name
    cnt = struct.unpack_from('<I', d, o + 4)[0]
    o += 8
    systems = []
    for _ in range(cnt):
        name = struct.unpack_from('<Q', d, o)[0]
        o += 16
        bl = []
        for _ in range(4):
            o, b = _blob(d, o)
            bl.append(b)
        systems.append((name, bl))
    cnt = struct.unpack_from('<I', d, o + 4)[0]
    o += 8
    probes = []
    for _ in range(cnt):
        o += 8
        o, b = _blob(d, o)
        probes.append(b)
    return systems, probes


class System:
    """One RenderEnlightenSystem as 0x1401e24e0 builds it (offsets in comments)."""

    def __init__(self, emu, name, blobs, index):
        e = self.emu = emu
        self.name = name
        self.index = index
        # EnlightenSystemData: blobs in memory, fix-ups (0x1401e4b80)
        sd = self.sysdata = e.alloc(0x70)
        for i, b in enumerate(blobs):
            p = e.put(b, 16)
            e.w64(sd + 0x30 + 0x10 * i, p)
            e.w32(sd + 0x38 + 0x10 * i, len(b))
        assert e.call(0x1401e4b80, sd) & 0xff == 1
        self.core, self.iw, self.cawm, self.vis = (e.r64(sd + o) for o in (0x10, 0x18, 0x20, 0x28))
        assert self.core and self.iw and self.cawm and self.vis
        self.width = e.r32(self.core + 0x10)
        self.height = e.r32(self.core + 0x14)
        iw = self.iw
        n = e.call(0x140b141f0, iw, self.vis) & 0xffffffff
        self.vis_ws = e.call(0x140b14db0, e.alloc(n), iw, self.vis)                     # +0x30
        n = e.call(0x140b140b0, iw, 0) & 0xffffffff
        self.ilb_size = n
        self.ilb = e.call(0x140b14d30, e.alloc(n), iw, 0)                               # +0x20
        n = e.call(0x140b14030, iw, 0) & 0xffffffff
        self.incident = e.call(0x140b14ca0, e.alloc(n), iw, 0)                         # +0x18
        self.incident_size = n
        n = e.call(0x140b13fb0, iw, 0) & 0xffffffff
        self.bounce = e.call(0x140b14c10, e.alloc(n), iw, 0)                           # +0x50
        self.bounce_size = n
        n = e.call(0x140b0a780, self.cawm) & 0xffffffff
        self.dynmat = e.call(0x140b0ad90, self.cawm, e.alloc(n))                       # +0x28
        self.n_material_guids = e.call(0x140b0a860, self.cawm) & 0xffffffff              # +0x80
        n = e.call(0x140b0a710, iw) & 0xffffffff
        self.albedo = e.call(0x140b0ac90, iw, e.alloc(n))                              # +0x38
        n = e.call(0x140b0a7f0, iw) & 0xffffffff
        self.emissive = e.call(0x140b0ae00, iw, e.alloc(n))                            # +0x40
        n = e.call(0x140b0a8f0, iw) & 0xffffffff
        self.transparency = e.call(0x140b0af00, iw, e.alloc(n))                        # +0x48
        n = e.call(0x140b14250, self.core) & 0xffffffff
        self.persistent = e.alloc(n, 0x80)                                             # +0x68
        self.persistent_size = n
        # materials: default albedo = 0.75^2.2 (0x140325a00 on 0x14101f510), emissive 0,
        # transparency 1, for every material GUID (0x1401e2835..0x1401e2953)
        arr = e.alloc(16 * max(self.n_material_guids, 1))
        for fn in (0x140b0c140, 0x140b0c240, 0x140b0c340):
            e.call(fn, self.dynmat, self.cawm, ALL_GUID, ALL_GUID, ALL_GUID, arr)
        col = e.alloc(16)
        e.call(0x140325a00, 0x14101f510, col)
        e.w32(col + 12, 0)
        e.call(0x140b0ca30, self.dynmat, self.cawm, ALL_GUID, ALL_GUID, ALL_GUID, col, arr)
        e.write(col, b'\0' * 16)
        e.call(0x140b0cb50, self.dynmat, self.cawm, ALL_GUID, ALL_GUID, ALL_GUID, col, arr)
        e.call(0x140b0cc70, self.dynmat, self.cawm, ALL_GUID, ALL_GUID, ALL_GUID, f32(1.0), arr)
        e.call(0x140b0bfe0, self.dynmat, self.cawm, self.albedo)
        e.call(0x140b0c090, self.dynmat, self.cawm, self.emissive)
        e.call(0x140b0c440, self.dynmat, self.cawm, self.transparency)
        self.out_slice = self.width * self.height * 4
        self.output = e.alloc(2 * self.out_slice)

    def guid(self):
        return self.emu.read(self.core, 16)


def load_scene(emu, path):
    systems, probes = read_enl(path)
    return [System(emu, n, b, i) for i, (n, b) in enumerate(systems)], probes


if __name__ == '__main__':
    e = Emu()
    print('initialisers run:', e.n_initialisers)
    ss, _ = load_scene(e, sys.argv[1])
    for s in ss:
        print('system', s.index, '%dx%d' % (s.width, s.height), 'ilb', hex(s.ilb), s.ilb_size,
              'persistent', s.persistent_size, 'materials', s.n_material_guids)
    print('errors:', e.errors)


# ---------------------------------------------------------------- per-frame jobs

def solve(emu, sysm, all_ilbs):
    """EnlightenSolveIrradianceJob 0x1401f9040's SDK calls for one system:
    PrepareInputLightingList, then SolveIrradianceTask (format 6, byte order 1,
    RGBM scale 0.125, both slices; the job clears them first). Returns the
    output bytes (2 slices)."""
    e = emu
    n = e.call(0x140b18460, sysm.core) & 0xffffffff
    lst = e.alloc(8 * max(n, 1))
    arr = e.alloc(8 * len(all_ilbs))
    for i, p in enumerate(all_ilbs):
        e.w64(arr + 8 * i, p)
    e.call(0x140b18560, sysm.core, arr, len(all_ilbs), lst)
    prm = e.alloc(0x70)
    e.call(0x140b13f00, prm)
    e.w64(prm + 0x00, sysm.core)
    e.w64(prm + 0x08, lst)
    e.w64(prm + 0x60, sysm.persistent)
    e.w32(prm + 0x30, sysm.width)
    e.w32(prm + 0x34, sysm.width)
    e.w32(prm + 0x24, 6)
    e.w32(prm + 0x28, 1)
    e.w32(prm + 0x2c, 0x3e000000)
    e.w64(prm + 0x40, sysm.output)
    e.w64(prm + 0x48, sysm.output + sysm.out_slice)
    e.write(prm + 0x68, b'\x01')
    e.write(sysm.output, b'\0' * (2 * sysm.out_slice))
    wsz = e.r32(sysm.core + 0x1c)
    ws = e.alloc(wsz)
    t = e.alloc(16)
    r = e.call(0x140b17230, prm, ws, t, t + 8) & 0xff
    sysm.solve_params = prm
    sysm.solve_ws = ws
    return r, e.read(sysm.output, 2 * sysm.out_slice)


LIGHT_WS = {0: 0x400, 1: 0x1a0, 2: 0x50, 3: 0x80, 4: 0x200, 5: 0x460}   # 0x1401f8e43


def input_lighting(emu, sysm, lights, vis=None):
    """EnlightenInputLightingJob 0x1401f8ba0's SDK calls for one system (no
    queued material changes; the material buffers are as built): lights =
    list of SDK light struct bytes (0x40 each as 0x1401eeff0 makes them), vis
    = per light visibility bytes or None. Runs DoDirectInputLighting into the
    incident lighting buffer, then the bounce add 0x1401ef900 into the input
    lighting buffer. Returns the ILB bytes."""
    e = emu
    n = len(lights)
    larr = e.alloc(8 * max(n, 1))
    varr = e.alloc(8 * max(n, 1))
    ws = 0
    for i, l in enumerate(lights):
        p = e.put(l, 16)
        e.w64(larr + 8 * i, p)
        ws += LIGHT_WS.get(struct.unpack_from('<I', l, 0)[0], 0)
        if vis is not None and vis[i] is not None:
            e.w64(varr + 8 * i, e.put(vis[i], 16))
    r10 = n * 4 + (n + 0x14) * 8
    size = ws + r10 * 3
    wsp = e.alloc(size + 0x10)
    prm = e.alloc(0x40)
    e.w64(prm + 0x00, sysm.iw)
    e.w64(prm + 0x08, 0)
    e.w64(prm + 0x10, larr)
    e.w32(prm + 0x18, n)
    e.w64(prm + 0x20, sysm.incident)
    e.w64(prm + 0x28, 0)
    e.w64(prm + 0x30, varr)
    e.call(0x1401e5d20, prm, wsp, size + 0x10, 0)
    # bounce add (0x1401ef900): incident x albedo (+ emissive, transparency) + 0.9 x bounce -> ILB
    b = e.alloc(0x70)
    inc = e.alloc(8)
    e.w64(inc, sysm.incident)
    e.w64(b + 0x00, sysm.iw)
    e.w64(b + 0x08, inc)
    e.w32(b + 0x10, 1)
    e.write(b + 0x20, struct.pack('<4f', 0.9, 0.9, 0.9, 0.9))
    e.w64(b + 0x30, sysm.albedo)
    e.w64(b + 0x38, sysm.emissive)
    e.w64(b + 0x40, sysm.transparency)
    e.w64(b + 0x48, sysm.ilb)
    e.w64(b + 0x50, 0)
    e.w64(b + 0x58, sysm.bounce)
    e.w64(b + 0x60, 0)
    t = e.alloc(16)
    e.call(0x1401ef900, b, t)
    return e.read(sysm.ilb, sysm.ilb_size)


def bounce_update(emu, sysm, row_pitch=None):
    """The solve job's second call, 0x140b15970: resamples the irradiance
    slice just written (RGBM x8) through GERD into the bounce buffer."""
    e = emu
    tp = e.alloc(0x28)
    e.call(0x140b13f70, tp)
    e.w64(tp + 0x00, sysm.output)
    e.w32(tp + 0x08, sysm.width)
    e.w32(tp + 0x0c, sysm.height)
    e.w32(tp + 0x10, row_pitch or sysm.width * 4)
    e.w32(tp + 0x14, 1)
    e.w32(tp + 0x18, 0x3e000000)
    e.w32(tp + 0x1c, 6)
    e.w32(tp + 0x20, 0x3f800000)
    b = e.alloc(0x28)
    e.w64(b + 0x00, sysm.bounce)
    e.w64(b + 0x08, tp)
    e.w64(b + 0x10, sysm.core)
    e.w64(b + 0x18, sysm.persistent)
    e.w32(b + 0x20, 0x3f800000)
    t = e.alloc(16)
    e.call(0x140b15970, b, t)
    return e.read(sysm.bounce, sysm.bounce_size)


class ProbeSet:
    """A RenderEnlightenProbeSet: the RadProbeSetCore blob fixed up as
    0x1401f9640 does, with an fp32 L1 output (the probe job 0x1401f9290
    asks for SH order 4) and its persistent buffer."""

    def __init__(self, emu, blob):
        e = self.emu = emu
        p = e.put(blob, 16)
        self.core = e.call(0x1401f9640, p, len(blob))
        assert self.core
        self.probes_out = e.r32(self.core + 0x14)
        self.out_size = self.probes_out * 4 * 3 * 4
        self.output = e.alloc(self.out_size)
        gesh = e.r64(self.core + 0x90)
        self.persistent = e.alloc(4 * (e.r32(gesh + 8) + 2) + 64, 0x80)


def solve_probes(emu, ps, all_ilbs):
    """SolveEntireProbeSetTask 0x140b16ee0 with the job's arguments."""
    e = emu
    rec = ps.core + 0x90
    n = e.call(0x140b18420, rec) & 0xffffffff
    lst = e.alloc(8 * max(n, 1))
    arr = e.alloc(8 * len(all_ilbs))
    for i, p in enumerate(all_ilbs):
        e.w64(arr + 8 * i, p)
    e.call(0x140b18490, rec, arr, len(all_ilbs), lst)
    prm = e.alloc(0x50)
    e.call(0x140b13be0, prm)
    e.w64(prm + 0x00, ps.core)
    e.w64(prm + 0x08, lst)
    e.w64(prm + 0x10, 0)
    e.w64(prm + 0x18, ps.output)
    e.w64(prm + 0x20, 0)
    e.w32(prm + 0x28, ps.out_size)
    e.w32(prm + 0x2c, 4)
    e.w64(prm + 0x30, ps.persistent)
    e.w32(prm + 0x38, 0x3f800000)
    e.w32(prm + 0x3c, 0xbf800000)
    ws = e.alloc(e.r32(ps.core + 0x28) + 64)
    t = e.alloc(16)
    r = e.call(0x140b16ee0, prm, ws, t, t + 8) & 0xff
    return r, e.read(ps.output, ps.out_size)
