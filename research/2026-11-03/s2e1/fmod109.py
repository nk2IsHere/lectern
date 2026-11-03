"""FMOD 1.09.04 (S2's fmod64.dll / fmodstudio64.dll) from 64-bit Python under
Wine: the shared part of the render oracle's scripts (render_dsp.py,
render_event.py). Output is NOSOUND_NRT at 48 kHz stereo: every update mixes
one 1,024-frame block in the calling thread, and a capture DSP at the head of
the low-level master channel group keeps the final mix as float32, so renders
are exact and repeat run to run.
"""
import ctypes, os, struct, sys
from ctypes import (POINTER, byref, c_char, c_char_p, c_float, c_int, c_uint,
                    c_void_p)

HERE = os.path.dirname(os.path.abspath(__file__))
RATE = 48000
BLOCK = 1024
OUTPUT_NOSOUND_NRT = 4
OUTPUT_WAVWRITER_NRT = 5
SPEAKERMODE_STEREO = 3
CREATESAMPLE = 0x100
LOOP_NORMAL = 0x2
INIT_STREAM_FROM_UPDATE = 0x4
INIT_MIX_FROM_UPDATE = 0x8
DSP_HEAD = 0
DMX = 0.70710678
DSP_TAIL = -3

READ_CB = ctypes.CFUNCTYPE(c_int, c_void_p, POINTER(c_float), POINTER(c_float),
                           c_uint, c_int, POINTER(c_int))


class DspDescription(ctypes.Structure):
    # FMOD_DSP_DESCRIPTION (fmod_dsp.h, 1.09); trailing padding is zero, so a
    # longer struct than the DLL's is harmless.
    _fields_ = [("pluginsdkversion", c_uint), ("name", c_char * 32),
                ("version", c_uint), ("numinputbuffers", c_int),
                ("numoutputbuffers", c_int), ("create", c_void_p),
                ("release", c_void_p), ("reset", c_void_p), ("read", READ_CB),
                ("rest", c_void_p * 32)]


def check(r, what):
    if r != 0:
        raise RuntimeError(f"{what}: FMOD_RESULT {r}")


def low_dll():
    return ctypes.CDLL(os.path.join(HERE, "fmod64.dll"))


def studio_dll():
    return ctypes.CDLL(os.path.join(HERE, "fmodstudio64.dll"))


class Capture:
    """A read-callback DSP that copies its input through and keeps it."""

    def __init__(self, low, system):
        self.chunks = []
        self.channels = set()

        def read(state, inbuf, outbuf, length, inch, outch):
            n = length * inch
            ctypes.memmove(outbuf, inbuf, n * 4)
            outch[0] = inch
            self.channels.add(inch)
            self.chunks.append((inch, ctypes.string_at(inbuf, n * 4)))
            return 0

        self._cb = READ_CB(read)
        d = DspDescription()
        d.name = b"mcsm capture"
        d.numinputbuffers = 1
        d.numoutputbuffers = 1
        d.read = self._cb
        self.dsp = c_void_p()
        last = None
        for v in (110, 109, 108, 107):
            d.pluginsdkversion = v
            last = low.FMOD_System_CreateDSP(system, byref(d), byref(self.dsp))
            if last == 0:
                break
        check(last, "capture dsp")
        cg = c_void_p()
        check(low.FMOD_System_GetMasterChannelGroup(system, byref(cg)), "master group")
        check(low.FMOD_ChannelGroup_AddDSP(cg, c_int(DSP_HEAD), self.dsp), "add capture")

    def clear(self):
        self.chunks = []

    def raw(self, n):
        """The captured blocks with n channels (fewer are zero-padded)."""
        out = bytearray()
        for ch, data in self.chunks:
            f = struct.unpack(f"<{len(data) // 4}f", data)
            for i in range(0, len(f), ch):
                fr = list(f[i:i + ch])[:n]
                out += struct.pack(f"<{n}f", *(fr + [0.0] * (n - len(fr))))
        return bytes(out)

    def stereo(self):
        """The captured blocks as interleaved stereo float32 bytes."""
        out = bytearray()
        for ch, data in self.chunks:
            if ch == 2:
                out += data
            elif ch == 6:
                # The output stage's 5.1 -> stereo downmix: L = FL + a·C +
                # a·SL, R = FR + a·C + a·SR, LFE dropped (measured: dmx_* renders)
                f = struct.unpack(f"<{len(data) // 4}f", data)
                for i in range(0, len(f), 6):
                    c = DMX * f[i + 2]
                    out += struct.pack("<2f", f[i] + c + DMX * f[i + 4], f[i + 1] + c + DMX * f[i + 5])
            else:
                f = struct.unpack(f"<{len(data) // 4}f", data)
                for i in range(0, len(f), ch):
                    out += struct.pack("<2f", f[i], f[i + 1] if ch > 1 else f[i])
        return bytes(out)


