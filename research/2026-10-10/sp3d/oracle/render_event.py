"""Renders one FMOD Studio event to a WAV with the game's own FMOD 1.06.02 DLLs
(the SP3d audio oracle). Runs under 32-bit Windows Python inside the CrossOver
bottle (see README.md); the DLLs and banks sit next to it, off-repo.

usage: python render_event.py <out.wav> <seconds> <event path> <bank>...
           [--param=name=value]...      set before the (first) start
           [--at=seconds:name=value]... set at that time after the first start
           [--repeat=N --gap=seconds]   start N instances, gap seconds apart
           [--trace]                    print the first instance's state each second
           [--realtime]                 pace updates at real time (streams)
           [--snap=path@name=value]...  start a snapshot first (with a parameter)
           [--programmer=<file>]        the sound programmer instruments play
                                        (path inside the bottle)

The event's sample data is loaded before the first start. The script prints
`start_sample=<n>`, the blocks its own updates wrote before the start; the WAV
also holds blocks FMOD mixes while banks load, so align renders by content.
"""
import ctypes, os, sys, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
FMOD_VERSION = 0x00010602
OUTPUT_WAVWRITER_NRT = 5
SPEAKERMODE_STEREO = 3
STUDIO_INIT_ALLOW_MISSING_PLUGINS = 0x2
STUDIO_INIT_SYNCHRONOUS_UPDATE = 0x4
# Streams decode in update(): a stream thread starves in non-real-time output.
INIT_STREAM_FROM_UPDATE = 0x4
LOADING_STATE_LOADED = 3
# FMOD_STUDIO_EVENT_CALLBACK_TYPE bits in 1.06 (traced: create = 8 carries the
# properties) and FMOD_CREATESAMPLE.
CALLBACK_CREATE_PROGRAMMER_SOUND = 0x8
CALLBACK_DESTROY_PROGRAMMER_SOUND = 0x10
CREATESAMPLE = 0x100


class ProgrammerSoundProperties(ctypes.Structure):
    _fields_ = [("name", c_char_p), ("sound", c_void_p), ("subsoundIndex", c_int)]


EVENT_CALLBACK = ctypes.WINFUNCTYPE(c_int, c_uint, c_void_p, c_void_p)
DSP_BLOCK = 1024
RATE = 48000


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def options(argv, name):
    return [a[len(name) + 3:] for a in argv if a.startswith("--" + name + "=")]


