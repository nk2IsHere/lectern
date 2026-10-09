import sys, glob, os, collections
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
SYM=syms.build('s1')
def S(c): return SYM.get(c,'?%016x'%c).replace('file:','')
idx={os.path.basename(p).lower():p for p in glob.glob('s1x/prop/**/*.prop',recursive=True)}
def chain(name, depth=0, seen=None):
    seen=seen or set()
    if name.lower() in seen: return
    seen.add(name.lower())
    p=idx.get(name.lower())
    if not p: print('  '*depth+name+' (not found)'); return
    st,v=meta.parse(p)
    keys=[S(k) for k,tn,val in v['props']]
    print('  '*depth+'%s v%d flags=0x%x nprops=%d keys=%s'%(name,v['version'],v['flags'],len(keys),keys[:8]))
    for par in v['parents']: chain(S(par), depth+1, seen)
for n in sys.argv[1:]: chain(n)
# stats over all props
fl=collections.Counter(); ver=collections.Counter(); emb=0; npar=collections.Counter()
for p in idx.values():
    st,v=meta.parse(p) if True else None
    fl[v['flags']]+=1; ver[v['version']]+=1; emb+= 'embedded' in v; npar[len(v['parents'])]+=1
print('all .prop: versions',dict(ver),'flags',fl.most_common(6),'embedded',emb,'parent counts',dict(npar))
