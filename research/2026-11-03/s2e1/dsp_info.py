"""Prints FMOD 1.09.04's parameter descriptions for built-in DSP types: index,
name, label, type, range and default, read from the DLL itself.

usage: python dsp_info.py <type>...
"""
import ctypes, struct
from ctypes import byref, c_int, c_uint, c_void_p
import fmod109 as F

KINDS = {0: "float", 1: "int", 2: "bool", 3: "data"}


def main(argv):
    low = F.low_dll()
    sys_, version = F.low_system(low)
    F.check(low.FMOD_System_Init(sys_, c_int(32), c_uint(0), None), "init")
    print(f"fmod {version:#x}")
    for t in argv:
        d = c_void_p()
        F.check(low.FMOD_System_CreateDSPByType(sys_, c_int(int(t)), byref(d)), "dsp " + t)
        n = c_int()
        F.check(low.FMOD_DSP_GetNumParameters(d, byref(n)), "num")
        name = ctypes.create_string_buffer(32)
        ver, ch, w, h = c_uint(), c_int(), c_int(), c_int()
        low.FMOD_DSP_GetInfo(d, name, byref(ver), byref(ch), byref(w), byref(h))
        print(f"dsp {t} {name.value.decode()} version {ver.value:#x}: {n.value} parameters")
        for i in range(n.value):
            p = c_void_p()
            F.check(low.FMOD_DSP_GetParameterInfo(d, c_int(i), byref(p)), "info")
            raw = ctypes.string_at(p.value, 80)
            kind = struct.unpack_from("<i", raw, 0)[0]
            pname = raw[4:20].split(b"\0")[0].decode(errors="replace")
            label = raw[20:36].split(b"\0")[0].decode(errors="replace")
            dptr = struct.unpack_from("<Q", raw, 40)[0]
            desc = ctypes.string_at(dptr).decode(errors="replace") if dptr else ""
            if kind == 0:
                lo, hi, dv = struct.unpack_from("<3f", raw, 48)
                rng = f"{lo:g}..{hi:g} default {dv:g}"
            elif kind == 1:
                lo, hi, dv = struct.unpack_from("<3i", raw, 48)
                vn = struct.unpack_from("<Q", raw, 64)[0]
                names = []
                if vn:
                    for k in range(hi - lo + 1):
                        sp = ctypes.c_void_p.from_address(vn + 8 * k).value
                        names.append(ctypes.string_at(sp).decode(errors="replace") if sp else "?")
                rng = f"{lo}..{hi} default {dv}" + (f" {names}" if names else "")
            elif kind == 2:
                rng = f"default {struct.unpack_from('<i', raw, 48)[0]}"
            else:
                rng = f"datatype {struct.unpack_from('<i', raw, 48)[0]}"
            print(f"  {i:2d} {KINDS.get(kind, kind):5s} {pname!r} [{label}] {rng} -- {desc}")
    F.check(low.FMOD_System_Release(sys_), "release")


if __name__ == "__main__":
    F.run_main(main)
