# Transitive chore closure. Reads slice export (read-only) or exports one chore at a time to scratch, summarises, deletes.
import sys, json, os, subprocess, shutil, collections
sys.path.insert(0, sys.argv[1])
from crc import crc64
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
J='/Volumes/external/mcsm-data/converted/s1/json/chore'
TMP=SP+'/spike2d/tmpchore'
MCSM=SP+'/mcsm'
NULL='0000000000000000'
TYPES={crc64(t):t for t in ['Animation','Chore','LanguageRes','SoundEventData']}
roots=json.load(open(SP+'/spike2d/roots.json'))
def load(name):
    p=os.path.join(J,name+'.json')
    if os.path.exists(p): return json.load(open(p)), 'slice-export'
    shutil.rmtree(TMP, ignore_errors=True); os.makedirs(TMP)
    r=subprocess.run([MCSM,'json','s1','--glob',name,'--out',TMP],cwd='/Users/nk2/Desktop/mcsm',capture_output=True,text=True)
    p=os.path.join(TMP,'json','chore',name+'.json')
    if not os.path.exists(p):
        # case-insensitive
        d=os.path.join(TMP,'json','chore')
        c=[f for f in (os.listdir(d) if os.path.isdir(d) else []) if f.lower()==(name+'.json').lower()]
        if not c: return None, 'missing:'+r.stdout[-200:]+r.stderr[-200:]
        p=os.path.join(d,c[0])
    d=json.load(open(p)); shutil.rmtree(TMP, ignore_errors=True)
    return d, 'exported'
def summarise(ch):
    ex=ch['$extra']; res=[]
    for r in ex['resources']:
        h=r['mhObject']; t=TYPES.get(h.get('typeCrc'), h.get('typeCrc'))
        if h['$handle']==NULL: t='agent-property' if r['mbIsAgentResource'] else 'null'
        e=None
        if r['mbEmbedded'] and isinstance(r.get('$extra'),dict) and r['$extra'].get('embeddedType')=='Chore':
            e=summarise(r['$extra']['embedded'])
        remap=None
        for pr in (r.get('mResourceProperties') or {}).get('props',[]):
            if pr['key']['$sym']=='d3f307f7bc0feea8': remap=dict(pr['value']['$map'])
        res.append({'type':t,'file':h.get('file'),'hash':h['$handle'],'flags':r['mFlags'],'blocks':len(r['mBlocks']),'embedded':e,'remap':remap})
    agents=[{'name':a['mAgentName'],'res':a['mResources']} for a in ex['agents']]
    return {'name':ch.get('mName'),'length':ch.get('mLength'),'res':res,'agents':agents}
out={}; queue=[(c,'dlog') for c in roots['dlog']]+[(c,'scene/prop') for c in roots['scene']]
src=collections.Counter(); missing=[]
while queue:
    name,via=queue.pop(0)
    if name.lower() in out: continue
    d,how=load(name)
    src[how.split(':')[0]]+=1
    if d is None: missing.append((name,via,how)); out[name.lower()]=None; continue
    d=d.get('root',d); s=summarise(d); s['via']=via; out[name.lower()]=s
    def nested(s):
        for r in s['res']:
            if r['type']=='Chore' and r['file']: queue.append((r['file'], 'nested:'+name))
            if r['embedded']: nested(r['embedded'])
    nested(s)
json.dump(out, open(SP+'/spike2d/chore_closure.json','w'))
print('chores', len(out), dict(src)); print('missing', missing[:20])
