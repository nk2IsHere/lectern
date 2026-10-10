import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
NULL='0000000000000000'
files={l.strip().lower() for l in open(SP+'/spike2d/files.txt')}
d=json.load(open('/Volumes/external/mcsm-data/converted/s1/json/landb/env_foresttreehouse_english.landb.json'))
byname={v['mResName']['$sym']:v for k,v in d['mLanguageResources']['$map']}
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
skel={}
for a in scene_agents():
    r=lookup(a['mAgentSceneProps'],'Skeleton File')
    if r and r[0]['$handle']!=NULL: skel[a['mAgentName'].lower()]=r[0]['file']
pairs=set(); speakers=collections.Counter(); noagent=0
for n,s in cl.items():
    if not s: continue
    for ag in s['agents']:
        for i in ag['res']:
            r=s['res'][i]
            if r['type']!='LanguageRes': continue
            lr=byname.get(r['hash'])
            if not lr: continue
            anm=f"{lr['mID']}.anm"
            sk=skel.get(ag['name'].lower())
            speakers[(ag['name'], lr['mResolvedLocalData']['mPrefix'])]+=1
            if anm in files and sk: pairs.add((anm, sk))
            elif not sk: noagent+=1
print('lipsync (anm, skeleton) pairs', len(pairs), '; LanguageRes on agents w/o skeleton', noagent)
print('chore agent -> landb speaker prefix', speakers.most_common(12))
