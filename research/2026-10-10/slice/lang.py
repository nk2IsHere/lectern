import sys, json, collections; sys.path.insert(0, sys.argv[1])
from crc import crc64
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
d=json.load(open('/Volumes/external/mcsm-data/converted/s1/json/landb/env_foresttreehouse_english.landb.json'))
res=d['mLanguageResources']['$map']
k,v=res[0]
print('entry key', k); print(json.dumps(v)[:900])
names={r[1]['mResName']['$sym'] for r in res}
ids={r[1]['mID'] for r in res}
print('landb entries', len(res), 'resName==crc64(id.lang):', sum(1 for r in res if r[1]['mResName']['$sym']==crc64(str(r[1]['mID'])+'.lang')))
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
lr=set()
def walk(s):
    for r in s['res']:
        if r['type']=='LanguageRes': lr.add(r['hash'])
        if r['embedded']: walk(r['embedded'])
for s in cl.values():
    if s: walk(s)
print('chore LanguageRes distinct', len(lr), 'found in this landb', len(lr & names))
anm=collections.Counter(); snd=collections.Counter()
for k,v in res:
    a=v.get('mhAnimation') or v.get('mAnimation'); s=v.get('mhVoiceData') or v.get('mVoiceData')
    anm['set' if a and a.get('$handle')!='0000000000000000' else 'null']+=1
    snd['set' if s and s.get('$handle')!='0000000000000000' else 'null']+=1
print('LanguageRes handle keys', [kk for kk in v.keys()])
print('anim handles', anm, 'voice handles', snd)
