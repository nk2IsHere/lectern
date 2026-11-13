# rand_compare.py <exe events.jsonl> <port random.jsonl>: the Lua generator's
# draws of the exe's reference (RAND_LUA's `random` events) against the
# port's (debug_run.dart --log-random), in order, to the first difference
# of call site, arguments or result; the exe's hook misses a new state's
# first frame, so a port draw the exe lacks before the exe's first is named.
import json, sys

def site(s):
    return s.replace('\\', '/').split('/')[-1].lower()

exe = []
for l in open(sys.argv[1]):
    try:
        j = json.loads(l)
    except ValueError:
        continue
    if j.get('type') == 'random':
        exe.append((j.get('fn'), site(j.get('site', '?')), j.get('args'), j.get('r'), j.get('t', j.get('time'))))
port = []
for l in open(sys.argv[2]):
    j = json.loads(l)
    if j['fn'] == 'RandomSeed':
        continue
    port.append((j['fn'], site(j['site']), j['args'], j['r'], j['t']))
print(f'exe {len(exe)} draws, port {len(port)}')
for i in range(max(len(exe), len(port))):
    e = exe[i] if i < len(exe) else None
    p = port[i] if i < len(port) else None
    same = e and p and e[0] == p[0] and e[1] == p[1] and [float(x) for x in (e[2] or [])] == [float(x) for x in (p[2] or [])] and abs(float(e[3]) - float(p[3])) < 1e-6
    print(('   ' if same else '!! ') + f'{i:3d} exe {e} | port {p}')
    if not same:
        break
