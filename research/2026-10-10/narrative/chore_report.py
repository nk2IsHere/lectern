import sys, collections
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
from names import name as tname
SYM=syms.build('s1')
def S(c): return SYM.get(c, '?%016x'%c)
def H(h):
    if h[0]=='handleT': return '%s<%s>'%(S(h[1]).replace('file:',''), tname(h[2]))
    return S(h[1]).replace('file:','') if h[1] else '-'
def anim_summary(a):
    if not a: return ''
    names=a.get('valueNames') or []
    out=[]
    for (i,val) in enumerate(a['values']):
        nm=S(names[i]) if i<len(names) else '?'
        t=val['__type'] if isinstance(val,dict) else '?'
        ns=len(val.get('mSamples',[])) if isinstance(val,dict) else 0
        out.append('%s:%s[%d]'%(nm,t.replace('KeyframedValue','KV'),ns))
    return ', '.join(out)
def report(path, maxres=60, depth=0):
    st,v=meta.parse(path) if isinstance(path,str) else (None,path)
    pad='  '*depth
    if st: print(pad+'== %s consumed %d/%d'%(path.split('/')[-1],st.p,len(st.b)))
    print(pad+'name=%r length=%.3f flags=%s nRes=%d nAgents=%d sceneFile=%r renderDelay=%d syncLoc=%s editorProps=%d walkPaths=%d deps=%s'%(v['mName'],v['mLength'],v['mFlags'],v['mNumResources'],v['mNumAgents'],v['mChoreSceneFile'],v['mRenderDelay'],v['mSynchronizedToLocalization'],len(v['mEditorProps']['props']),len(v['mWalkPaths']),v['mDependencies']))
    kinds=collections.Counter()
    for i,r in enumerate(v['resources']):
        h=r['mhObject']; kind=tname(h[2]) if h[0]=='handleT' else ('none' if not h[1] else 'untyped')
        kinds[kind]+=1
        if i<maxres:
            blocks=[(round(b['mStartTime'],2),round(b['mEndTime'],2),b['mbLoopingBlock'],round(b['mScale'],2)) for b in r['mBlocks']]
            rp=[(S(k),tn) for k,tn,val in r['mResourceProperties']['props']]
            print(pad+' R%-2d v%d name=%s obj=%s len=%.2f prio=%d flags=%s grp=%r emb=%s agentRes=%s enabled=%s noPose=%s blocks=%s props=%s AA=%s'%(i,r['mVersion'],S(r['mResName'][1]),H(h),r['mResLength'],r['mPriority'],hex(r['mFlags'][1]),r['mResourceGroup'],r['mbEmbedded'],r['mbIsAgentResource'],r['mbEnabled'],r['mbNoPose'],blocks[:3],rp[:6],r['mAAStatus']))
            a=r['mControlAnimation']; s=anim_summary(a)
            if s: print(pad+'      ctrlAnim len=%.2f values: %s'%(a['mLength'],s[:400]))
            if 'embedded' in r:
                tn,obj=r['embedded']; print(pad+'      EMBEDDED',tn)
                if tn=='Chore': report(obj,8,depth+3)
    print(pad+'resource kinds',dict(kinds))
    for a in v['agents']:
        att=a['mAttachment']
        print(pad+' AGENT %s flags=%s res=%s attach=%s binding=%r rule=%r'%(a['mAgentName'],a['mFlags'],a['mResources'][:20],(att['mbDoAttach'],att['mAttachToNode']),a['mAABinding']['mActorName'],a['mAgentEnabledRule']['mName']))
for p in sys.argv[1:]: report(p)