def main(argv):
    params = options(argv, "param")
    timed = []
    for a in options(argv, "at"):
        when, assign = a.split(":", 1)
        name, value = assign.split("=", 1)
        timed.append((float(when), name, float(value)))
    timed.sort()
    trace = "--trace" in argv
    realtime = "--realtime" in argv
    repeat = int((options(argv, "repeat") or ["1"])[0])
    programmer = (options(argv, "programmer") or [None])[0]
    gap = float((options(argv, "gap") or ["0"])[0])
    args = [a for a in argv if not a.startswith("--")]
    out, seconds, path, banks = args[0], float(args[1]), args[2], args[3:]
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    studio = ctypes.WinDLL(os.path.join(HERE, "fmodstudio.dll"))
    system = c_void_p()
    check(studio.FMOD_Studio_System_Create(byref(system), c_uint(FMOD_VERSION)), "create")
    ll = c_void_p()
    check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    check(low.FMOD_System_SetOutput(ll, c_int(OUTPUT_WAVWRITER_NRT)), "output")
    check(low.FMOD_System_SetSoftwareFormat(ll, c_int(RATE), c_int(SPEAKERMODE_STEREO), c_int(0)), "format")
    check(
        studio.FMOD_Studio_System_Initialize(
            system,
            c_int(256),
            c_uint(STUDIO_INIT_ALLOW_MISSING_PLUGINS | STUDIO_INIT_SYNCHRONOUS_UPDATE),
            c_uint(INIT_STREAM_FROM_UPDATE),
            c_char_p(out.encode()),
        ),
        "initialize",
    )
    blocks = 0

    def update():
        nonlocal blocks
        check(studio.FMOD_Studio_System_Update(system), "update")
        blocks += 1
        if realtime:
            time.sleep(DSP_BLOCK / RATE)

    for b in banks:
        bank = c_void_p()
        check(studio.FMOD_Studio_System_LoadBankFile(system, c_char_p(os.path.join(HERE, "banks", b).encode()), c_uint(0), byref(bank)), "bank " + b)
    desc = c_void_p()
    check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(path.encode()), byref(desc)), "event " + path)
    check(studio.FMOD_Studio_EventDescription_LoadSampleData(desc), "load sample data")
    state = c_int(0)
    for _ in range(10000):
        check(studio.FMOD_Studio_EventDescription_GetSampleLoadingState(desc, byref(state)), "loading state")
        if state.value == LOADING_STATE_LOADED:
            break
        update()
    else:
        raise RuntimeError("sample data never loaded")
    instances = []

    seen_types = set()

    def on_event(kind, event, params):
        seen_types.add(kind)
        if os.environ.get("MCSM_TRACE_CALLBACK"):
            print(f"callback type {kind} event {event} params {params}")
        if kind == CALLBACK_CREATE_PROGRAMMER_SOUND and programmer:
            props = ctypes.cast(params, ctypes.POINTER(ProgrammerSoundProperties)).contents
            snd = c_void_p()
            r = low.FMOD_System_CreateSound(ll, c_char_p(programmer.encode()), c_uint(CREATESAMPLE), None, byref(snd))
            print(f"programmer sound {programmer}: result {r}")
            props.sound = snd
        elif kind == CALLBACK_DESTROY_PROGRAMMER_SOUND:
            props = ctypes.cast(params, ctypes.POINTER(ProgrammerSoundProperties)).contents
            if props.sound:
                low.FMOD_Sound_Release(c_void_p(props.sound))
        return 0

    callback = EVENT_CALLBACK(on_event)

    def start():
        inst = c_void_p()
        check(studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst)), "instance")
        if programmer:
            check(studio.FMOD_Studio_EventInstance_SetCallback(inst, callback, c_uint(0xFFFFFFFF)), "callback")
        for p in params:
            name, value = p.split("=", 1)
            check(studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(name.encode()), c_float(float(value))), "param " + name)
        check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
        instances.append(inst)

    for sp in options(argv, "snap"):
        spath, _, assign = sp.partition("@")
        sdesc, sinst = c_void_p(), c_void_p()
        check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(spath.encode()), byref(sdesc)), "snapshot " + spath)
        check(studio.FMOD_Studio_EventDescription_CreateInstance(sdesc, byref(sinst)), "snapshot instance")
        if assign:
            name, value = assign.split("=", 1)
            check(studio.FMOD_Studio_EventInstance_SetParameterValue(sinst, c_char_p(name.encode()), c_float(float(value))), "snapshot param " + name)
        check(studio.FMOD_Studio_EventInstance_Start(sinst), "snapshot start")
        update()
    first = blocks
    print(f"start_sample={first * DSP_BLOCK}")
    print(f"block={DSP_BLOCK}")
    start()
    total = int(seconds * RATE / DSP_BLOCK) + 1
    for i in range(total):
        t = i * DSP_BLOCK / RATE
        while timed and timed[0][0] <= t:
            _, name, value = timed.pop(0)
            for inst in instances:
                check(studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(name.encode()), c_float(value)), "param " + name)
            pos = c_int(0)
            check(studio.FMOD_Studio_EventInstance_GetTimelinePosition(instances[0], byref(pos)), "position")
            print(f"set {name}={value} at_sample={(first + i) * DSP_BLOCK} timeline_ms={pos.value}")
        if len(instances) < repeat and t >= gap * len(instances):
            start()
            print(f"start {len(instances)} at_sample={(first + i) * DSP_BLOCK}")
        update()
        if trace and i % int(RATE / DSP_BLOCK) == 0:
            st, pos = c_int(0), c_int(0)
            check(studio.FMOD_Studio_EventInstance_GetPlaybackState(instances[0], byref(st)), "state")
            check(studio.FMOD_Studio_EventInstance_GetTimelinePosition(instances[0], byref(pos)), "position")
            print(f"t={t:.2f} state={st.value} timeline_ms={pos.value}")
    check(studio.FMOD_Studio_System_Release(system), "release")
    if programmer:
        print(f"callback types seen: {sorted(seen_types)}")
    print(f"rendered {path} -> {out} ({seconds} s)")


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
