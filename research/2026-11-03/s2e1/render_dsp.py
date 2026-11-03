"""Plays a signal through one FMOD 1.09.04 low-level DSP and writes the input
and the output as float32 WAVs (the per-DSP oracle).

usage: python render_dsp.py <name> <signal> <dsp type|none> [--f=i:v] [--i=i:v]
           [--b=i:0|1] [--d=i:hex] [--ch=1|2|6] [--seconds=s] [--at=s:i:v]
           [--speakers=3|6] [--chain=<type>,<i:v>;…]

  signal: impulse | noise[:seed] | sine:<hz>[:<dBFS>] | stairs:<hz>:<dB,dB,…>:<s>
          | sweep | in:<file.wav> (C:\\mcsm\\fmod109\\in)
  --f/--i/--b/--d  float/int/bool/data parameter i on the DSP
  --at=s:i:v       set float parameter i to v at s seconds (block-exact)
  --ch             the signal's channels (default 2); noise is independent
                   per channel (seed + channel), other signals on a 5.1
                   input are scaled 1, 0.9, … per channel
  --speakers       the system's speaker mode (3 stereo, 6 5.1)
  --rgain=x        a stereo signal's right channel × x
  --chmask=bits    only these channels carry the signal
  --wavwriter      also write FMOD's own 16-bit output (<name>.ww.wav)
  --raw            also write the master's channels as 5.1 (<name>.raw.wav)
Writes C:\\mcsm\\fmod109\\out\\<name>.in.wav and <name>.out.wav (48 kHz).
The DSP sits at the head of the channel; the channel plays from the first
block, so output frame n answers input frame n.
"""
import math, struct
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p
import ctypes
import fmod109 as F


def lcg(seed):
    # The noise generator our tests use too: a 32-bit LCG (Numerical
    # Recipes), uniform in [-0.5, 0.5).
    s = seed & 0xFFFFFFFF
    while True:
        s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
        yield s / 4294967296.0 - 0.5


def signal(spec, frames, ch, rgain=1.0, chmask=-1):
    kind, *a = spec.split(":")
    mono = [0.0] * frames
    if kind == "impulse":
        mono[0] = 1.0
    elif kind == "noise":
        g = lcg(int(a[0]) if a else 1)
        mono = [next(g) for _ in range(frames)]
    elif kind == "sine":
        amp = 10 ** (float(a[1]) / 20) if len(a) > 1 else 0.5
        f = float(a[0])
        mono = [amp * math.sin(2 * math.pi * f * i / F.RATE) for i in range(frames)]
    elif kind == "stairs":
        f, levels, seg = float(a[0]), [float(x) for x in a[1].split(",")], float(a[2])
        n = int(seg * F.RATE)
        mono = [0.0] * frames
        for k, db in enumerate(levels):
            amp = 10 ** (db / 20)
            for i in range(k * n, min(frames, (k + 1) * n)):
                mono[i] = amp * math.sin(2 * math.pi * f * i / F.RATE)
    elif kind == "sweep":
        # log sine sweep 20 Hz to 20 kHz over the whole length, -6 dBFS
        k = math.log(1000.0)
        T = frames / F.RATE
        mono = [0.5 * math.sin(2 * math.pi * 20 * T / k * (math.exp(k * i / F.RATE / T) - 1))
                for i in range(frames)]
    else:
        raise ValueError(spec)
    chans = []
    for c in range(ch):
        if kind == "noise" and c > 0:
            # every channel its own noise (seed + channel), so a mix of the
            # channels can be solved for
            g = lcg((int(a[0]) if a else 1) + c)
            chans.append([next(g) * (rgain if c == 1 else 1) for _ in range(frames)])
        else:
            k = (1 - 0.1 * c) if ch > 2 else (rgain if c == 1 else 1)
            chans.append([v * k for v in mono])
    for c in range(ch):
        if not chmask >> c & 1:
            chans[c] = [0.0] * frames
    out = [chans[c][i] for i in range(frames) for c in range(ch)]
    return struct.pack(f"<{len(out)}f", *out)


