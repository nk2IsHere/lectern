"""Plays a WAV through one of the game's FMOD 1.06.02 low-level DSPs and writes
the output to a WAV (the SP3d DSP oracle). Runs under 32-bit Windows Python in
the CrossOver bottle, next to fmod.dll (see README.md).

usage: python render_dsp.py <out.wav> <in.wav> <dsp type|none> [--f=i:v] [--i=i:v]
           [--b=i:0|1] [--d=i:hex] [--sidechain=<in2.wav>] [--seconds=s]

  --f/--i/--b/--d set float/int/bool/data parameter i on the DSP.
  --sidechain plays a second WAV whose head DSP feeds the DSP's sidechain input
              (a compressor also needs --d=5:01000000).
  The input plays on a channel with the DSP at its head; the output is 48 kHz
  stereo. The script prints `start_sample=<n>`: blocks written before play.
"""
import ctypes, os, sys
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT_WAVWRITER_NRT = 5
SPEAKERMODE_STEREO = 3
CREATESAMPLE = 0x100
DSP_HEAD = -1
SIDECHAIN = 1  # FMOD_DSPCONNECTION_TYPE_SIDECHAIN
BLOCK = 1024
RATE = 48000


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def opts(argv, name):
    return [a[len(name) + 3:] for a in argv if a.startswith("--" + name + "=")]


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    out, src, dsp_type = args[0], args[1], args[2]
    seconds = float((opts(argv, "seconds") or ["0"])[0])
    side = (opts(argv, "sidechain") or [None])[0]
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    sys_ = c_void_p()
    check(low.FMOD_System_Create(byref(sys_)), "create")
    check(low.FMOD_System_SetOutput(sys_, c_int(OUTPUT_WAVWRITER_NRT)), "output")
    check(low.FMOD_System_SetSoftwareFormat(sys_, c_int(RATE), c_int(SPEAKERMODE_STEREO), c_int(0)), "format")
    check(low.FMOD_System_Init(sys_, c_int(32), c_uint(0), c_char_p(out.encode())), "init")

    def sound(path):
        s = c_void_p()
        check(low.FMOD_System_CreateSound(sys_, c_char_p(path.encode()), c_uint(CREATESAMPLE), None, byref(s)), "sound " + path)
        return s

    def play(s):
        ch = c_void_p()
        check(low.FMOD_System_PlaySound(sys_, s, None, c_int(1), byref(ch)), "play")
        return ch

    s = sound(src)
    length = c_uint(0)
    check(low.FMOD_Sound_GetLength(s, byref(length), c_uint(2)), "length")  # FMOD_TIMEUNIT_PCM
    ch = play(s)
    dsp = None
    if dsp_type != "none":
        dsp = c_void_p()
        check(low.FMOD_System_CreateDSPByType(sys_, c_int(int(dsp_type)), byref(dsp)), "dsp")
        for a in opts(argv, "f"):
            i, v = a.split(":")
            check(low.FMOD_DSP_SetParameterFloat(dsp, c_int(int(i)), c_float(float(v))), "float " + a)
        for a in opts(argv, "i"):
            i, v = a.split(":")
            check(low.FMOD_DSP_SetParameterInt(dsp, c_int(int(i)), c_int(int(v))), "int " + a)
        for a in opts(argv, "b"):
            i, v = a.split(":")
            check(low.FMOD_DSP_SetParameterBool(dsp, c_int(int(i)), c_int(int(v))), "bool " + a)
        for a in opts(argv, "d"):
            i, v = a.split(":")
            data = bytes.fromhex(v)
            buf = ctypes.create_string_buffer(data, len(data))
            check(low.FMOD_DSP_SetParameterData(dsp, c_int(int(i)), buf, c_uint(len(data))), "data " + a)
        check(low.FMOD_Channel_AddDSP(ch, c_int(DSP_HEAD), dsp), "add dsp")
    side_ch = None
    if side:
        side_ch = play(sound(side))
        head = c_void_p()
        check(low.FMOD_Channel_GetDSP(side_ch, c_int(DSP_HEAD), byref(head)), "side head")
        conn = c_void_p()
        check(low.FMOD_DSP_AddInput(dsp, head, byref(conn), c_int(SIDECHAIN)), "sidechain")
        check(low.FMOD_Channel_SetPaused(side_ch, c_int(0)), "unpause side")
    check(low.FMOD_Channel_SetPaused(ch, c_int(0)), "unpause")
    print(f"start_sample=0")
    total = seconds * RATE if seconds else length.value + RATE // 2
    for _ in range(int(total / BLOCK) + 1):
        check(low.FMOD_System_Update(sys_), "update")
    check(low.FMOD_System_Release(sys_), "release")
    print(f"rendered {src} through {dsp_type} -> {out}")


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
