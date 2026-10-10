"""Renders one FMOD Studio event to a WAV with the game's own FMOD 1.06.02 DLLs
(the SP3d audio oracle). Runs under 32-bit Windows Python inside the CrossOver
bottle (see README.md); the DLLs and banks sit next to it, off-repo.

usage: python render_event.py <out.wav> <seconds> <event path> <bank>... [--param name=value]...
"""
import ctypes, os, sys
from ctypes import byref, c_char_p, c_float, c_int, c_uint, c_void_p

HERE = os.path.dirname(os.path.abspath(__file__))
FMOD_VERSION = 0x00010602
OUTPUT_WAVWRITER_NRT = 5
SPEAKERMODE_STEREO = 3
STUDIO_INIT_ALLOW_MISSING_PLUGINS = 0x2
STUDIO_INIT_SYNCHRONOUS_UPDATE = 0x4
DSP_BLOCK = 1024


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def main(argv):
    params = [a[len("--param="):] for a in argv if a.startswith("--param=")]
    args = [a for a in argv if not a.startswith("--param=")]
    out, seconds, path, banks = args[0], float(args[1]), args[2], args[3:]
    low = ctypes.WinDLL(os.path.join(HERE, "fmod.dll"))
    studio = ctypes.WinDLL(os.path.join(HERE, "fmodstudio.dll"))
    system = c_void_p()
    check(studio.FMOD_Studio_System_Create(byref(system), c_uint(FMOD_VERSION)), "create")
    ll = c_void_p()
    check(studio.FMOD_Studio_System_GetLowLevelSystem(system, byref(ll)), "low level")
    check(low.FMOD_System_SetOutput(ll, c_int(OUTPUT_WAVWRITER_NRT)), "output")
    check(low.FMOD_System_SetSoftwareFormat(ll, c_int(48000), c_int(SPEAKERMODE_STEREO), c_int(0)), "format")
    check(
        studio.FMOD_Studio_System_Initialize(
            system,
            c_int(256),
            c_uint(STUDIO_INIT_ALLOW_MISSING_PLUGINS | STUDIO_INIT_SYNCHRONOUS_UPDATE),
            c_uint(0),
            c_char_p(out.encode()),
        ),
        "initialize",
    )
    for b in banks:
        bank = c_void_p()
        check(studio.FMOD_Studio_System_LoadBankFile(system, c_char_p(os.path.join(HERE, "banks", b).encode()), c_uint(0), byref(bank)), "bank " + b)
    desc = c_void_p()
    check(studio.FMOD_Studio_System_GetEvent(system, c_char_p(path.encode()), byref(desc)), "event " + path)
    inst = c_void_p()
    check(studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst)), "instance")
    for p in params:
        name, value = p.split("=", 1)
        check(studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(name.encode()), c_float(float(value))), "param " + name)
    check(studio.FMOD_Studio_EventInstance_Start(inst), "start")
    for _ in range(int(seconds * 48000 / DSP_BLOCK) + 1):
        check(studio.FMOD_Studio_System_Update(system), "update")
    check(studio.FMOD_Studio_System_Release(system), "release")
    print(f"rendered {path} -> {out} ({seconds} s)")


if __name__ == "__main__":
    main(sys.argv[1:])
