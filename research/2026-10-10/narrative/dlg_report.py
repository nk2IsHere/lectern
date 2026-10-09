import sys, collections, json
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
season=sys.argv[1]; SYM=syms.build(season)
def S(c): return SYM.get(c, '?%016x'%c)
st,v=meta.parse(sys.argv[2])
print('consumed',st.p,'of',len(st.b))
print('dlg name',v['mName'],'version',v['mVersion'],'chronology',v['mChronology'],'flags',v['mFlags'],'projectID',v['mProjectID'],'langdb entries',len(v['mLangDB']['mLanguageResources']), 'deps', v['mDependencies'] and len(v['mDependencies']['names']))
def oid(x): return x['Baseclass_DlgObjIDOwner']['mDlgObjID']['mID'][1]
def link(l): return l['Baseclass_DlgObjIDOwner']['mDlgObjID']['mID'][1]
nodes=v['nodes']; byid={}
for n in nodes:
    b=n['Baseclass_DlgNode'] if 'Baseclass_DlgNode' in n else n
    byid[oid(b)]=n
types=collections.Counter(n['__type'] for n in nodes)
print('nodes',len(nodes)); [print('  %4d %s'%(c,t)) for t,c in types.most_common()]
# folders
for f in v['folders']:
    ch=f['Baseclass_DlgChildSet']
    print('folder',S(f['mName'][1]),'children',len(ch), [S(c['Baseclass_DlgChild']['mName'][1]) for c in ch][:12])
# edges
edges=collections.Counter(); dangling=0; childsets=collections.Counter(); childtypes=collections.Counter()
def base(n): return n['Baseclass_DlgNode'] if 'Baseclass_DlgNode' in n else n
for n in nodes:
    b=base(n)
    nx=link(b['mNext']); pv=link(b['mPrev'])
    if nx: edges['next']+=1; dangling+= nx not in byid
    if pv: edges['prev']+=1
    for key in ('mChoices','mPreChoice','mPostChoice','mCases','mElements','mPElements'):
        if key in n:
            cs=n[key]['Baseclass_DlgChildSet']; childsets[(n['__type'],key)]+=len(cs)
            for c in cs: childtypes[c['__type']]+=1
print('edges',dict(edges),'dangling next',dangling)
print('child sets', dict(childsets)); print('child types', dict(childtypes))
# node flags / vis conditions
vis=collections.Counter(); scriptvis=0; rules=0
for n in nodes:
    vc=base(n)['Baseclass_DlgVisibilityConditionsOwner']['mVisCond']
    if vc['mScriptVisCond']: scriptvis+=1
    if 'rule' in vc: rules+=1
print('nodes with script visibility cond',scriptvis,'with vis Rule',rules)
# text nodes -> language ids
tx=[n for n in nodes if n['__type']=='DlgNodeText']
ex=[n for n in nodes if n['__type']=='DlgNodeExchange']
langids=set(k for k,_ in v['mLangDB']['mLanguageResources'])
txt_ids=[n['mLangResProxy']['mID'] for n in tx]
print('DlgNodeText ids in embedded langdb', sum(1 for i in txt_ids if i in langids),'of',len(txt_ids))
exl=0; exl_in=0; entry_types=collections.Counter(); chores=collections.Counter()
for n in ex:
    for e in n['mEntries']: entry_types[e['mType']]+=1
    lines=n.get('lines',{}).get('mLines',[])
    for k,l in lines:
        exl+=1; exl_in+= l['mLangResProxy']['mID'] in langids
    chores[S(n['mhChore'][1])[:5]]+=1
