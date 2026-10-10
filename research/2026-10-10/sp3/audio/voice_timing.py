"""Voice-line timing cross-check for a converted slice (SP3 audio research, 2026-10-10).

usage: python3 -I voice_timing.py <slice dir> <sound_census.json> <out.json>

For every chore LanguageRes resource: landb entry -> voice wav / lipsync anm (honouring the
entry's own mhVoiceData / mhAnimation handles) -> manifest numSamples/rate and anm length.
Compares wav duration, anm length, ChoreResource.mResLength and block length; reports the
speaker agent(s), the Time/contribution curves and the landb flags. Game-derived output.
"""
import json, os, sys, glob, collections

SLICE, CENSUS, OUT = sys.argv[1:4]
man = json.load(open(os.path.join(SLICE, 'manifest.json')))
voice = {a['source'].lower(): a for a in man['assets'] if a['kind'] == 'voice'}
anm_len = {}
for f in glob.glob(os.path.join(SLICE, 'animations/*/*.json')):
    b = os.path.basename(f)[:-5]
    if b.isdigit():
        anm_len[b + '.anm'] = (json.load(open(f))['length'], f.split('/')[-2])

landb = {}
for f in glob.glob(os.path.join(SLICE, 'json/landb/*.json')):
    for k, v in json.load(open(f))['root']['mLanguageResources']['$map']:
        landb[v['mResName']['$sym']] = v

cen = json.load(open(CENSUS))
rows = []
for r in cen['langres']:
    e = landb.get(r['sym'])
    row = {'chore': r['file'], 'where': r['where'], 'agents': r['agents'], 'enabled': r['enabled'],
           'choreFlags': r['flags'], 'blocks': r['blocks'], 'resLength': r['resLength']}
    if e is None:
        row['problem'] = 'no landb entry'
        rows.append(row)
        continue
    wav = e['mhVoiceData'].get('file') or '%d.wav' % e['mID']
    anm = e['mhAnimation'].get('file') or '%d.anm' % e['mID']
    row.update(id=e['mID'], speaker=e['mResolvedLocalData']['mPrefix'], landbFlags=e['mFlags'],
               lengthOverride=e['mLengthOverride'], wav=wav, anm=anm,
               text=e['mResolvedLocalData']['mText'][:80])
    v = voice.get(wav.lower())
    if v:
        row['wavSeconds'] = v['numSamples'] / v['rate']
        row['rate'] = v['rate']
        row['trailingBytes'] = v['trailingBytes']
    if anm in anm_len:
        row['anmSeconds'], row['anmSkeleton'] = anm_len[anm]
    ctl = dict((n, s) for n, s in r['controls'])
    row['time'] = ctl.get('Time')
    row['contribution'] = ctl.get('contribution')
    row['langresVolume'] = ctl.get('LangRes Volume')
    rows.append(row)

json.dump(rows, open(OUT, 'w'), indent=1)

# summary
def close(a, b, eps=0.002):
    return a is not None and b is not None and abs(a - b) <= eps

n = len(rows)
have = [r for r in rows if 'wavSeconds' in r]
print('langres resources', n, 'with wav', len(have), 'with anm', sum('anmSeconds' in r for r in rows))
print('resLength == wav duration (+-2ms):', sum(close(r['resLength'], r['wavSeconds']) for r in have))
print('resLength == anm length (+-2ms):', sum(close(r['resLength'], r.get('anmSeconds')) for r in have))
print('anm length == wav duration (+-2ms):', sum(close(r.get('anmSeconds'), r['wavSeconds']) for r in have))
d = [r['resLength'] - r['wavSeconds'] for r in have]
print('resLength - wav: min %.4f max %.4f' % (min(d), max(d)))
d = [r['anmSeconds'] - r['wavSeconds'] for r in have if 'anmSeconds' in r]
print('anm - wav: min %.4f max %.4f' % (min(d), max(d)))
bl = [(b[1] - b[0]) - r['resLength'] for r in have for b in r['blocks']]
print('block length - resLength: min %.4f max %.4f; blocks scale', min(bl), max(bl),
      collections.Counter(b[3] for r in rows for b in r['blocks']), 'loop', collections.Counter(b[2] for r in rows for b in r['blocks']))
print('blocks per res', collections.Counter(len(r['blocks']) for r in rows))
print('Time curves', collections.Counter(json.dumps(r['time']) for r in rows).most_common(3))
print('rates', collections.Counter(r.get('rate') for r in rows))
print('speaker vs agents', collections.Counter((r.get('speaker'), tuple(r['agents'])) for r in rows).most_common(20))
print('no anm', [(r.get('id'), r.get('speaker'), r.get('landbFlags')) for r in rows if 'anmSeconds' not in r])
print('landb flags', collections.Counter(r.get('landbFlags') for r in rows))
print('problems', [r for r in rows if 'problem' in r][:5])
