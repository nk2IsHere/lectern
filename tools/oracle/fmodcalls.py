"""Names the events in a vm/fmodcalls.cdb log and prints the exe's FMOD calls
as a timeline (seconds from the first line, 15.625 ms ticks), with repeated
equal volumes and parameters left out.

usage: python3 fmodcalls.py <fmodcalls.log> <slice dir> [--all]

Event GUIDs come from the channel play path's getEventByID (GE, keyed by the
channel); an instance belongs to the channel of the createInstance before its
start (CI's out pointer is channel + 0xd8).
"""
import glob, json, struct, sys


def guid(d):
    a, b, c, e = [int(x, 16) for x in d]
    by = struct.pack('<I', c) + struct.pack('<I', e)
    return '%08x-%04x-%04x-%s-%s' % (a, b & 0xffff, b >> 16, by[:2].hex(), by[2:].hex())


def f32(h):
    return struct.unpack('<f', struct.pack('<I', int(h, 16)))[0]


def main(argv):
    log, slice_dir = argv[0], argv[1]
    names = {}
    for f in glob.glob(slice_dir + '/audio/banks/*/events.json'):
        for e in json.load(open(f))['events']:
            if e.get('path'):
                names[e['guid']] = e['path']
    chan, inst, last_ci, last_gp, t0 = {}, {}, None, None, None
    seen = {}
    for line in open(log, errors='replace'):
        p = line.split()
        if not p or p[0] not in ('GE', 'CI', 'ST', 'VOL', 'GP', 'SV', 'STOP', 'PAUSE', 'P3', 'FADER', 'BMUTE'):
            continue
        k, t = p[0], int(p[1])
        t0 = t0 or t
        ts = (t - t0) * 0.015625
        kv = {x.split('=')[0]: x.split('=', 1)[1] for x in p[2:] if '=' in x}
        name = lambda i: inst.get(i, i)
        out = None
        if k == 'GE':
            g = guid([kv['g']] + p[4:7])
            chan[kv['chan']] = names.get(g, g)
        elif k == 'CI':
            last_ci = '%08x' % (int(kv['out'], 16) - 0xd8)
        elif k == 'ST':
            inst[kv['inst']] = chan.get(last_ci, '?' + str(last_ci))
            out = ('start', inst[kv['inst']], '')
        elif k == 'VOL':
            out = ('vol', name(kv['inst']), round(f32(kv['v']), 4))
        elif k == 'GP':
            last_gp = (kv['inst'], kv['name'])
        elif k == 'SV' and last_gp:
            out = ('param', name(last_gp[0]) + ' :' + last_gp[1], round(f32(kv['v']), 3))
        elif k == 'STOP':
            out = ('stop', name(kv['inst']), kv['mode'])
        elif k == 'PAUSE':
            out = ('pause', name(kv['inst']), kv['v'])
        elif k == 'FADER':
            out = ('fader', kv['bus'], round(f32(kv['v']), 4))
        if out is None:
            continue
        if out[0] in ('vol', 'param', 'pause') and '--all' not in argv:
            if seen.get(out[:2]) == out[2]:
                continue
            seen[out[:2]] = out[2]
        print('%8.2f %-6s %s %s' % (ts, *out))


if __name__ == '__main__':
    main(sys.argv[1:])
