import sys, os, traceback
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta
ok=0; bad=[]
for p in sys.argv[1:]:
    try:
        st,v=meta.parse(p)
        if st.p!=len(st.b): bad.append((p,'leftover %d'%(len(st.b)-st.p)))
        else: ok+=1
    except Exception as e:
        bad.append((p,str(e)[:200]))
print('ok',ok,'bad',len(bad))
import collections
c=collections.Counter(e for _,e in bad)
for e,n in c.most_common(30): print(n,e)
for p,e in bad[:10]: print(os.path.basename(p),e)
