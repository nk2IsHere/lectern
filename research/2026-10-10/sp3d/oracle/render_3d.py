"""3D oracle: plays one FMOD Studio event with the game's FMOD 1.06.02 while moving
the event and the listener through a list of segments, and writes a WAV.

usage: python render_3d.py <out.wav> <event path> <segments file> [--fwd=zero|unit]
           [--seconds=per-segment] [--realtime] [--banks=a.bank;b.bank]

segments file: one line per segment, 'ex ey ez  lx ly lz  fx fy fz  ux uy uz' (event
position, listener position, listener forward, listener up). Each segment lasts
--seconds (default 2). The event's forward/up are zero (as GameApp.exe sends them,
0x9d98e5) unless --fwd=unit, then (0,0,1)/(0,1,0).
Prints, per segment: its first sample, set3DAttributes' result, the Distance (and
other automatic) parameter values FMOD reports, and is3D.
"""
import ctypes, os, sys, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
BANKS = ["Master Bank.bank", "Master Bank.strings.bank", "Common.bank", "101.bank", "101 Streaming.bank"]
BLOCK, RATE = 1024, 48000


class Vec(ctypes.Structure):
    _fields_ = [("x", c_float), ("y", c_float), ("z", c_float)]


class Attr(ctypes.Structure):
    _fields_ = [("position", Vec), ("velocity", Vec), ("forward", Vec), ("up", Vec)]


def check(r, w):
    if r != 0:
        raise RuntimeError(f"{w}: FMOD_RESULT {r}")


def opt(argv, name, default):
    for a in argv:
        if a.startswith("--" + name + "="):
            return a[len(name) + 3:]
    return default


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    out, path, segfile = args[0], args[1], args[2]
    per = float(opt(argv, "seconds", "2"))
    unit = opt(argv, "fwd", "zero") == "unit"
    realtime = "--realtime" in argv
    segs = []
    for line in open(segfile):
        v = [float(x) for x in line.split()]
        if len(v) == 12:
            segs.append(v)
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    studio = ctypes.WinDLL(os.path.join(HERE, "fmodstudio.dll"))
    system = c_void_p()
    check(studio.FMOD_Studio_System_Create(byref(system), c_uint(0x10602)), "create")
    ll = c_void_p()
    check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "ll")
    check(low.FMOD_System_SetOutput(ll, c_int(5)), "out")
    check(low.FMOD_System_SetSoftwareFormat(ll, c_int(RATE), c_int(3), c_int(0)), "fmt")
    check(studio.FMOD_Studio_System_Initialize(system, c_int(256), c_uint(6), c_uint(4), c_char_p(out.encode())), "init")
    banks = opt(argv, "banks", "")
    for b in banks.split(";") if banks else BANKS:
        bank = c_void_p()
        check(studio.FMOD_Studio_System_LoadBankFile(system, c_char_p(os.path.join(HERE, "banks", b).encode()), c_uint(0), byref(bank)), b)
    desc = c_void_p()
    check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(path.encode()), byref(desc)), "event")
    is3d = c_int(0)
    check(studio.FMOD_Studio_EventDescription_Is3D(desc, byref(is3d)), "is3D")
    print(f"is3D={is3d.value}")
    check(studio.FMOD_Studio_EventDescription_LoadSampleData(desc), "load")
    st = c_int(0)
    for _ in range(10000):
        studio.FMOD_Studio_EventDescription_GetSampleLoadingState(desc, byref(st))
        if st.value == 3:
            break
        studio.FMOD_Studio_System_Update(system)
    inst = c_void_p()
    check(studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst)), "inst")
    n = c_int(0)
    check(studio.FMOD_Studio_EventInstance_GetParameterCount(inst, byref(n)), "count")
    params = []
    for i in range(n.value):
        p = c_void_p()
        check(studio.FMOD_Studio_EventInstance_GetParameterByIndex(inst, c_int(i), byref(p)), "param")
        params.append(p)
    blocks = 0

    def update():
        nonlocal blocks
        check(studio.FMOD_Studio_System_Update(system), "update")
        blocks += 1
        if realtime:
            time.sleep(BLOCK / RATE)

    def apply(s):
        ev = Attr()
        ev.position = Vec(*s[0:3])
        if unit:
            ev.forward, ev.up = Vec(0, 0, 1), Vec(0, 1, 0)
        r = studio.FMOD_Studio_EventInstance_Set3DAttributes(inst, byref(ev))
        li = Attr()
        li.position, li.forward, li.up = Vec(*s[3:6]), Vec(*s[6:9]), Vec(*s[9:12])
        r2 = studio.FMOD_Studio_System_SetListenerAttributes(system, c_int(0), byref(li))
        return r, r2

    r = apply(segs[0])
    update()
    check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
    print(f"start_block={blocks}")
    for k, s in enumerate(segs):
        r = apply(s)
        first = blocks
        for i in range(int(per * RATE / BLOCK)):
            update()
            if i == 2:
                vals = []
                for p in params:
                    v = c_float(0)
                    studio.FMOD_Studio_ParameterInstance_GetValue(p, byref(v))
                    vals.append(round(v.value, 4))
        print(f"seg {k} first_sample={first * BLOCK} set3d={r[0]} listener={r[1]} params={vals} seg={s}")
    check(studio.FMOD_Studio_System_Release(system), "release")


if __name__ == "__main__":
    # No crash dialogs on the user's Mac: python.exe crashed at exit with
    # "R6025 - pure virtual function call" while FMOD's DLLs unloaded, and
    # the CRT put up a dialog (2026-11-01). Windows error boxes are off, and
    # once main has released FMOD (the WAV is complete then) the process
    # leaves without the interpreter's teardown.
    ctypes.windll.kernel32.SetErrorMode(0x8003)
    _code = 0
    try:
        main(sys.argv[1:])
    except BaseException:
        import traceback
        traceback.print_exc()
        _code = 1
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(_code)