def main(argv):
    args = [x for x in argv if not x.startswith("--")]
    name, spec, dsp_type = args[0], args[1], args[2]
    ch = int((F.opts(argv, "ch") or ["2"])[0])
    seconds = float((F.opts(argv, "seconds") or ["2"])[0])
    speakers = int((F.opts(argv, "speakers") or ["3"])[0])
    frames = int(seconds * F.RATE)
    low = F.low_dll()
    sys_, version = F.low_system(low)
    wavw = rf"C:\mcsm\fmod109\out\{name}.ww.wav" if "--wavwriter" in argv else None
    if wavw:
        F.check(low.FMOD_System_SetOutput(sys_, c_int(F.OUTPUT_WAVWRITER_NRT)), "output")
    if speakers != 3:
        F.check(low.FMOD_System_SetSoftwareFormat(sys_, c_int(F.RATE), c_int(speakers), c_int(0)), "format")
    F.check(low.FMOD_System_Init(sys_, c_int(32), c_uint(F.INIT_MIX_FROM_UPDATE),
                                 c_char_p(wavw.encode()) if wavw else None), "init")
    cap = F.Capture(low, sys_)
    out = rf"C:\mcsm\fmod109\out\{name}"
    if spec.startswith("in:"):
        src = rf"C:\mcsm\fmod109\in\{spec[3:]}"
    else:
        data = signal(spec, frames, ch, float((F.opts(argv, "rgain") or ["1"])[0]),
                      int((F.opts(argv, "chmask") or ["-1"])[0]))
        src = out + ".in.wav"
        F.write_wav(src, data, ch)
    snd = c_void_p()
    F.check(low.FMOD_System_CreateSound(sys_, c_char_p(src.encode()), c_uint(F.CREATESAMPLE), None, byref(snd)), "sound")
    chan = c_void_p()
    F.check(low.FMOD_System_PlaySound(sys_, snd, None, c_int(1), byref(chan)), "play")
    dsps = []

    def make(t, sets):
        d = c_void_p()
        F.check(low.FMOD_System_CreateDSPByType(sys_, c_int(int(t)), byref(d)), "dsp")
        for kind, i, v in sets:
            if kind == "f":
                F.check(low.FMOD_DSP_SetParameterFloat(d, c_int(i), c_float(float(v))), f"float {i}")
            elif kind == "i":
                F.check(low.FMOD_DSP_SetParameterInt(d, c_int(i), c_int(int(v))), f"int {i}")
            elif kind == "b":
                F.check(low.FMOD_DSP_SetParameterBool(d, c_int(i), c_int(int(v))), f"bool {i}")
            elif kind == "d":
                b = bytes.fromhex(v)
                buf = ctypes.create_string_buffer(b, len(b))
                F.check(low.FMOD_DSP_SetParameterData(d, c_int(i), buf, c_uint(len(b))), f"data {i}")
        return d

    if dsp_type != "none":
        sets = []
        for k in "fibd":
            for a in F.opts(argv, k):
                i, v = a.split(":", 1)
                sets.append((k, int(i), v))
        dsp = make(dsp_type, sets)
        dsps.append(dsp)
        F.check(low.FMOD_Channel_AddDSP(chan, c_int(F.DSP_HEAD), dsp), "add dsp")
    timed = sorted((float(s), int(i), float(v)) for s, i, v in
                   (a.split(":") for a in F.opts(argv, "at")))
    F.check(low.FMOD_Channel_SetPaused(chan, c_int(0)), "unpause")
    blocks = (frames + F.BLOCK - 1) // F.BLOCK
    for b in range(blocks):
        t = b * F.BLOCK / F.RATE
        while timed and timed[0][0] <= t:
            _, i, v = timed.pop(0)
            F.check(low.FMOD_DSP_SetParameterFloat(dsps[0], c_int(i), c_float(v)), "at")
        F.check(low.FMOD_System_Update(sys_), "update")
    F.write_wav(out + ".out.wav", cap.stereo()[: frames * 8])
    if "--raw" in argv:
        F.write_wav(out + ".raw.wav", cap.raw(6)[: frames * 24], 6)
    print(f"fmod {version:#x} rendered {spec} through {dsp_type} -> {name} "
          f"(capture channels {sorted(cap.channels)})")
    F.check(low.FMOD_System_Release(sys_), "release")


if __name__ == "__main__":
    F.run_main(main)
