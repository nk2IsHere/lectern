# Census of a slice's chores (typed JSON from `mcsm slice`), for SP3 runtime design.
# usage: python3 -I census.py <slice>/json/chore <out.json> [<slice>/json/dlog] [<slice>/json/prop]
# Prints a text summary; writes a detailed JSON census. Contains no game data.
import sys, os, json, collections, math

KIND = {
    '774cfa08ca715d06': 'Animation', '72b05ee52ab65857': 'Chore', '3be17704e64cebda': 'LanguageRes',
    '809da55341ab9e70': 'SoundEventData', 'bc6b9f28cc33a947': 'Procedural_LookAt',
    'f9f4a9c47b852d14': 'SoundEventSnapshotData',
}
C = collections.Counter
def sname(s):
    if s is None: return None
    return s.get('name') or s.get('$sym')

def kind_of(r):
    if r['mbIsAgentResource']: return 'AgentTrack'
    h = r.get('mhObject')
    if not h: return 'Null'
    return KIND.get(h.get('typeCrc'), 'type:' + str(h.get('typeCrc')))

def values(anim):
    ex = (anim or {}).get('$extra') or {}
    out = []
    for v, fl in zip(ex.get('values', []), ex.get('valueFlags', [])):
        b = v
        while 'Baseclass_AnimatedValueInterface<T>' in b or 'Baseclass_AnimationValueInterfaceBase' in b:
            b = b.get('Baseclass_AnimatedValueInterface<T>') or b.get('Baseclass_AnimationValueInterfaceBase')
        name = sname(b.get('mName')) if isinstance(b, dict) else None
        out.append((name, fl, v.get('$type'), v.get('mSamples', []), v))
    return out

def trivial_time(samples, length):
    # identity: Time curve value 0 at t=0 ... 1 at t=len, linear (normalised resource time)
    if len(samples) != 2: return False
    a, b = samples
    return abs(a['mTime']) < 1e-4 and abs(a['mValue']) < 1e-6 and abs(b['mValue'] - 1) < 1e-6 and abs(b['mTime'] - length) < 1e-3

def const(samples, val):
    return all(isinstance(s['mValue'], (int, float)) and abs(s['mValue'] - val) < 1e-6 for s in samples)

