"""Convert typed prop JSON (mcsm json) into per-file Lua data for the boot simulator."""
import json, glob, os, re, sys
sys.path.insert(0,'/Users/nk2/Desktop/mcsm/research/2026-10-10/slice')
from crc import crc64
import os
S = os.environ.get('BOOTSIM_DIR', '.')  # the simulator's working dir (off-repo)
cands=set()
for f in glob.glob('/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/scripts/view/*.lua')+glob.glob(S+'/lua/*.view.lua'):
    for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', open(f,encoding='latin1').read()):
        cands.add(m.group(1))
for ln in open(S+'/exe_strings.txt',encoding='latin1'):
    cands.add(ln.rstrip('\n'))
for i in range(0,40): cands.add('Idle Defaults: Idle Slot %d'%i)
for e in range(1,9): cands.add('Episode%d'%e)
names={}
for c in cands: names[crc64(c)]=c
sj=json.load(open('/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/symbols.json'))
for k,v in sj.items(): names.setdefault(k,v)
def lstr(s):
    out=['"']
    for ch in s.encode('utf-8'):
        c=chr(ch)
        if c=='"' or c=='\\': out.append('\\'+c)
        elif 32<=ch<127: out.append(c)
        else: out.append('\\%d'%ch)
    out.append('"'); return ''.join(out)
def symname(v):
    if isinstance(v,dict):
        if v.get('name'): return v['name']
        h=v.get('$sym') or v.get('$handle')
        return names.get(h,'#'+str(h))
    return str(v)
def targs(t):
    i=t.index('<'); body=t[i+1:t.rindex('>')]
    out=[]; depth=0; cur=''
    for ch in body:
        if ch=='<': depth+=1
        if ch=='>': depth-=1
        if ch==',' and depth==0: out.append(cur); cur=''
        else: cur+=ch
    out.append(cur)
    return [a for a in out if not a.startswith('less<')]
def val(t,v):
    if t in ('bool',): return 'true' if v else 'false'
    if t in ('int32','uint32','float','int','uint64','int64'): return repr(float(v)) if t=='float' else str(int(v))
    if t=='String': return lstr(v)
    if t=='Symbol': return '{__sym=%s}'%lstr(symname(v))
    if t=='Vector3': return '{__vec=true,x=%r,y=%r,z=%r}'%(v[0],v[1],v[2]) if isinstance(v,list) else '{__t="Vector3"}'
    if t=='PropertySet': return '{__ps=%s}'%ps(v)
    if t.startswith('Handle<'):
        if isinstance(v,dict):
            f=v.get('file') or names.get(v.get('$handle'),None)
            if v.get('$handle')=='0000000000000000': return '{__h=false}'
            return '{__h=%s}'%lstr(f if f else '#'+v.get('$handle',''))
        return '{__h=false}'
    if t.startswith('ScriptEnum:'):
        if isinstance(v,dict): return '{__enum=%s,v=%s}'%(lstr(t),lstr(str(v.get('mCurValue',''))))
    if t.startswith(('DCArray<','List<','Set<')):
        inner=targs(t)[0]
        if isinstance(v,list):
            return '{__c=%s,items={%s}}'%(lstr(t),','.join(val(inner,x) for x in v))
    if t.startswith('Map<'):
        kt,vt=targs(t)[:2]
        if isinstance(v,dict) and '$map' in v:
            ks=[]; vs=[]
            for k,x in v['$map']:
                ks.append(val(kt,k) if kt!='Symbol' else lstr(symname(k)))
                vs.append(val(vt,x))
            return '{__c=%s,keys={%s},items={%s}}'%(lstr(t),','.join(ks),','.join(vs))
    if t=='Color' and isinstance(v,list): return '{__color=true,r=%r,g=%r,b=%r,a=%r}'%tuple(v)
    if t=='Vector2' and isinstance(v,list): return '{__v2=true,x=%r,y=%r}'%tuple(v)
    return '{__t=%s}'%lstr(t)
def ps(r):
    par=','.join(lstr(p.get('file') or names.get(p.get('$handle'),'#'+p.get('$handle',''))) for p in r.get('parents',[]))
    ks=[]
    for p in r.get('props',[]):
        n=symname(p['key'])
        ks.append('{n=%s,t=%s,v=%s}'%(lstr(n),lstr(p['type']),val(p['type'],p['value'])))
    return '{flags=%d,parents={%s},keys={%s}}'%(r.get('flags',0),par,',\n'.join(ks))
n=0
idx=[]
for f in sorted(glob.glob(S+'/allprops/json/prop/*.json')):
    d=json.load(open(f))
    name=os.path.basename(f)[:-5]
    out=os.path.join(S,'sim','props',name.lower()+'.lua')
    open(out,'w').write('return '+ps(d['root'])+'\n')
    idx.append(name)
    n+=1
open(os.path.join(S,'sim','props_index.lua'),'w').write('return {'+','.join(lstr(x) for x in idx)+'}\n')
print(n)
