import sys, collections
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms, dump
season=sys.argv[1]; SYM=syms.build(season); dump.SYM=SYM
st,v=meta.parse(sys.argv[2])
print('consumed',st.p,'of',len(st.b))
print('scene name',repr(v['mName']),'hidden',v['mbHidden'],'refScenes',[dump.fmt(x) for x in v['mReferencedScenes']])
ag=v['agents']; print('agents',len(ag))
keyfreq=collections.Counter(); typefreq=collections.Counter(); parentfreq=collections.Counter()
for a in ag:
    ps=a['mAgentSceneProps']
    pars=[SYM.get(p,'?%x'%p).replace('file:','') for p in ps['parents']]
    for p in pars: parentfreq[p]+=1
    keys={}
    for k,tn,val in ps['props']:
        kn=SYM.get(k,'?%016x'%k); keyfreq[kn]+=1; typefreq[tn]+=1; keys[kn]=(tn,val)
    extra=[]
    for want in ['D3D Mesh','D3D Mesh List','Scene: Location Info','Runtime: Visible','Scene - Dialog','Walk Boxes','Game Selectable','Light Type','Light Color','Light Intensity','Field of View','Animation','Agent: Location','Agent: Position','Chore','Ambience - Definition','Footstep Bank']:
        if want in keys:
            tn,val=keys[want]; s=dump.fmt(val)
            if want=='Scene: Location Info':
                s='pos=%s rot=%s attach=%r/%s'%(tuple(round(x,2) for x in val['mInitialLocalTransform']['mTrans']),tuple(round(x,3) for x in val['mInitialLocalTransform']['mRot']),val['mAttachmentAgent'],dump.fmt(val['mAttachmentNode']))
            extra.append('%s=%s'%(want,s[:120]))
    print('- %-40s nprops=%-3d parents=%s %s'%(a['mAgentName'],len(ps['props']),pars,' | '.join(extra)))
print('\nparent prop frequency:'); [print('  %4d %s'%(c,k)) for k,c in parentfreq.most_common(40)]
print('\nvalue type frequency:'); [print('  %4d %s'%(c,k)) for k,c in typefreq.most_common(60)]
print('\nkey frequency (top 80):'); [print('  %4d %s'%(c,k)) for k,c in keyfreq.most_common(80)]