class Census:
    def __init__(s):
        s.n = C(); s.kinds = C(); s.kinds_top = C()
        s.pri = collections.defaultdict(C); s.rflags = collections.defaultdict(C)
        s.blocks = collections.defaultdict(C); s.curves = collections.defaultdict(C)
        s.curve_nontriv = collections.defaultdict(C); s.curve_samples = collections.defaultdict(C)
        s.tangents = collections.defaultdict(C)
        s.track_keys = C(); s.track_types = C(); s.track_flags = C(); s.track_samples = C()
        s.track_values = collections.defaultdict(C)
        s.rgi = C(); s.rgi_vals = collections.defaultdict(C); s.rgi_sets = C()
        s.rprops = C(); s.rparents = C(); s.rgroup = C()
        s.chore_flags = C(); s.agent_flags = C(); s.attach = C(); s.aabind = C(); s.rule = C()
        s.nopose = C(); s.enabled = C(); s.aastatus = C()
        s.examples = collections.defaultdict(list)
        s.chores = []
        s.walkpaths = 0
        s.agent_names = C()
        s.cvflags = collections.defaultdict(C)
        s.res_len_vs_block = C()
        s.time_curve_shapes = C()

    def ex(s, key, val, k=8):
        if len(s.examples[key]) < k: s.examples[key].append(val)

    def chore(s, ch, file, depth=0, path=''):
        R = ch; X = R['$extra']; res = X['resources']; ags = X['agents']
        L = R['mLength']
        s.chore_flags[R['mFlags']] += 1
        s.walkpaths += len(R['mWalkPaths'].get('$map', []))
        info = dict(file=file, name=R['mName'], depth=depth, length=L, flags=R['mFlags'], nres=len(res), nagents=len(ags),
                    scene=R['mChoreSceneFile'], kinds=C(), embedded=[], nested=[], agents=[a['mAgentName'] for a in ags],
                    unowned=0, loops=0, maxEnd=0.0, tracks=C())
        owned = set()
        for a in ags:
            owned.update(a['mResources'])
            s.agent_names[a['mAgentName']] += 1
            s.agent_flags[a['mFlags']] += 1
            at = a['mAttachment']
            if at['mbDoAttach']:
                s.attach['doAttach'] += 1
                s.ex('attach', (file, a['mAgentName'], at['mAttachTo'], at['mAttachToNode'], at['mbAttachPreserveWorldPos'], at['mbLeaveAttachedWhenComplete']))
            if a['mAABinding']['mActorName']: s.aabind[a['mAABinding']['mActorName']] += 1
            rl = a['mAgentEnabledRule']
            nonempty = any(rl[g]['mItems'].get('$map') or rl[g]['mLogicGroups'] for g in ('mConditions', 'mActions', 'mElse'))
            s.rule['nonempty' if nonempty else 'empty'] += 1
            if nonempty: s.ex('rule', (file, a['mAgentName']))
        for i, r in enumerate(res):
            k = kind_of(r)
            s.kinds[k] += 1; info['kinds'][k] += 1
            if depth == 0: s.kinds_top[k] += 1
            if i not in owned: info['unowned'] += 1; s.n['unowned:' + k] += 1
            s.pri[k][r['mPriority']] += 1
            s.rflags[k][r['mFlags']] += 1
            s.nopose[(k, r['mbNoPose'])] += 1
            s.enabled[(k, r['mbEnabled'])] += 1
            s.aastatus[r['mAAStatus']] += 1
            if r['mResourceGroup']: s.rgroup[r['mResourceGroup']] += 1
            rg = r['mResourceGroupInclude'].get('$map', [])
            if rg:
                s.rgi_sets[(k, tuple(sorted((g, v) for g, v in rg)))] += 1
                for g, v in rg: s.rgi[(k, g)] += 1; s.rgi_vals[g][v] += 1
            rp = r['mResourceProperties']
            for p in rp.get('parents', []): s.rparents[(k, p.get('file') or p.get('$handle'))] += 1
            for p in rp.get('props', []): s.rprops[(k, sname(p['key']), p['type'])] += 1
            # blocks
            bl = r['mBlocks']
            s.blocks[k]['n=%d' % len(bl)] += 1
            for b in bl:
                if b['mbLoopingBlock']: s.blocks[k]['loop'] += 1; info['loops'] += 1
                if abs(b['mScale'] - 1) > 1e-6: s.blocks[k]['scale!=1'] += 1; s.ex('scale:' + k, (file, sname(r['mResName']), b['mScale']))
                if b['mEndTime'] > L + 1e-3: s.blocks[k]['end>len'] += 1; s.ex('end>len:' + k, (file, sname(r['mResName']), b['mEndTime'], L))
                if b['mStartTime'] < -1e-6: s.blocks[k]['start<0'] += 1; s.ex('start<0:' + k, (file, sname(r['mResName']), b['mStartTime']))
                if b['mEndTime'] < b['mStartTime']: s.blocks[k]['end<start'] += 1
                info['maxEnd'] = max(info['maxEnd'], b['mEndTime'])
                bl_len = (b['mEndTime'] - b['mStartTime'])
                rl = r['mResLength']
                if k in ('Animation', 'Chore', 'LanguageRes') and not b['mbLoopingBlock']:
                    if rl <= 0: s.res_len_vs_block[(k, 'resLen<=0')] += 1
                    else:
                        ratio = bl_len * b['mScale'] / rl
                        tag = 'eq' if abs(ratio - 1) < 1e-3 else ('shorter' if ratio < 1 else 'longer')
                        s.res_len_vs_block[(k, tag)] += 1
                        if tag != 'eq': s.ex('blk%s:%s' % (tag, k), (file, sname(r['mResName']), round(bl_len, 4), b['mScale'], round(rl, 4)))
                if k in ('Animation', 'Chore') and b['mbLoopingBlock']:
                    if rl > 0: s.res_len_vs_block[(k, 'loop x%.2f' % (bl_len / rl if bl_len / rl < 20 else 20))] += 0
            sbl = sorted((b['mStartTime'], b['mEndTime']) for b in bl)
            for a, b in zip(sbl, sbl[1:]):
                if b[0] < a[1] - 1e-4: s.blocks[k]['overlap'] += 1; s.ex('overlap:' + k, (file, sname(r['mResName']), sbl))
            if len(bl) > 1: s.ex('multiblock:' + k, (file, sname(r['mResName']), [(round(x['mStartTime'], 3), round(x['mEndTime'], 3), x['mbLoopingBlock'], x['mScale']) for x in bl]), 4)
            # control curves
            for name, fl, typ, samples, v in values(r['mControlAnimation']):
                s.cvflags[(k, name)][hex(fl)] += 1
                if k == 'AgentTrack':
                    s.track_keys[name] += 1; s.track_types[(name, typ)] += 1; s.track_flags[(name, hex(fl))] += 1
                    s.track_samples[name] += len(samples)
                    info['tracks'][name] += 1
                    for sm in samples:
                        val = sm['mValue']
                        if isinstance(val, dict): val = json.dumps(val, sort_keys=True)[:120]
                        elif isinstance(val, float): val = round(val, 4)
                        if len(s.track_values[name]) < 60: s.track_values[name][str(val)] += 1
                        s.tangents['track:' + str(typ)][sm.get('mTangentMode')] += 1
                    continue
                s.curves[k][name] += 1
                s.curve_samples[k][(name, min(len(samples), 6))] += 1
                for sm in samples: s.tangents[(k, name)][(sm.get('mTangentMode'), sm.get('mbInterpolateToNextKey'))] += 1
                if name == 'Time':
                    # Time curve: is it the identity ramp 0->1 over the resource's block?
                    shape = 'empty' if not samples else ('ramp0to1' if (len(samples) == 2 and abs(samples[0]['mValue']) < 1e-6 and abs(samples[1]['mValue'] - 1) < 1e-6) else ('n=%d' % len(samples)))
                    s.time_curve_shapes[(k, shape)] += 1
                    if shape == 'ramp0to1' and bl:
                        b0 = bl[0]
                        same = abs(samples[0]['mTime'] - b0['mStartTime']) < 1e-3 and abs(samples[1]['mTime'] - b0['mEndTime']) < 1e-3
                        s.time_curve_shapes[(k, 'ramp-matches-block' if same else 'ramp-differs-block')] += 1
                        if not same: s.ex('timeramp-differs:' + k, (file, sname(r['mResName']), [(round(x['mTime'], 3), x['mValue']) for x in samples], [(round(x['mStartTime'], 3), round(x['mEndTime'], 3)) for x in bl]), 6)
                    elif samples and shape != 'ramp0to1':
                        s.ex('time-nontrivial:' + k, (file, sname(r['mResName']), [(round(x['mTime'], 3), round(x['mValue'], 4)) for x in samples][:8], [(round(x['mStartTime'], 3), round(x['mEndTime'], 3)) for x in bl]), 8)
                    if samples and shape != 'ramp0to1': s.curve_nontriv[k]['Time'] += 1
                elif name == 'contribution':
                    if samples and not const(samples, 1.0):
                        s.curve_nontriv[k]['contribution'] += 1
                        s.ex('contrib:' + k, (file, sname(r['mResName']), [(round(x['mTime'], 3), round(x['mValue'], 3)) for x in samples][:8], [(round(x['mStartTime'], 3), round(x['mEndTime'], 3)) for x in bl]), 8)
                    if samples and const(samples, 0.0): s.curve_nontriv[k]['contribution==0'] += 1
                elif name == 'additive':
                    if samples and not const(samples, 0.0):
                        s.curve_nontriv[k]['additive'] += 1
                        s.ex('additive:' + k, (file, sname(r['mResName']), [(round(x['mTime'], 3), round(x['mValue'], 3)) for x in samples][:8]), 6)
                else:
                    if samples: s.curve_nontriv[k][name] += 1
            # nested
            if k == 'Chore':
                remap = None
                for p in rp.get('props', []):
                    if sname(p['key']) in ('d3f307f7bc0feea8', 'Chore- Agent Name Remap'):
                        remap = p['value']
                if r['mbEmbedded']:
                    emb = r['$extra']['embedded']
                    info['embedded'].append(dict(name=emb['mName'], flags=emb['mFlags'], length=emb['mLength'], owned=i in owned, remap=remap, blocks=[(b['mStartTime'], b['mEndTime'], b['mbLoopingBlock'], b['mScale']) for b in bl]))
                    s.chore(emb, file, depth + 1, path + '/' + emb['mName'])
                else:
                    info['nested'].append(dict(file=(r['mhObject'] or {}).get('file') or sname(r['mResName']), owned=i in owned, remap=remap, pri=r['mPriority'], blocks=[(round(b['mStartTime'], 3), round(b['mEndTime'], 3), b['mbLoopingBlock'], b['mScale']) for b in bl]))
        s.chores.append(info)


