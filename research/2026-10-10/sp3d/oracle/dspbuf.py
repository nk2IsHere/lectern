# Prints FMOD 1.06's default DSP buffer and software format (what GameApp.exe gets: it never calls setDSPBufferSize).
import ctypes, os, sys
from ctypes import byref, c_void_p, c_uint, c_int
fmod = ctypes.WinDLL(r"C:\mcsm\fmod.dll")
sysp = c_void_p()
print("create", fmod.FMOD_System_Create(byref(sysp)))
bl, nb = c_uint(), c_int()
print("getDSPBufferSize", fmod.FMOD_System_GetDSPBufferSize(sysp, byref(bl), byref(nb)), bl.value, nb.value)
rate, mode, raw = c_int(), c_int(), c_int()
print("getSoftwareFormat", fmod.FMOD_System_GetSoftwareFormat(sysp, byref(rate), byref(mode), byref(raw)), rate.value, mode.value, raw.value)

# No crash dialog at exit (R6025 while FMOD's DLLs unload, 2026-11-01):
# leave without the interpreter's teardown once FMOD is released.
sys.stdout.flush()
sys.stderr.flush()
os._exit(0)
