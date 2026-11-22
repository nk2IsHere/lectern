"""share_sweep.py <slices dir> <slice>...: for every agent whose Render Share Skeleton With Agent names another agent of
its scene, the joints its meshes name that the named agent's run-time skeleton leaves out (the joints no mesh of that
agent names, nor their mirrors, nor their ancestors: docs/formats/s2/frame.md "Skeletons keep their meshes' joints").
Prints each such pair and a count per slice."""
import json,struct,os,re,sys
P=0x42F0E1EBA9EA3693; M=(1<<64)-1
T=[]
for i in range(256):
    c=i<<56
    for _ in range(8): c=((c<<1)^P)&M if c&(1<<63) else (c<<1)&M
    T.append(c)
def h(s):
    if re.fullmatch('[0-9a-f]{16}',s): return s
    c=0
    for bb in s.lower().encode(): c=T[((c>>56)^bb)&0xff]^((c<<8)&M)
    return '%016x'%c
for ep in sys.argv[2:]:
    S=os.path.join(sys.argv[1], ep)
    m=json.load(open(S+'/manifest.json'))
    cache={}
    def bones(stem):
        if stem in cache: return cache[stem]
        p=S+'/meshes/'+stem+'.glb'; r=set()
        if os.path.exists(p):
            b=open(p,'rb').read(); n=struct.unpack_from('<I',b,12)[0]; g=json.loads(b[20:20+n])
            r={x for mm in g.get('meshes',[]) for x in (mm.get('extras') or {}).get('bones',[])}
        cache[stem]=r; return r
    def named(a):
        s=set()
        for x in a.get('meshes') or []: s|=bones(x['mesh'].rsplit('.',1)[0])
        return s
    by={(a['scene'],a['name'].lower()):a for a in m['agents']}
    n=0
    for a in m['agents']:
        sh=(a.get('keys') or {}).get('Render Share Skeleton With Agent')
        if not sh or sh.lower()==a['name'].lower(): continue
        b=by.get((a['scene'],sh.lower()))
        if not b or not b.get('skeleton'): continue
        js=json.load(open(S+'/skeletons/'+b['skeleton'].rsplit('.',1)[0]+'.json'))['joints']
        nb=named(b); k=len(js); keep=[False]*k
        def up(j):
            while 0<=j<k and not keep[j]: keep[j]=True; j=js[j]['parent']
        for j in range(k):
            if h(js[j]['name']) in nb: up(j); mi=js[j].get('mirror'); up(mi if mi is not None else -1)
        dropped={h(js[j]['name']) for j in range(k) if not keep[j]}
        miss=named(a)&dropped
        if miss: n+=1; print(ep, a['scene'], a['name'],'shares',sh, 'skins to dropped', len(miss))
    print(ep,'pairs with a sharer skinned to a dropped joint:',n)
