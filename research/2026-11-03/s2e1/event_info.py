"""Prints what FMOD 1.09.04 says about events: isOneshot, length, is3D,
maximum distance and parameters.

usage: python event_info.py <bank>... -- <event path>...
"""
import ctypes
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p
import fmod109 as F
from render_event import STUDIO_VERSION


class ParamDesc(ctypes.Structure):
    # FMOD_STUDIO_PARAMETER_DESCRIPTION (1.09)
    _fields_ = [("name", c_char_p), ("index", c_int), ("minimum", c_float),
                ("maximum", c_float), ("defaultvalue", c_float), ("type", c_int)]


def main(argv):
    k = argv.index("--")
    banks, paths = argv[:k], argv[k + 1:]
    low, studio = F.low_dll(), F.studio_dll()
    system = c_void_p()
    F.check(studio.FMOD_Studio_System_Create(byref(system), c_uint(STUDIO_VERSION)), "create")
    ll = c_void_p()
    F.check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    F.check(low.FMOD_System_SetOutput(ll, c_int(F.OUTPUT_NOSOUND_NRT)), "output")
    F.check(studio.FMOD_Studio_System_Initialize(system, c_int(64), c_uint(0x6), c_uint(0), None), "init")
    for b in banks:
        bank = c_void_p()
        F.check(studio.FMOD_Studio_System_LoadBankFile(
            system, c_char_p(rf"C:\mcsm\fmod109\banks\{b}".encode()), c_uint(0), byref(bank)), "bank " + b)
    for p in paths:
        d = c_void_p()
        r = studio.FMOD_Studio_System_GetEvent(system, c_char_p(p.encode()), byref(d))
        if r:
            print(f"{p}: FMOD_RESULT {r}")
            continue
        one, d3, n = c_int(), c_int(), c_int()
        length, maxd = c_int(), c_float()
        studio.FMOD_Studio_EventDescription_IsOneshot(d, byref(one))
        studio.FMOD_Studio_EventDescription_Is3D(d, byref(d3))
        studio.FMOD_Studio_EventDescription_GetLength(d, byref(length))
        studio.FMOD_Studio_EventDescription_GetMaximumDistance(d, byref(maxd))
        studio.FMOD_Studio_EventDescription_GetParameterCount(d, byref(n))
        ps = []
        for i in range(n.value):
            pd = ParamDesc()
            studio.FMOD_Studio_EventDescription_GetParameterByIndex(d, c_int(i), byref(pd))
            ps.append(f"{pd.name.decode()}[{pd.minimum:g},{pd.maximum:g}]={pd.defaultvalue:g} t{pd.type}")
        print(f"{p}: oneshot {one.value} 3d {d3.value} length {length.value} ms "
              f"maxdist {maxd.value:g} params {ps}")
    F.check(studio.FMOD_Studio_System_Release(system), "release")


if __name__ == "__main__":
    F.run_main(main)