def write_wav(path, data, channels=2, rate=RATE):
    """float32 WAV; six channels are tagged 5.1 (WAVE_FORMAT_EXTENSIBLE, mask
    0x3F: FL FR C LFE SL SR), so FMOD reads them as 5.1, not raw."""
    with open(path, "wb") as f:
        if channels == 6:
            fmt = struct.pack("<HHIIHHHHI", 0xFFFE, channels, rate, rate * channels * 4,
                              channels * 4, 32, 22, 32, 0x3F)
            # KSDATAFORMAT_SUBTYPE_IEEE_FLOAT
            fmt += bytes.fromhex("0300000000001000800000aa00389b71")
        else:
            fmt = struct.pack("<HHIIHH", 3, channels, rate, rate * channels * 4, channels * 4, 32)
        f.write(b"RIFF" + struct.pack("<I", 20 + len(fmt) + len(data)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<I", len(fmt)) + fmt)
        f.write(b"data" + struct.pack("<I", len(data)) + data)


def low_system(low, channels=64, flags=0):
    """A low-level system in NRT mode, with its capture."""
    sys_ = c_void_p()
    check(low.FMOD_System_Create(byref(sys_)), "create")
    v = c_uint()
    check(low.FMOD_System_GetVersion(sys_, byref(v)), "version")
    check(low.FMOD_System_SetOutput(sys_, c_int(OUTPUT_NOSOUND_NRT)), "output")
    check(low.FMOD_System_SetSoftwareFormat(sys_, c_int(RATE), c_int(SPEAKERMODE_STEREO), c_int(0)), "format")
    check(low.FMOD_System_SetDSPBufferSize(sys_, c_uint(BLOCK), c_int(4)), "dsp buffer")
    return sys_, v.value


def run_main(main):
    # No dialogs: Windows error boxes off, and the process leaves without the
    # interpreter's teardown once the script has written its results (FMOD's
    # DLLs crashed python.exe at unload in the 1.06 oracle).
    ctypes.windll.kernel32.SetErrorMode(0x8003)
    code = 0
    try:
        main(sys.argv[1:])
    except BaseException:
        import traceback
        traceback.print_exc()
        code = 1
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(code)


def opts(argv, name):
    return [a[len(name) + 3:] for a in argv if a.startswith("--" + name + "=")]


# FMOD_ADVANCEDSETTINGS on x64 in 1.09: 120 bytes is the largest cbSize the DLL
# accepts, and the fields read back as fmod.h lays them out (HRTF angles at
# 56, the mixer stack size at 104, the resampler at 108); randomSeed is last.
ADV_SIZE = 120
ADV_SEED = 116


def set_seed(low, system, seed):
    """Seeds FMOD's random generators (multi picks, modulators, scatterers)."""
    buf = (ctypes.c_ubyte * ADV_SIZE)()
    struct.pack_into("<i", buf, 0, ADV_SIZE)
    check(low.FMOD_System_GetAdvancedSettings(system, buf), "get advanced")
    struct.pack_into("<I", buf, ADV_SEED, seed & 0xFFFFFFFF)
    check(low.FMOD_System_SetAdvancedSettings(system, buf), "set advanced")
