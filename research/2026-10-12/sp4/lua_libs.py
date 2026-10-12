"""Dump the luaL_Reg tables ({const char *name; lua_CFunction func} ... {NULL, NULL})
of the Lua standard libraries linked into a 32-bit Telltale exe, located through
a probe name per library (e.g. 'getn' for table, 'floor' for math).
Prints lib<TAB>name<TAB>func VA. Facts about the exe only.

usage: python3 -I lua_libs.py <GameApp.exe> [probe ...]
"""
import sys, os, struct
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "visual"))
from pe import PE

exe = sys.argv[1]
probes = sys.argv[2:] or ["getn", "floor", "gsub", "pcall", "create", "getinfo", "loadlib", "open", "clock", "band"]
p = PE(exe)
b = p.b


def cstr_at(va):
    off = p.va2off(va)
    if off is None or off >= len(b):
        return None
    e = b.find(b"\0", off)
    s = b[off:e]
    if 0 < len(s) < 64 and all(32 < c < 127 for c in s):
        return s.decode()
    return None


def string_vas(s):
    out = []
    pat = b"\0" + s.encode() + b"\0"
    i = b.find(pat)
    while i >= 0:
        out.append(p.off2va(i + 1))
        i = b.find(pat, i + 1)
    return out


seen = set()
for probe in probes:
    for sva in string_vas(probe):
        needle = struct.pack("<I", sva)
        i = b.find(needle)
        while i >= 0:
            # candidate entry: name ptr at i, func ptr at i+4; walk back to the table start
            start = i
            while start >= 8:
                n, f = struct.unpack_from("<II", b, start - 8)
                if cstr_at(n) and p.va2off(f) is not None and f > 0x400000:
                    start -= 8
                else:
                    break
            entries = []
            j = start
            while True:
                n, f = struct.unpack_from("<II", b, j)
                if n == 0:
                    break
                name = cstr_at(n)
                if not name or p.va2off(f) is None:
                    entries = None
                    break
                entries.append((name, f))
                j += 8
            if entries and len(entries) >= 3 and start not in seen:
                seen.add(start)
                for name, f in entries:
                    print("%s@%x\t%s\t%x" % (probe, p.off2va(start), name, f))
            i = b.find(needle, i + 1)
