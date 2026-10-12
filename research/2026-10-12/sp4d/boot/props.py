"""props.py <prop.json>...: print typed props with resolved key names"""
import sys, json, re, os, glob
sys.path.insert(0,'/Users/nk2/Desktop/mcsm/research/2026-10-10/slice')
from crc import crc64
S=os.path.dirname(os.path.abspath(__file__))
cache=os.path.join(S,'names.json')
if os.path.exists(cache):
    names=json.load(open(cache))
else:
    cands=set()
    for f in glob.glob('/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/scripts/view/*.lua'):
        for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', open(f,encoding='latin1').read()):
            cands.add(m.group(1))
    for ln in open(os.path.join(S,'..','exe_strings.txt'),encoding='latin1'):
        cands.add(ln.rstrip('\n'))
    names={}
    for c in cands:
        names[crc64(c)]=c
    sj=json.load(open('/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/symbols.json'))
    for k,v in sj.items(): names.setdefault(k,v)
    json.dump(names,open(cache,'w'))
def nm(k):
    return names.get(k, '#'+k)
def show(v):
    if isinstance(v,dict) and '$sym' in v: return 'sym:'+nm(v['$sym'])
    if isinstance(v,dict) and '$handle' in v: return 'handle:'+str(v.get('file') or nm(v['$handle']))
    return json.dumps(v)[:300]
for f in sys.argv[1:]:
    d=json.load(open(f))
    r=d['root']
    print('==',os.path.basename(f),'flags',r.get('flags'),'parents',[p.get('file') or nm(p['$handle']) for p in r.get('parents',[])])
    for p in r.get('props',[]):
        print('  %-28s %-45s = %s'%(p['type'],nm(p['key']['$sym']),show(p['value'])))
