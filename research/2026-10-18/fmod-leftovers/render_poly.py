"""Starts several instances of one FMOD Studio event with the game's FMOD
1.06.02 (the SP3d audio oracle, see research/2026-10-10/sp3d/oracle/README.md)
and logs each instance's playback state as it changes, to measure polyphony
limits and voice stealing. Runs under the bottle's 32-bit Python.

usage: python render_poly.py <out.wav> <seconds> <event path> <bank>...
           --starts=t[:volume[:param=value]],...  start times (s) after the first
                                    update, each with an EventInstance volume
           [--maxch=N]              Studio initialize maxchannels (game: 128)
           [--param=name=value]     set on every instance before its start
           [--realtime]             pace updates at real time (streams)
           [--snap=path]            start a snapshot first
           [--marker=path]          start this event at t=0 too (an onset
                                    reference for aligning the WAV)
           [--lowlevel]             also print the low-level channels playing
                                    (System::getChannelsPlaying) per change
           [--chanlog]              print the low-level channels (index,
                                    position ms, audibility) whenever a
                                    channel starts or ends
           [--poslog]               print every playing low-level channel's
                                    position in PCM samples after each update
                                    (a pitch's playback rate is its slope)
States: 0 playing, 1 sustaining, 2 stopped, 3 starting, 4 stopping.
"""
import ctypes, os, sys, time
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
DSP_BLOCK, RATE = 1024, 48000


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def options(argv, name):
    return [a[len(name) + 3:] for a in argv if a.startswith("--" + name + "=")]


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    out, seconds, path, banks = args[0], float(args[1]), args[2], args[3:]
    starts = []
    for s in (options(argv, "starts") or ["0"])[0].split(","):
        parts = s.split(":")
        starts.append((float(parts[0]), float(parts[1]) if len(parts) > 1 else 1.0, parts[2:]))
    maxch = int((options(argv, "maxch") or ["128"])[0])
    realtime = "--realtime" in argv
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    studio = ctypes.WinDLL(os.path.join(HERE, "fmodstudio.dll"))
    system, ll = c_void_p(), c_void_p()
    check(studio.FMOD_Studio_System_Create(byref(system), c_uint(0x00010602)), "create")
    check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    check(low.FMOD_System_SetOutput(ll, c_int(5)), "output")
    check(low.FMOD_System_SetSoftwareFormat(ll, c_int(RATE), c_int(3), c_int(0)), "format")
    check(studio.FMOD_Studio_System_Initialize(system, c_int(maxch), c_uint(0x2 | 0x4), c_uint(0x4), c_char_p(out.encode())), "initialize")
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
        if state.value == 3:
            break
        update()
    for sp in options(argv, "snap"):
        sdesc, sinst = c_void_p(), c_void_p()
        check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(sp.encode()), byref(sdesc)), "snapshot " + sp)
        check(studio.FMOD_Studio_EventDescription_CreateInstance(sdesc, byref(sinst)), "snapshot instance")
        check(studio.FMOD_Studio_EventInstance_Start(sinst), "snapshot start")
        update()
    markers = []
    for mp in options(argv, "marker"):
        mdesc = c_void_p()
        check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(mp.encode()), byref(mdesc)), "marker " + mp)
        check(studio.FMOD_Studio_EventDescription_LoadSampleData(mdesc), "marker data")
        for _ in range(10000):
            check(studio.FMOD_Studio_EventDescription_GetSampleLoadingState(mdesc, byref(state)), "loading state")
            if state.value == 3:
                break
            update()
        markers.append(mdesc)
    first = blocks
    print(f"start_sample={first * DSP_BLOCK}")
    for mdesc in markers:
        minst = c_void_p()
        check(studio.FMOD_Studio_EventDescription_CreateInstance(mdesc, byref(minst)), "marker instance")
        check(studio.FMOD_Studio_EventInstance_Start(minst), "marker start")
    instances, states = [], []
    total = int(seconds * RATE / DSP_BLOCK) + 1
    pending = sorted(starts)
    for i in range(total):
        t = i * DSP_BLOCK / RATE
        while pending and pending[0][0] <= t:
            _, vol, ps = pending.pop(0)
            inst = c_void_p()
            r = studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst))
            for p in options(argv, "param") + ps:
                name, value = p.split("=", 1)
                check(studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(name.encode()), c_float(float(value))), "param")
            check(studio.FMOD_Studio_EventInstance_SetVolume(inst, c_float(vol)), "volume")
            r2 = studio.FMOD_Studio_EventInstance_Start(inst)
            print(f"t={t:.4f} sample={(first + i) * DSP_BLOCK} start #{len(instances)} vol={vol} create={r} start={r2}")
            instances.append(inst)
            states.append(None)
        update()
        changed = False
        for k, inst in enumerate(instances):
            st = c_int(-1)
            r = studio.FMOD_Studio_EventInstance_GetPlaybackState(inst, byref(st))
            v = st.value if r == 0 else f"err{r}"
            if v != states[k]:
                print(f"t={t:.4f} sample={(first + i) * DSP_BLOCK} #{k} state {states[k]} -> {v}")
                states[k] = v
                changed = True
        if changed and "--lowlevel" in argv:
            n = c_int(0)
            low.FMOD_System_GetChannelsPlaying(ll, byref(n))
            print(f"   channels playing {n.value}")
        if "--poslog" in argv:
            row = []
            for c in range(maxch):
                ch, playing = c_void_p(), c_int(0)
                if low.FMOD_System_GetChannel(ll, c_int(c), byref(ch)) != 0:
                    continue
                if low.FMOD_Channel_IsPlaying(ch, byref(playing)) != 0 or not playing.value:
                    continue
                pos = c_uint(0)
                low.FMOD_Channel_GetPosition(ch, byref(pos), c_uint(2))
                row.append(f"{c}:{pos.value}")
            print(f"pos t={t:.4f} {' '.join(row)}")
        if "--chanlog" in argv:
            now = {}
            for c in range(maxch):
                ch, playing = c_void_p(), c_int(0)
                if low.FMOD_System_GetChannel(ll, c_int(c), byref(ch)) != 0:
                    continue
                if low.FMOD_Channel_IsPlaying(ch, byref(playing)) != 0 or not playing.value:
                    continue
                pos, aud, virt = c_uint(0), c_float(0), c_int(0)
                low.FMOD_Channel_GetPosition(ch, byref(pos), c_uint(1))
                low.FMOD_Channel_GetAudibility(ch, byref(aud))
                low.FMOD_Channel_IsVirtual(ch, byref(virt))
                now[c] = (pos.value, aud.value, virt.value)
            prev = getattr(main, "prev", {})
            if set(now) != set(prev) or any(now[c][0] < prev[c][0] for c in now if c in prev):
                desc_ = " ".join(f"{c}:{p}ms:{a:.3f}{'v' if v else ''}" for c, (p, a, v) in sorted(now.items()))
                print(f"t={t:.4f} channels {desc_}")
            main.prev = now
    check(studio.FMOD_Studio_System_Release(system), "release")
    print(f"rendered {path} -> {out}")


if __name__ == "__main__":
    main(sys.argv[1:])
