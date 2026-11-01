"""Replays a capture's audio session (audio_session.jsonl: the commands the
Telltale bridge sent, by 48 kHz frame; the player writes it in capture mode
with MCSM_AUDIO_SESSION=1) through the game's own FMOD 1.06 and writes a WAV,
to compare with mcsm_audio's render of the same session
(packages/mcsm_audio/tool/session_levels.dart). Runs under 32-bit Windows
Python in the CrossOver oracle bottle (research/2026-10-10/sp3d/oracle).

usage: python render_session.py <out.wav> <session.jsonl> <bank>...
           [--skip=<substring>]...   leave out events whose path has it
           [--realtime]              pace updates at real time (streams)

Commands apply at the first 1024-sample update at or after their frame
(FMOD takes them per update). A 3D event's azimuth/distance becomes a
position around a listener at the origin facing +z with up +y, as the
bridge measured it (FMOD's x axis is forward x up: +90 degrees is -x).
StopChannel follows the bridge's rule without the one-shot ring-out: Stop
Trigger = 1 when the event has it, else stop with fade-out. Prints
start_sample=<n> (the blocks written before the session's first frame).
"""
import ctypes, json, math, os, sys, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
RATE, BLOCK = 48000, 1024


class Vec(ctypes.Structure):
    _fields_ = [("x", c_float), ("y", c_float), ("z", c_float)]


class Attrs(ctypes.Structure):
    _fields_ = [("position", Vec), ("velocity", Vec), ("forward", Vec), ("up", Vec)]


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def main(argv):
    skip = [a[7:] for a in argv if a.startswith("--skip=")]
    realtime = "--realtime" in argv
    args = [a for a in argv if not a.startswith("--")]
    out, session, banks = args[0], args[1], args[2:]
    cmds = []
    for line in open(session):
        if line.strip():
            j = json.loads(line)
            cmds.append((j["f"], j["c"]))
    cmds.sort(key=lambda c: c[0])
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    studio = ctypes.WinDLL(os.path.join(HERE, "fmodstudio.dll"))
    system = c_void_p()
    check(studio.FMOD_Studio_System_Create(byref(system), c_uint(0x00010602)), "create")
    ll = c_void_p()
    check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    check(low.FMOD_System_SetOutput(ll, c_int(5)), "output")
    check(low.FMOD_System_SetSoftwareFormat(ll, c_int(RATE), c_int(3), c_int(0)), "format")
    check(studio.FMOD_Studio_System_Initialize(system, c_int(256), c_uint(0x2 | 0x4), c_uint(0x4), c_char_p(out.encode())), "initialize")
    blocks = [0]

    def update():
        check(studio.FMOD_Studio_System_Update(system), "update")
        blocks[0] += 1
        if realtime:
            time.sleep(BLOCK / RATE)

    for b in banks:
        bank = c_void_p()
        check(studio.FMOD_Studio_System_LoadBankFile(system, c_char_p(os.path.join(HERE, "banks", b).encode()), c_uint(0), byref(bank)), "bank " + b)
    descs = {}

    def desc(path):
        if path not in descs:
            d = c_void_p()
            r = studio.FMOD_Studio_System_GetEvent(system, c_char_p(path.encode()), byref(d))
            descs[path] = d if r == 0 else None
            if r != 0:
                print(f"no event {path}: {r}")
        return descs[path]

    # Every event's sample data loaded before the clock starts.
    for _, c in cmds:
        if c["op"] in ("start", "snapshot") and not any(s in c["path"] for s in skip):
            d = desc(c["path"])
            if d and c["op"] == "start":
                studio.FMOD_Studio_EventDescription_LoadSampleData(d)
    state = c_int(0)
    for path, d in descs.items():
        if not d or path.startswith("snapshot:"):
            continue
        for _ in range(20000):
            studio.FMOD_Studio_EventDescription_GetSampleLoadingState(d, byref(state))
            if state.value == 3:
                break
            update()
    first = blocks[0]
    print(f"start_sample={first * BLOCK}", flush=True)
    insts, has_stop = {}, {}
    f0, last = cmds[0][0], cmds[-1][0] + 2 * RATE
    i = 0
    listener = Attrs(Vec(0, 0, 0), Vec(0, 0, 0), Vec(0, 0, 1), Vec(0, 1, 0))
    check(studio.FMOD_Studio_System_SetListenerAttributes(system, c_int(0), byref(listener)), "listener")
    for frame in range(f0, last, BLOCK):
        while i < len(cmds) and cmds[i][0] <= frame:
            c = cmds[i][1]
            i += 1
            op, id_ = c["op"], c["id"]
            if op in ("start", "snapshot"):
                if any(s in c["path"] for s in skip):
                    continue
                d = desc(c["path"])
                if not d:
                    continue
                inst = c_void_p()
                check(studio.FMOD_Studio_EventDescription_CreateInstance(d, byref(inst)), "instance")
                if c.get("seek"):
                    studio.FMOD_Studio_EventInstance_SetTimelinePosition(inst, c_int(int(c["seek"] * 1000)))
                check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
                insts[id_] = inst
                p = c_void_p()
                has_stop[id_] = studio.FMOD_Studio_EventInstance_GetParameter(inst, c_char_p(b"Stop Trigger"), byref(p)) == 0
                continue
            inst = insts.get(id_)
            if inst is None:
                continue
            if op in ("param", "snapshotParam"):
                studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(c["name"].encode()), c_float(c["value"]))
            elif op == "volume":
                studio.FMOD_Studio_EventInstance_SetVolume(inst, c_float(c["value"]))
            elif op == "paused":
                studio.FMOD_Studio_EventInstance_SetPaused(inst, c_int(1 if c["value"] else 0))
            elif op == "stopChannel":
                if has_stop.get(id_):
                    studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(b"Stop Trigger"), c_float(1))
                else:
                    studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0))
            elif op == "stop":
                studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0 if c.get("fade", True) else 1))
            elif op == "stopSnapshot":
                studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0))
            elif op == "spatial":
                a, d = math.radians(c["azimuth"]), c["distance"]
                at = Attrs(Vec(-math.sin(a) * d, 0, math.cos(a) * d), Vec(0, 0, 0), Vec(0, 0, 0), Vec(0, 0, 0))
                studio.FMOD_Studio_EventInstance_Set3DAttributes(inst, byref(at))
        update()
    check(studio.FMOD_Studio_System_Release(system), "release")
    print(f"rendered {session} -> {out} ({(last - f0) / RATE:.1f} s)")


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
