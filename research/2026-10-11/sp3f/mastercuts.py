"""List chores whose resources carry the master-cut flag (ChoreResource.mFlags & 0x4000).

Chore::Play (GameApp.exe 0x6eda60) calls 0x6ec000 unless its 7th argument is set; 0x6ec000
returns the embedded chore of the first resource with mFlags & 0x4000 (else the chore itself),
and that chore is what plays. This lists, per chore JSON (`mcsm json` output), each master cut:
its name, length, the nested original's block and Time keys (outer time -> original time),
and the agents/values the cut adds on top.

usage: python3 -I mastercuts.py <dir-or-chore-json>... [--detail] [--dump DIR]
  --dump DIR writes each master cut as a standalone chore JSON ({"root": <embedded Chore>})
  to DIR/<cut name>.chore.json, readable by sp3/scenario/chore_summary.py (keep DIR off-repo).
Research aid; prints game-derived summaries, keep the output off-repo.
"""
import json, os, sys


def walk(paths):
    for p in paths:
        if os.path.isdir(p):
            for dp, _, fs in os.walk(p):
                for f in sorted(fs):
                    if f.endswith('.chore.json'):
                        yield os.path.join(dp, f)
        else:
            yield p


def keys(cr, name):
    ca = cr.get('mControlAnimation') or {}
    for v in (ca.get('$extra') or {}).get('values', []):
        nm = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']['mName']
        if nm.get('name') == name:
            return [(round(s['mTime'], 4), s['mValue']) for s in v.get('mSamples', [])]
    return None


def main():
    argv = sys.argv[1:]
    dump = None
    if '--dump' in argv:
        k = argv.index('--dump'); dump = argv[k + 1]; del argv[k:k + 2]
    args = [a for a in argv if not a.startswith('--')]
    detail = '--detail' in argv
    n = 0
    for p in walk(args):
        r = json.load(open(p))['root']
        res = r['$extra']['resources']
        for i, cr in enumerate(res):
            if not (cr['mFlags'] & 0x4000):
                continue
            n += 1
            emb = (cr.get('$extra') or {}).get('embedded') or {}
            props = [q['value'] for q in (cr.get('mResourceProperties') or {}).get('props', []) if q['type'] == 'String']
            print(f"{r['mName']} len={r['mLength']:.3f}: res {i} flags=0x{cr['mFlags']:x} enabled={cr['mbEnabled']} "
                  f"-> '{emb.get('mName')}' len={emb.get('mLength', 0):.3f} flags={emb.get('mFlags')} props={props}")
            if not emb:
                continue
            if dump:
                os.makedirs(dump, exist_ok=True)
                json.dump({'root': emb}, open(os.path.join(dump, emb['mName'] + '.json'), 'w'), indent=1)
            er = emb['$extra']['resources']
            ag = emb['$extra']['agents']
            for j, c2 in enumerate(er):
                nm = c2['mResName'].get('name') or c2['mResName'].get('$sym')
                if nm == r['mName'] or (c2['mhObject'].get('file') == r['mName']):
                    blocks = [(round(b['mStartTime'], 4), round(b['mEndTime'], 4)) for b in c2['mBlocks']]
                    print(f"    original nested as res {j} flags=0x{c2['mFlags']:x} prio={c2['mPriority']} blocks={blocks} Time={keys(c2, 'Time')}")
            if detail:
                own = {}
                for a in ag:
                    for k in a['mResources']:
                        own.setdefault(k, []).append(a['mAgentName'])
                for j, c2 in enumerate(er):
                    nm = c2['mResName'].get('name') or c2['mResName'].get('$sym')
                    if nm == r['mName']:
                        continue
                    blocks = [(round(b['mStartTime'], 3), round(b['mEndTime'], 3)) for b in c2['mBlocks']]
                    print(f"    + res {j} {nm} agents={own.get(j)} flags=0x{c2['mFlags']:x} prio={c2['mPriority']} enabled={c2['mbEnabled']} blocks={blocks}")
    print(f'{n} master cuts')


if __name__ == '__main__':
    main()
