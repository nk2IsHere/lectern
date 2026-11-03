"""Renders FMOD Studio events with S2's FMOD 1.09.04 to a float32 WAV (the
event oracle). Banks sit in C:\\mcsm\\fmod109\\banks.

usage: python render_event.py <name> <seconds> <event path> <bank>...
           [--seed=n]                   FMOD's random seed (default 1)
           [--param=name=value]...      set before the (first) start
           [--at=seconds:name=value]... set at that time after the first start
           [--volume=v]                 EventInstance volume
           [--pos=x,y,z]                the event's position; the listener sits
                                        at the origin facing +z, up +y
           [--repeat=N --gap=seconds]   start N instances, gap seconds apart
           [--stop=seconds]             stop (allow fade-out) at that time
           [--snap=path@name=value]...  start a snapshot first
           [--also=<event path>]...     start another event first (a mix event)
           [--bypass-type=n]            bypass the instance's DSPs of type n
           [--programmer=<file>]        what programmer instruments play (in\\)
           [--wavwriter]                also write FMOD's own output (<name>.ww.wav)
           [--raw]                      also write the master's 6 channels (<name>.raw.wav)
           [--trace]                    print the first instance's state each second
           [--realtime=seconds]         pace the first seconds' updates at real
                                        time (streamed waveforms open on FMOD's
                                        loader thread, which NRT outruns)
Writes C:\\mcsm\\fmod109\\out\\<name>.wav: frame 0 is the first frame of the
block the first start was mixed in.
"""
import ctypes, struct, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p
import fmod109 as F

STUDIO_VERSION = 0x00010904
STUDIO_INIT_ALLOW_MISSING_PLUGINS = 0x2
STUDIO_INIT_SYNCHRONOUS_UPDATE = 0x4
LOADING_STATE_LOADED = 3
# FMOD_STUDIO_EVENT_CALLBACK_TYPE in 1.09 (fmod_studio_common.h)
CALLBACK_CREATE_PROGRAMMER_SOUND = 0x80
CALLBACK_DESTROY_PROGRAMMER_SOUND = 0x100
EVENT_CALLBACK = ctypes.CFUNCTYPE(c_int, c_uint, c_void_p, c_void_p)


class ProgrammerSoundProperties(ctypes.Structure):
    _fields_ = [("name", c_char_p), ("sound", c_void_p), ("subsoundIndex", c_int)]


def attrs(pos):
    # FMOD_3D_ATTRIBUTES: position, velocity, forward (+z), up (+y)
    return (c_float * 12)(*pos, 0, 0, 0, 0, 0, 1, 0, 1, 0)


