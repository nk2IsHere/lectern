import sys, glob, os, re, collections
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season in ('s1','s2'):
    fields=collections.defaultdict(collections.Counter)
    rows=[]
    for p in sorted(glob.glob(f'/Users/nk2/Desktop/mcsm/{season}/Archives/_resdesc_*.lua')):
        d=open(p,'rb').read()
        if d[:4]==b'\x1bLEo': t=BF(KEYS[season]).decrypt(d[4:]).decode('latin1')
        elif d[:4]==b'\x1bLEn': continue
        else: t=d.decode('latin1')
        kv=dict(re.findall(r'set\.(\w+)\s*=\s*([^\r\n]*)', t))
        for k,v in kv.items():
            if k in ('name','setName','logicalName','gameDataName'): fields[k]['*']+=1
            else: fields[k][v.strip()]+=1
        archives=re.findall(r'"([^"]+\.ttarch2)"', t)
        rows.append((os.path.basename(p), kv.get('priority'), kv.get('enableMode'), kv.get('logicalDestination'), len(archives)))
        other=set(re.findall(r'\b([A-Z][A-Za-z_]+)\(', t))
        if other-{'RegisterSetDescription'}: print('  extra calls in',p, other)
    print('==',season, len(rows))
    for k,v in fields.items(): print('  ',k, dict(v.most_common(12)))
    for r in sorted(rows, key=lambda r:int(r[1] or 0))[:200:6]: print('    ',r)
