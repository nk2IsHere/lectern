"""Summarize slice chore JSONs: resources (name, kind, priority, blocks, group include, look-at
props, control curves) and agents. usage: python3 -I choresum.py <chore.json>... [--curves]"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import la_symname as symname
T = symname.table()
def nm(s):
    if isinstance(s, dict):
        return s.get('name') or T.get(s.get('$sym', ''), s.get('$sym'))
    return s
def curves(ca):
    out = []
    ex = (ca or {}).get('$extra') or {}
    for v in ex.get('values', []):
        n = nm(v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']['mName'])
        smp = v.get('mSamples')
        if smp is None:
            out.append(f'{n}:<{v["$type"]}>'); continue
        ks = [(round(s['mTime'], 3), s['mValue'] if not isinstance(s['mValue'], dict) else '{..}', s.get('mTangentMode')) for s in smp]
        out.append(f'{n}:{ks}')
    return out
def propval(p):
    v = p['value']
    if isinstance(v, dict) and v.get('$type') == 'AnimOrChore':
        return (v['mhAnim'].get('file') or '') + (v['mhChore'].get('file') or '')
    if isinstance(v, dict) and 'mVal' in v: return v['mVal']
    if isinstance(v, list) and v and isinstance(v[0], dict) and 'mMaxLeftRight' in v[0]:
        return [(c['mMinLeftRight'], c['mMaxLeftRight'], c['mMinUp'], c['mMaxUp'], c['mLeftRightFixedOffsset'], c['mUpDownFixedOffsset']) for c in v]
    return json.dumps(v)[:200]
def main():
    show = '--curves' in sys.argv
    for f in [a for a in sys.argv[1:] if not a.startswith('--')]:
        r = json.load(open(f))['root']
        print(f'=== {r["mName"]} len={r["mLength"]} flags={r["mFlags"]} nres={r["mNumResources"]} nag={r["mNumAgents"]}')
        ex = r['$extra']
        for i, res in enumerate(ex['resources']):
            emb = (res.get('$extra') or {}).get('embeddedType') or ''
            h = res['mhObject']
            tgt = h.get('file') or emb or h.get('typeCrc')
            blocks = [(round(b['mStartTime'], 3), round(b['mEndTime'], 3)) for b in res['mBlocks']]
            gi = res['mResourceGroupInclude']['$map']
            gis = {nm(k) if not isinstance(k, str) else k: v for k, v in gi} if gi and isinstance(gi[0], list) else gi
            print(f'  [{i}] {nm(res["mResName"])} -> {tgt} pri={res["mPriority"]} fl={res["mFlags"]:#x} en={res["mbEnabled"]} agentRes={res["mbIsAgentResource"]} grp="{res["mResourceGroup"]}" blocks={blocks} len={res["mResLength"]}')
            if gis: print(f'       groupInclude={gis}')
            rp = res.get('mResourceProperties') or {}
            if rp.get('props'):
                print('       props(' + ','.join(p.get('file', '') for p in rp.get('parents', [])) + '): ' + '; '.join(f'{nm(p["key"])}={propval(p)}' for p in rp['props']))
            if show:
                for c in curves(res.get('mControlAnimation')): print('       ' + c[:600])
        for a in ex.get('agents', []):
            print('  agent', json.dumps(a)[:300])
if __name__ == '__main__':
    main()
