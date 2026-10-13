# Scratch: start-latency of an event without preloaded sample data, FMOD 1.06.02, game-like init
# (async Studio, stream thread, real-time WAVWRITER). usage: latency.py <out.wav> <event> <preload 0|1> <bank>...
import ctypes, os, sys, time
from ctypes import byref, c_char_p, c_int, c_uint, c_void_p
D = r'C:\mcsm'
out, path, preload, banks = sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[4:]
low = ctypes.WinDLL(os.path.join(D, 'fmod.dll')); studio = ctypes.WinDLL(os.path.join(D, 'fmodstudio.dll'))
def check(r, w):
    if r: raise RuntimeError(f'{w}: {r}')
s = c_void_p(); check(studio.FMOD_Studio_System_Create(byref(s), c_uint(0x10602)), 'create')
ll = c_void_p(); check(studio.FMOD_Studio_System_GetLowLevelSystem(s, byref(ll)), 'll')
check(low.FMOD_System_SetOutput(ll, c_int(3)), 'output')  # WAVWRITER (real time)
check(low.FMOD_System_SetSoftwareFormat(ll, c_int(48000), c_int(3), c_int(0)), 'fmt')
check(studio.FMOD_Studio_System_Initialize(s, c_int(256), c_uint(0x2), c_uint(0), c_char_p(out.encode())), 'init')
t0 = time.perf_counter()
for b in banks:
    bk = c_void_p(); check(studio.FMOD_Studio_System_LoadBankFile(s, c_char_p(os.path.join(D, 'banks', b).encode()), c_uint(0), byref(bk)), b)
desc = c_void_p(); check(studio.FMOD_Studio_System_GetEvent(s, c_char_p(path.encode()), byref(desc)), 'event')
st = c_int()
if preload:
    check(studio.FMOD_Studio_EventDescription_LoadSampleData(desc), 'lsd')
def frame():
    check(studio.FMOD_Studio_System_Update(s), 'update'); time.sleep(1 / 60)
while time.perf_counter() - t0 < 3.0: frame()
studio.FMOD_Studio_EventDescription_GetSampleLoadingState(desc, byref(st)); print('loading state before start', st.value)
inst = c_void_p(); check(studio.FMOD_Studio_EventDescription_CreateInstance(desc, byref(inst)), 'ci')
for kv in filter(None, os.environ.get('PARAMS', '').split(';')):
    k, v = kv.split('=')
    print('param', k, studio.FMOD_Studio_EventInstance_SetParameterValue(inst, c_char_p(k.encode()), ctypes.c_float(float(v))))
check(studio.FMOD_Studio_EventInstance_Start(inst), 'start')
ts = time.perf_counter(); print(f'start_wall={ts - t0:.4f}')
last = None
while time.perf_counter() - ts < float(os.environ.get("DUR", "6")):
    check(studio.FMOD_Studio_System_Update(s), 'update')
    ps, pos, ls = c_int(), c_int(), c_int()
    studio.FMOD_Studio_EventInstance_GetPlaybackState(inst, byref(ps)); studio.FMOD_Studio_EventInstance_GetTimelinePosition(inst, byref(pos))
    studio.FMOD_Studio_EventDescription_GetSampleLoadingState(desc, byref(ls))
    cur = (ps.value, ls.value)
    if cur != last or pos.value < 300 and pos.value % 50 < 17 or 55500 < pos.value < 56800 or pos.value < 600 and time.perf_counter() - ts > 50:
        print(f't={time.perf_counter() - ts:.4f} state={ps.value} load={ls.value} timeline_ms={pos.value}')
        last = cur
    time.sleep(1 / 60)
check(studio.FMOD_Studio_System_Release(s), 'release')
print('done')
