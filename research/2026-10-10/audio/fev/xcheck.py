"""Semantic cross-checks over the per-bank *.events.json (scratchpad only)."""
import json, glob, sys, re, os
from collections import Counter
d0 = sys.argv[1]
def norm(s):
    s = re.sub(r'\s*\{[0-9a-f-]{36}\}$', '', s)
    return re.sub(r'[^a-z0-9]', '', s.lower())
name_rel = Counter(); ex_match = []; ex_miss = []
bars = Counter(); bar_ex = []
multi_ex = []
for f in sorted(glob.glob(os.path.join(d0, '*.events.json'))):
    d = json.load(open(f))
    for e in d['events']:
        if e['kind'] != 'event' or 'timeline' not in e:
            continue
        tl = e['timeline']
        ins = tl['instruments']
        psheet = [x for p in e['parameters'] for x in p['instruments']]
        leaf = e['path'].rsplit('/', 1)[-1]
        if len(ins) == 1 and not psheet and ins[0]['instrument']['kind'] == 'single' and not tl['transitions']:
            w = ins[0]['instrument']['waveform']
            a, b = norm(leaf), norm(w['name'])
            rel = 'equal' if a == b else 'one contains the other' if (a in b or b in a) else 'different'
            name_rel[rel] += 1
            if rel == 'equal' and len(ex_match) < 3:
                ex_match.append((os.path.basename(f), e['path'], w['name'], w['subsound'], ins[0]['start'], ins[0]['length'], w['frames']))
            if rel == 'different' and len(ex_miss) < 5:
                ex_miss.append((e['path'], w['name']))
        if (len(ins) == 1 and ins[0]['instrument']['kind'] == 'multi' and len(multi_ex) < 2 and 'multi' in leaf.lower()):
            pl = ins[0]['instrument']['playlist']
            multi_ex.append((e['path'], pl['play_mode'], [(x['weight'], x['instrument'].get('waveform', {}).get('name')) for x in pl['entries']]))
        # music: loop / transition boundaries in bars at 48 kHz using the timeline's tempo marker
        if tl['tempo_markers']:
            tm = tl['tempo_markers'][0]
            beats_per_bar = tm['time_signature'] & 0xffffffff
            bar = 48000.0 * 60.0 / tm['tempo'] * beats_per_bar
            pts = []
            for t in tl['transitions']:
                if t['kind'] == 'loop':
                    pts += [('loop_start', t['destination_position']), ('loop_end', t['start'])]
                else:
                    if t['start'] != t['end']:
                        pts += [('region_start', t['start']), ('region_end', t['end'])]
            for m in tl['markers']:
                if m['name']:
                    pts.append(('marker:' + m['name'], m['position']))
            for k, pos in pts:
                if pos is None:
                    continue
                nb = (pos - tm['position']) / bar
                whole = abs(nb - round(nb)) < 0.002
                bars[(k.split(':')[0], whole)] += 1
            if len(bar_ex) < 4 and any(t['kind'] == 'loop' for t in tl['transitions']):
                bar_ex.append((e['path'], tm['tempo'], [(k, pos, round((pos - tm['position']) / bar, 4)) for k, pos in pts if pos is not None][:6]))
print('one-single-waveform events: event leaf vs sample name (normalised):', dict(name_rel))
for x in ex_match: print('   match', x)
for x in ex_miss: print('   differ', x)
print('music boundaries on whole bars (kind, whole):', dict(sorted(bars.items())))
for x in bar_ex: print('   ', x)
for x in multi_ex: print('   multi', x)
