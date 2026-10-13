import ctypes, os, struct
from ctypes import byref, c_int, c_uint, c_void_p
D = r'C:\mcsm'
low = ctypes.WinDLL(os.path.join(D, 'fmod.dll')); studio = ctypes.WinDLL(os.path.join(D, 'fmodstudio.dll'))
s = c_void_p(); print('create', studio.FMOD_Studio_System_Create(byref(s), c_uint(0x10602)))
ll = c_void_p(); studio.FMOD_Studio_System_GetLowLevelSystem(s, byref(ll))
low.FMOD_System_SetOutput(ll, c_int(2))
print('init', studio.FMOD_Studio_System_Initialize(s, c_int(256), c_uint(0x2), c_uint(0), None))
sz, unit = c_uint(), c_uint()
print('streambuffer', low.FMOD_System_GetStreamBufferSize(ll, byref(sz), byref(unit)), sz.value, unit.value)
for cb in range(16, 160, 4):
    buf = ctypes.create_string_buffer(cb); struct.pack_into('<i', buf, 0, cb)
    r = low.FMOD_System_GetAdvancedSettings(ll, buf)
    if r == 0:
        print('advanced cbsize', cb, struct.unpack('<%di' % (cb // 4), buf.raw))
        print('as floats', struct.unpack('<%df' % (cb // 4), buf.raw))
bl, nb = c_uint(), c_int()
print('dspbuf', low.FMOD_System_GetDSPBufferSize(ll, byref(bl), byref(nb)), bl.value, nb.value)
