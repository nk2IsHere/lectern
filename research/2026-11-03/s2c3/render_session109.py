"""Replays an audio session (the bridge's commands by 48 kHz frame, as
route_audio.dart writes it) through S2's FMOD 1.09.04 and writes a float32
WAV, to compare with mcsm_audio's render of the same session
(packages/mcsm_audio/tool/session_levels.dart --wav). Runs in the 1.09
render oracle (research/2026-11-03/s2e1, fmod109.sh run), banks in
C:\\mcsm\\fmod109\\banks, voice files in C:\\mcsm\\fmod109\\in.

usage: python render_session109.py <name> <session.jsonl in in\\> <bank>...
           [--seed=n] [--skip=<substring>]... [--realtime]

Commands apply at the first 1,024-frame update at or after their frame. A 3D
event's azimuth and distance become a position around a listener at the
origin facing +z with up +y, as the bridge measured them (FMOD's x axis is
forward x up: +90 degrees is -x). A voice plays its file through the
programmer instrument. StopChannel follows the bridge's rule without the
one-shot ring-out: Stop Trigger = 1 when the event has it, else stop with
fade-out. --realtime paces every update at real time, so streamed
waveforms (music) open on FMOD's loader thread in time (render_event.py's
pitfall). Writes C:\\mcsm\\fmod109\\out\\<name>.wav from the session's first
frame and prints the frame it starts at.
"""
import ctypes, json, math, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p
import fmod109 as F
import render_event as R


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    name, session, banks = args[0], args[1], args[2:]
    skip = F.opts(argv, "skip")
    cmds = []
    for line in open(rf"C:\mcsm\fmod109\in\{session}"):
        if line.strip():
            j = json.loads(line)
            cmds.append((j["f"], j["c"]))
    cmds.sort(key=lambda c: c[0])
    low, studio = F.low_dll(), F.studio_dll()
    system = c_void_p()
    F.check(studio.FMOD_Studio_System_Create(byref(system), c_uint(R.STUDIO_VERSION)), "create")
    ll = c_void_p()
    F.check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    F.check(low.FMOD_System_SetOutput(ll, c_int(F.OUTPUT_NOSOUND_NRT)), "output")
    F.check(low.FMOD_System_SetSoftwareFormat(ll, c_int(F.RATE), c_int(F.SPEAKERMODE_STEREO), c_int(0)), "format")
    F.check(low.FMOD_System_SetDSPBufferSize(ll, c_uint(F.BLOCK), c_int(4)), "dsp buffer")
    F.set_seed(low, ll, int((F.opts(argv, "seed") or ["1"])[0]))
    F.check(studio.FMOD_Studio_System_Initialize(
        system, c_int(256), c_uint(R.STUDIO_INIT_ALLOW_MISSING_PLUGINS | R.STUDIO_INIT_SYNCHRONOUS_UPDATE),
        c_uint(F.INIT_STREAM_FROM_UPDATE | F.INIT_MIX_FROM_UPDATE), None), "initialize")
    cap = F.Capture(low, ll)
    update = lambda: F.check(studio.FMOD_Studio_System_Update(system), "update")
    for b in banks:
        bank = c_void_p()
        F.check(studio.FMOD_Studio_System_LoadBankFile(
            system, c_char_p(rf"C:\mcsm\fmod109\banks\{b}".encode()), c_uint(0), byref(bank)), "bank " + b)
    F.check(studio.FMOD_Studio_System_SetListenerAttributes(system, c_int(0), R.attrs([0, 0, 0])), "listener")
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
            if d:
                studio.FMOD_Studio_EventDescription_LoadSampleData(d)
    state = c_int(0)
    for d in descs.values():
        if not d:
            continue
        for _ in range(20000):
            studio.FMOD_Studio_EventDescription_GetSampleLoadingState(d, byref(state))
            if state.value == R.LOADING_STATE_LOADED:
                break
            update()
    voices = {}

    def on_event(kind, event, params):
        if kind == R.CALLBACK_CREATE_PROGRAMMER_SOUND:
            v = voices.get(event)
            if v:
                props = ctypes.cast(params, ctypes.POINTER(R.ProgrammerSoundProperties)).contents
                snd = c_void_p()
                F.check(low.FMOD_System_CreateSound(ll, c_char_p(rf"C:\mcsm\fmod109\in\{v}".encode()),
                                                    c_uint(F.CREATESAMPLE), None, byref(snd)), "voice " + v)
                props.sound = snd
        elif kind == R.CALLBACK_DESTROY_PROGRAMMER_SOUND:
            props = ctypes.cast(params, ctypes.POINTER(R.ProgrammerSoundProperties)).contents
            if props.sound:
                low.FMOD_Sound_Release(c_void_p(props.sound))
        return 0

    callback = R.EVENT_CALLBACK(on_event)
    for _ in range(4):  # the mixer settles (bus creation)
        update()
    cap.clear()
    insts, has_stop = {}, {}
    f0, last = cmds[0][0], cmds[-1][0] + 2 * F.RATE
    print(f"start_frame={f0}", flush=True)
    i = 0
    for frame in range(f0, last, F.BLOCK):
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
                F.check(studio.FMOD_Studio_EventDescription_CreateInstance(d, byref(inst)), "instance")
                if c.get("voice"):
                    voices[inst.value] = c["voice"]
                    F.check(studio.FMOD_Studio_EventInstance_SetCallback(inst, callback, c_uint(0xFFFFFFFF)), "callback")
                insts[id_] = inst
                p = c_void_p()
                has_stop[id_] = studio.FMOD_Studio_EventInstance_GetParameter(inst, c_char_p(b"Stop Trigger"), byref(p)) == 0
                pending = [x for x in cmds[i:] if x[0] <= frame and x[1]["id"] == id_]
                # The bridge's values before the start (setVolume first).
                for _, pc in pending:
                    apply(studio, inst, pc)
                F.check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
                continue
            inst = insts.get(id_)
            if inst is not None:
                apply(studio, inst, c, has_stop.get(id_))
        update()
        if "--realtime" in argv:
            time.sleep(F.BLOCK / F.RATE)
    F.write_wav(rf"C:\mcsm\fmod109\out\{name}.wav", cap.stereo())
    print(f"rendered {session} -> {name} ({(last - f0) / F.RATE:.1f} s)")
    F.check(studio.FMOD_Studio_System_Release(system), "release")


def apply(studio, inst, c, has_stop=False):
    op = c["op"]
    if op in ("param", "snapshotParam"):
        studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(c["name"].encode()), c_float(c["value"]))
    elif op == "volume":
        studio.FMOD_Studio_EventInstance_SetVolume(inst, c_float(c["value"]))
    elif op == "paused":
        studio.FMOD_Studio_EventInstance_SetPaused(inst, c_int(1 if c["value"] else 0))
    elif op == "stopChannel":
        if has_stop:
            studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(b"Stop Trigger"), c_float(1))
        else:
            studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0))
    elif op == "stop":
        studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0 if c.get("fade", True) else 1))
    elif op == "stopSnapshot":
        studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0))
    elif op == "spatial":
        a, d = math.radians(c["azimuth"]), c["distance"]
        studio.FMOD_Studio_EventInstance_Set3DAttributes(inst, R.attrs([-math.sin(a) * d, 0, math.cos(a) * d]))


if __name__ == "__main__":
    F.run_main(main)