def main(argv):
    o = lambda n, d=None: (F.opts(argv, n) or [d])[0]
    args = [a for a in argv if not a.startswith("--")]
    name, seconds, path, banks = args[0], float(args[1]), args[2], args[3:]
    timed = []
    for a in F.opts(argv, "at"):
        when, assign = a.split(":", 1)
        k, v = assign.split("=", 1)
        timed.append((float(when), k, float(v)))
    timed.sort()
    repeat, gap = int(o("repeat", "1")), float(o("gap", "0"))
    stop = float(o("stop")) if o("stop") else None
    pos = [float(x) for x in o("pos").split(",")] if o("pos") else None
    programmer = o("programmer")
    low, studio = F.low_dll(), F.studio_dll()
    system = c_void_p()
    F.check(studio.FMOD_Studio_System_Create(byref(system), c_uint(STUDIO_VERSION)), "create")
    ll = c_void_p()
    F.check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    wavw = rf"C:\mcsm\fmod109\out\{name}.ww.wav" if "--wavwriter" in argv else None
    F.check(low.FMOD_System_SetOutput(ll, c_int(F.OUTPUT_WAVWRITER_NRT if wavw else F.OUTPUT_NOSOUND_NRT)), "output")
    F.check(low.FMOD_System_SetSoftwareFormat(ll, c_int(F.RATE), c_int(F.SPEAKERMODE_STEREO), c_int(0)), "format")
    F.check(low.FMOD_System_SetDSPBufferSize(ll, c_uint(F.BLOCK), c_int(4)), "dsp buffer")
    F.set_seed(low, ll, int(o("seed", "1")))
    F.check(studio.FMOD_Studio_System_Initialize(
        system, c_int(256), c_uint(STUDIO_INIT_ALLOW_MISSING_PLUGINS | STUDIO_INIT_SYNCHRONOUS_UPDATE),
        c_uint(F.INIT_STREAM_FROM_UPDATE | F.INIT_MIX_FROM_UPDATE),
        c_char_p(wavw.encode()) if wavw else None), "initialize")
    cap = F.Capture(low, ll)
    update = lambda: F.check(studio.FMOD_Studio_System_Update(system), "update")
    for b in banks:
        bank = c_void_p()
        F.check(studio.FMOD_Studio_System_LoadBankFile(
            system, c_char_p(rf"C:\mcsm\fmod109\banks\{b}".encode()), c_uint(0), byref(bank)), "bank " + b)
    listener = attrs([0, 0, 0])
    F.check(studio.FMOD_Studio_System_SetListenerAttributes(system, c_int(0), listener), "listener")
    desc = c_void_p()
    F.check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(path.encode()), byref(desc)), "event " + path)
    F.check(studio.FMOD_Studio_EventDescription_LoadSampleData(desc), "load sample data")
    state = c_int(0)
    for _ in range(20000):
        F.check(studio.FMOD_Studio_EventDescription_GetSampleLoadingState(desc, byref(state)), "loading state")
        if state.value == LOADING_STATE_LOADED:
            break
        update()
    else:
        raise RuntimeError("sample data never loaded")

    def on_event(kind, event, params):
        if kind == CALLBACK_CREATE_PROGRAMMER_SOUND and programmer:
            props = ctypes.cast(params, ctypes.POINTER(ProgrammerSoundProperties)).contents
            snd = c_void_p()
            F.check(low.FMOD_System_CreateSound(ll, c_char_p(rf"C:\mcsm\fmod109\in\{programmer}".encode()),
                                                c_uint(F.CREATESAMPLE), None, byref(snd)), "programmer sound")
            props.sound = snd
        elif kind == CALLBACK_DESTROY_PROGRAMMER_SOUND:
            props = ctypes.cast(params, ctypes.POINTER(ProgrammerSoundProperties)).contents
            if props.sound:
                low.FMOD_Sound_Release(c_void_p(props.sound))
        return 0

    callback = EVENT_CALLBACK(on_event)
    instances = []

    def setp(inst, k, v):
        F.check(studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(k.encode()), c_float(v)), "param " + k)

    def start():
        inst = c_void_p()
        F.check(studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst)), "instance")
        if programmer:
            F.check(studio.FMOD_Studio_EventInstance_SetCallback(inst, callback, c_uint(0xFFFFFFFF)), "callback")
        for p in F.opts(argv, "param"):
            k, v = p.split("=", 1)
            setp(inst, k, float(v))
        if o("volume"):
            F.check(studio.FMOD_Studio_EventInstance_SetVolume(inst, c_float(float(o("volume")))), "volume")
        if pos:
            F.check(studio.FMOD_Studio_EventInstance_Set3DAttributes(inst, attrs(pos)), "3d")
        F.check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
        instances.append(inst)

    def bypass(kind):
        # every DSP of [kind] in the first instance's channel group, bypassed
        cg = c_void_p()
        F.check(studio.FMOD_Studio_EventInstance_GetChannelGroup(instances[0], byref(cg)), "group")
        n = c_int()
        F.check(low.FMOD_ChannelGroup_GetNumDSPs(cg, byref(n)), "num dsps")
        for k in range(n.value):
            d, t = c_void_p(), c_int()
            low.FMOD_ChannelGroup_GetDSP(cg, c_int(k), byref(d))
            low.FMOD_DSP_GetType(d, byref(t))
            if t.value == kind:
                F.check(low.FMOD_DSP_SetBypass(d, c_int(1)), "bypass")
                print(f"bypassed dsp {k} of type {kind}")

    for ap in F.opts(argv, "also"):
        adesc, ainst = c_void_p(), c_void_p()
        F.check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(ap.encode()), byref(adesc)), "also " + ap)
        F.check(studio.FMOD_Studio_EventDescription_CreateInstance(adesc, byref(ainst)), "also instance")
        F.check(studio.FMOD_Studio_EventInstance_Start(ainst), "also start")
        update()
    for sp in F.opts(argv, "snap"):
        spath, _, assign = sp.partition("@")
        sdesc, sinst = c_void_p(), c_void_p()
        F.check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(spath.encode()), byref(sdesc)), "snapshot " + spath)
        F.check(studio.FMOD_Studio_EventDescription_CreateInstance(sdesc, byref(sinst)), "snapshot instance")
        if assign:
            k, v = assign.split("=", 1)
            setp(sinst, k, float(v))
        F.check(studio.FMOD_Studio_EventInstance_Start(sinst), "snapshot start")
        update()
    for _ in range(4):  # let the mixer settle (bus creation, snapshot ramps)
        update()
    cap.clear()
    start()
    total = int(seconds * F.RATE / F.BLOCK) + 1
    for i in range(total):
        t = i * F.BLOCK / F.RATE
        while timed and timed[0][0] <= t:
            _, k, v = timed.pop(0)
            for inst in instances:
                setp(inst, k, v)
        if len(instances) < repeat and t >= gap * len(instances):
            start()
        if stop is not None and t >= stop:
            for inst in instances:
                F.check(studio.FMOD_Studio_EventInstance_Stop(inst, c_int(0)), "stop")
            stop = None
        if i == 1 and o("bypass-type"):
            bypass(int(o("bypass-type")))
        update()
        if t < float(o("realtime", "0")):
            time.sleep(F.BLOCK / F.RATE)
        if "--trace" in argv and i % int(F.RATE / F.BLOCK) == 0:
            st, tp = c_int(0), c_int(0)
            studio.FMOD_Studio_EventInstance_GetPlaybackState(instances[0], byref(st))
            studio.FMOD_Studio_EventInstance_GetTimelinePosition(instances[0], byref(tp))
            print(f"t={t:.2f} state={st.value} timeline_ms={tp.value}")
    F.write_wav(rf"C:\mcsm\fmod109\out\{name}.wav", cap.stereo())
    if "--raw" in argv:
        F.write_wav(rf"C:\mcsm\fmod109\out\{name}.raw.wav", cap.raw(6), 6)
    print(f"rendered {path} -> {name} ({seconds} s, capture channels {sorted(cap.channels)})")
    F.check(studio.FMOD_Studio_System_Release(system), "release")


if __name__ == "__main__":
    F.run_main(main)