print('exchange entries by mType',dict(entry_types),'exchange lines',exl,'in langdb',exl_in, 'exchange chore handle kinds', dict(chores))
# example exchange
n=ex[0]; print('exchange example: priority',n['mPriority'],'chore',S(n['mhChore'][1]),'entries',[(e['mID'],e['mType']) for e in n['mEntries']][:8],'line ids',[ (k,l['mLangResProxy']['mID']) for k,l in n.get('lines',{}).get('mLines',[])][:5])
# choices
ch=[n for n in nodes if n['__type']=='DlgNodeChoices']
for n in ch[:3]:
    cs=n['mChoices']['Baseclass_DlgChildSet']
    print('choices node',S(base(n)['mName'][1]),'nchoices',len(cs))
    for c in cs:
        conds=c['Baseclass_DlgConditionSet']
        dc=c['Baseclass_DlgChild']
        print('   choice name',S(dc['mName'][1]),'link->',S(link(dc['Baseclass_DlgChainHead']['mLink'])) if link(dc['Baseclass_DlgChainHead']['mLink']) in byid else 'node?', 'linkType', byid.get(link(dc['Baseclass_DlgChainHead']['mLink']),{}).get('__type'),'conds',[x['__type'] for x in conds], 'props', {k:[(S(kk),tn) for kk,tn,vv in dc['Baseclass_DlgObjectPropsOwner']['mDlgObjectProps'].get(k,{}).get('props',[])] for k in ('user','production','tool') if k in dc['Baseclass_DlgObjectPropsOwner']['mDlgObjectProps']})
# logic nodes: rules
lg=[n for n in nodes if n['__type']=='DlgNodeLogic']
def items(g):
    out=[]
    for k,it in g['mItems']:
        props=[(S(kk),tn,vv) for kk,tn,vv in it['Baseclass_PropertySet']['props']]
        out.append((k,props,[(S(a[1]),b) for a,b in it['mKeyActionList']],[(S(a[1]),b) for a,b in it['mKeyComparisonList']],[(S(a[1]),b) for a,b in it['mKeyNegateList']]))
    for sub in g['mLogicGroups']: out+=items(sub)
    return out
for n in lg[:4]:
    r=n['mRule']
    print('logic', 'cond',items(r['mConditions']),'\n      act',items(r['mActions']),'\n      else',items(r['mElse']))
# script nodes
sc=[n for n in nodes if n['__type']=='DlgNodeScript']
print('script nodes',len(sc),'blocking',sum(1 for n in sc if n['mbBlocking']))
import re
calls=collections.Counter()
for n in sc:
    for m in re.findall(r'([A-Za-z_][A-Za-z0-9_]*)\s*\(', n['mScriptText']): calls[m]+=1
print('script node calls',calls.most_common(30))
# conditions
condtypes=collections.Counter()
for n in nodes:
    for key in ('Baseclass_DlgConditionSet',):
        if key in n:
            for c in n[key]: condtypes[c['__type']]+=1
    for k2 in ('mChoices','mPreChoice','mPostChoice','mCases','mElements','mPElements'):
        if k2 in n:
            for c in n[k2]['Baseclass_DlgChildSet']:
                for cc in c.get('Baseclass_DlgConditionSet',[]): condtypes[cc['__type']]+=1
print('condition types', dict(condtypes))
# chore / idle / jump nodes
for t in ('DlgNodeChore','DlgNodeIdle','DlgNodeJump','DlgNodeWait','DlgNodeConditional','DlgNodeSequence','DlgNodeParallel','DlgNodeStart','DlgNodeExit','DlgNodeMarker','DlgNodeNotes'):
    xs=[n for n in nodes if n['__type']==t]
    if not xs: continue
    n=xs[0]; d={k:(meta and k) for k in n if not k.startswith('Baseclass') and k!='__type'}
    print(t,len(xs),'members',list(d))
jumps=[n for n in nodes if n['__type']=='DlgNodeJump']
print('jump targets', collections.Counter((j['mJumpTargetClass'],j['mJumpBehavior'],bool(j['mhJumpToDlg'][1])) for j in jumps))
idles=[n for n in nodes if n['__type']=='DlgNodeIdle']
print('idle chores', [S(n['mhIdle'][1]) for n in idles][:5])
