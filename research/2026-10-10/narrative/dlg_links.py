import sys, collections, re
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta, syms
from names import crc64
SYM=syms.build('s1')
# extra candidate names from chore file names
for l in open('s1_names_all.txt'):
    l=l.strip()
    m=re.match(r'env_forestTreehouse_(.+?)(_\d+)?\.chore$',l)
    if m:
        for cand in (m.group(1), m.group(1)+(m.group(2) or '')):
            SYM.setdefault(crc64(cand),cand)
def S(c): return SYM.get(c, '?%016x'%c)
st,v=meta.parse('files/env_forestTreehouse.dlog')
_,lan=meta.parse('files/env_foresttreehouse_english.landb')
landb=set(k for k,_ in lan['mLanguageResources'])
def oid(x): return x['Baseclass_DlgObjIDOwner']['mDlgObjID']['mID'][1]
def base(n): return n.get('Baseclass_DlgNode', n)
nodes=v['nodes']; nodeids={oid(base(n)):n for n in nodes}
childids={}; 
def walk_children(owner, key, cs):
    for c in cs:
        dc=c.get('Baseclass_DlgChild',c)
        childids[oid(dc['Baseclass_DlgChainHead'])]=(owner,key,c)
for f in v['folders']:
    walk_children(f,'folder',f['Baseclass_DlgChildSet'])
for n in nodes:
    for key in ('mChoices','mPreChoice','mPostChoice','mCases','mElements','mPElements'):
        if key in n: walk_children(n,key,n[key]['Baseclass_DlgChildSet'])
print('nodes',len(nodeids),'children',len(childids))
def lk(l): return l['Baseclass_DlgObjIDOwner']['mDlgObjID']['mID'][1]
cls=collections.Counter()
for n in nodes:
    b=base(n)
    for nm in ('mNext','mPrev'):
        t=lk(b[nm])
        cls[(nm, 'zero' if t==0 else 'node' if t in nodeids else 'child' if t in childids else 'other')]+=1
for cid,(owner,key,c) in childids.items():
    dc=c.get('Baseclass_DlgChild',c)
    t=lk(dc['Baseclass_DlgChainHead']['mLink']); p=lk(dc['mParent'])
    cls[('child.mLink','zero' if t==0 else 'node' if t in nodeids else 'other')]+=1
    cls[('child.mParent','zero' if p==0 else 'node' if p in nodeids else 'other' )]+=1
for k,c in sorted(cls.items()): print(k,c)
# folder child -> start node names
for f in v['folders'][:6]:
    print('folder',S(f['mName'][1]))
    for c in f['Baseclass_DlgChildSet'][:30]:
        dc=c['Baseclass_DlgChild']; t=lk(dc['Baseclass_DlgChainHead']['mLink'])
        n=nodeids.get(t)
        print('   ->',n['__type'] if n else None, S(base(n)['mName'][1]) if n else '', 'child name',S(dc['mName'][1]))
# language references
ids=collections.Counter(); miss=collections.Counter()
for n in nodes:
    if n['__type']=='DlgNodeText':
        i=n['mLangResProxy']['mID']; ids['text']+=1; miss['text']+= i not in landb
    if n['__type']=='DlgNodeExchange':
        for k,l in n.get('lines',{}).get('mLines',[]):
            i=l['mLangResProxy']['mID']; ids['line']+=1; miss['line']+= i not in landb
    for key in ('mChoices',):
        if key in n:
            for c in n[key]['Baseclass_DlgChildSet']:
                for kk,tn,vv in c['Baseclass_DlgChild']['Baseclass_DlgObjectPropsOwner']['mDlgObjectProps'].get('user',{}).get('props',[]):
                    if tn=='LanguageResProxy': ids['choiceText']+=1; miss['choiceText']+= vv['mID'] not in landb
print('lang refs',dict(ids),'missing from english landb',dict(miss),'landb size',len(landb))
# start node names + exchange chores
st_names=[S(base(n)['mName'][1]) for n in nodes if n['__type']=='DlgNodeStart']
print('start node names (sample)', st_names[:30])
print('exchange entry mID vs line keys', [( [e['mID'] for e in n['mEntries']], [k for k,_ in n.get('lines',{}).get('mLines',[])]) for n in nodes if n['__type']=='DlgNodeExchange'][:5])
# node-level props used
pk=collections.Counter()
for n in nodes:
    for kind in ('user','production','tool'):
        for kk,tn,vv in base(n)['Baseclass_DlgObjectPropsOwner']['mDlgObjectProps'].get(kind,{}).get('props',[]): pk[(kind,S(kk),tn)]+=1
print('node props', pk.most_common(20))
print('---- link CC types')
cc=collections.Counter()
allids=collections.Counter()
def collect(o):
    if isinstance(o,dict):
        if 'mDlgObjID' in o: allids[o['mDlgObjID']['mID'][1]]+=1
        for x in o.values(): collect(x)
    elif isinstance(o,(list,tuple)):
        for x in o: collect(x)
for n in nodes:
    b=base(n)
    for nm in ('mNext','mPrev'):
        t=lk(b[nm]); kind='zero' if t==0 else 'node' if t in nodeids else 'child' if t in childids else 'other'
        cc[(nm,kind,b[nm]['mRequiredCCType'])]+=1
for k,c in sorted(cc.items()): print(k,c)
# where do 'other' next-targets come from? count how many times each appears as any DlgObjID
collect(v)
oth=[lk(base(n)['mNext']) for n in nodes if lk(base(n)['mNext']) and lk(base(n)['mNext']) not in nodeids]
print('other next targets appearing elsewhere as ids:', collections.Counter(allids[t] for t in oth))
# do they equal the mParent link targets of children?  or of DlgChild.mParent?
par=set(lk(c.get('Baseclass_DlgChild',c)['mParent']) for _,(o,k,c) in childids.items())
print('other next == some child.mParent target:', sum(1 for t in oth if t in par))
t=oth[0]
print('dlg own id', v['Baseclass_DlgObjIDOwner']['mDlgObjID']['mID'][1]==t, 'defFolder', v['mDefFolderID']['mID'][1]==t, 'folder ids', [oid(f)==t for f in v['folders']], 'hex', hex(t))