def main():
    cdir, out = sys.argv[1], sys.argv[2]
    cs = Census()
    files = sorted(f for f in os.listdir(cdir) if f.endswith('.json'))
    for f in files:
        d = json.load(open(os.path.join(cdir, f)))
        cs.chore(d['root'], f[:-5])
    top = [c for c in cs.chores if c['depth'] == 0]
    emb = [c for c in cs.chores if c['depth'] > 0]
    # nesting depth through files
    byname = {c['name'].lower(): c for c in top}
    def depth(c, seen=()):
        best = 0
        for n in c['nested']:
            fn = (n['file'] or '').lower()
            if fn in byname and fn not in seen:
                best = max(best, 1 + depth(byname[fn], seen + (fn,)))
        return best
    nest_depth = C(depth(c) for c in top)
    P = print
    P('chore files', len(files), 'top-level', len(top), 'embedded chores', len(emb))
    P('chore mFlags', dict(cs.chore_flags))
    P('nested-file depth (max over chains)', dict(sorted(nest_depth.items())))
    P('resource kinds (all incl. embedded)', dict(cs.kinds.most_common()))
    P('resource kinds (top-level files only)', dict(cs.kinds_top.most_common()))
    for k in cs.kinds:
        P('\n==', k)
        P(' priority', dict(cs.pri[k].most_common(12)))
        P(' flags', dict((hex(a), b) for a, b in cs.rflags[k].most_common(12)))
        P(' blocks', dict(cs.blocks[k].most_common()))
        P(' curves', dict(cs.curves[k].most_common(20)))
        P(' non-trivial', dict(cs.curve_nontriv[k].most_common(20)))
    P('\nnoPose', dict(cs.nopose)); P('enabled', dict(cs.enabled)); P('aastatus', dict(cs.aastatus))
    P('time curve shapes', dict(cs.time_curve_shapes))
    P('block len*scale vs resLength', dict(cs.res_len_vs_block))
    P('\nagent-track keys', dict(cs.track_keys.most_common()))
    P('agent-track key types', dict((str(a), b) for a, b in cs.track_types.most_common()))
    P('\nresource group include (kind, group)', dict((str(a), b) for a, b in cs.rgi.most_common(40)))
    P('rgi values per group', {g: dict(v.most_common(8)) for g, v in cs.rgi_vals.items()})
    P('\nresource props', dict((str(a), b) for a, b in cs.rprops.most_common(60)))
    P('resource parents', dict((str(a), b) for a, b in cs.rparents.most_common(20)))
    P('resource group strings', dict(cs.rgroup.most_common(20)))
    P('\nagent flags', dict(cs.agent_flags)); P('attach', dict(cs.attach)); P('aabind', dict(cs.aabind)); P('rule', dict(cs.rule))
    P('walkpaths', cs.walkpaths)
    P('control-value flags', {str(a): dict(b) for a, b in cs.cvflags.items() if a[0] != 'AgentTrack'})
    P('tangents', {str(a): dict(b) for a, b in cs.tangents.items()})
    json.dump(dict(
        chores=cs.chores, kinds=cs.kinds, kinds_top=cs.kinds_top,
        pri={k: dict(v) for k, v in cs.pri.items()}, flags={k: {hex(a): b for a, b in v.items()} for k, v in cs.rflags.items()},
        blocks={k: dict(v) for k, v in cs.blocks.items()}, curves={k: dict(v) for k, v in cs.curves.items()},
        nontrivial={k: dict(v) for k, v in cs.curve_nontriv.items()},
        track_keys=cs.track_keys, track_types={str(a): b for a, b in cs.track_types.items()},
        track_flags={str(a): b for a, b in cs.track_flags.items()}, track_values={k: dict(v) for k, v in cs.track_values.items()},
        rgi={str(a): b for a, b in cs.rgi.items()}, rgi_vals={g: {str(a): b for a, b in v.items()} for g, v in cs.rgi_vals.items()},
        rgi_sets={str(a): b for a, b in cs.rgi_sets.most_common()},
        rprops={str(a): b for a, b in cs.rprops.items()}, rparents={str(a): b for a, b in cs.rparents.items()},
        examples=cs.examples, time_curve_shapes={str(a): b for a, b in cs.time_curve_shapes.items()},
        res_len_vs_block={str(a): b for a, b in cs.res_len_vs_block.items()}, nest_depth=nest_depth,
        cvflags={str(a): dict(b) for a, b in cs.cvflags.items()}, tangents={str(a): {str(x): y for x, y in b.items()} for a, b in cs.tangents.items()},
        agent_names=cs.agent_names, chore_flags=cs.chore_flags,
    ), open(out, 'w'), indent=1, default=str)

if __name__ == '__main__':
    main()
