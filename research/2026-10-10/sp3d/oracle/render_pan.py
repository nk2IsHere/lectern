"""Pan oracle: a looping 1 kHz mono sine (or stereo with --stereo) through FMOD 1.06's
PAN DSP, one segment per line of <segments> ('x y z  mode extmode size minext min max
rolloff blend [stereomode sep axis]'), 0.5 s each, to one WAV."""
import ctypes, os, sys, struct
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p
HERE = os.path.dirname(os.path.abspath(__file__))
def check(r, w):
    if r != 0: raise RuntimeError(f"{w}: {r}")
out, sig, segf = sys.argv[1], sys.argv[2], sys.argv[3]
low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
s_ = c_void_p(); check(low.FMOD_System_Create(byref(s_)), "create")
check(low.FMOD_System_SetOutput(s_, c_int(5)), "out")
check(low.FMOD_System_SetSoftwareFormat(s_, c_int(48000), c_int(3), c_int(0)), "fmt")
check(low.FMOD_System_Init(s_, c_int(32), c_uint(0), c_char_p(out.encode())), "init")
snd = c_void_p(); check(low.FMOD_System_CreateSound(s_, c_char_p(sig.encode()), c_uint(0x100 | 0x2), None, byref(snd)), "sound")
ch = c_void_p(); check(low.FMOD_System_PlaySound(s_, snd, None, c_int(1), byref(ch)), "play")
dsp = c_void_p(); check(low.FMOD_System_CreateDSPByType(s_, c_int(27), byref(dsp)), "dsp")
check(low.FMOD_Channel_AddDSP(ch, c_int(-1), dsp), "add")
check(low.FMOD_Channel_SetPaused(ch, c_int(0)), "unpause")
for line in open(segf):
    v = line.split()
    if not v: continue
    x, y, z = map(float, v[0:3]); mode, extmode = int(v[3]), int(v[4])
    size, minext, mn, mx = map(float, v[5:9]); roll = int(v[9]); blend = float(v[10])
    check(low.FMOD_DSP_SetParameterInt(dsp, 0, mode), "mode")
    check(low.FMOD_DSP_SetParameterInt(dsp, 14, extmode), "extmode")
    check(low.FMOD_DSP_SetParameterFloat(dsp, 15, c_float(size)), "size")
    check(low.FMOD_DSP_SetParameterFloat(dsp, 16, c_float(minext)), "minext")
    check(low.FMOD_DSP_SetParameterFloat(dsp, 13, c_float(mx)), "max")
    check(low.FMOD_DSP_SetParameterFloat(dsp, 12, c_float(mn)), "min")
    check(low.FMOD_DSP_SetParameterInt(dsp, 11, roll), "roll")
    check(low.FMOD_DSP_SetParameterFloat(dsp, 17, c_float(blend)), "blend")
    if len(v) > 11:
        check(low.FMOD_DSP_SetParameterInt(dsp, 6, int(v[11])), "smode")
        check(low.FMOD_DSP_SetParameterFloat(dsp, 7, c_float(float(v[12]))), "sep")
        check(low.FMOD_DSP_SetParameterFloat(dsp, 8, c_float(float(v[13]))), "axis")
    rel = struct.pack('<12f', x, y, z, 0, 0, 0, 0, 0, 1, 0, 1, 0)
    data = struct.pack('<i', 1) + rel + bytes(0x124 - 4 - 48)
    buf = ctypes.create_string_buffer(data, len(data))
    check(low.FMOD_DSP_SetParameterData(dsp, 10, buf, c_uint(len(data))), "data")
    for _ in range(24):
        check(low.FMOD_System_Update(s_), "update")
check(low.FMOD_System_Release(s_), "release")
print("ok")

# No crash dialog at exit (R6025 while FMOD's DLLs unload, 2026-11-01):
# leave without the interpreter's teardown once FMOD is released.
sys.stdout.flush()
sys.stderr.flush()
os._exit(0)
