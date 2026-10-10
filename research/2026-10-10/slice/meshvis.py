import sys, json; sys.path.insert(0, sys.argv[1])
from crc import crc64
from resolve import *
ps=loadprop('skM1_jesse.prop')
bools={pr['key']['$sym']:pr['value'] for pr in ps['props'] if pr['type']=='bool'}
ml=[x['file'] for x in [pr for pr in ps['props'] if keyname(pr)=='D3D Mesh List'][0]['value']]
print(len(bools),'bool keys;', len(ml),'meshes')
pats=['{m}','{f}','{m} Visible','Mesh {m} Visible','{m} - Visible','Mesh - {m}','Visible {m}','Render {m}','{m} Visibility','Mesh {m}','Mesh Visibility - {m}','{m} - Visibility','Visibility {m}','Mesh {f} Visible','{f} Visible','Mesh {f}','{m} Visible?','D3D Mesh {m}','D3D Mesh {f}','{m}.d3dmesh Visible','{m} Mesh Visible','Render Mesh {m}','Visible - {m}', 'Mesh Visible {m}','Mesh Visible - {m}','{m}_visible','{m}Visible']
hits={}
for p in pats:
    n=0
    for f in ml:
        m=f[:-8]
        h=crc64(p.format(m=m,f=f))
        if h in bools: n+=1; hits.setdefault(p,[]).append((m,bools[h]))
    if n: print(p, n)
for p,v in hits.items(): print(p, v[:60])
print('--- short-name patterns')
pre=['','Mesh ','Show ','Visible ','Render ','Mesh Visible ','Mesh - ','Visibility - ','Mesh: ','Mesh Visibility ','D3D Mesh - ','Render Mesh ','Mesh Visible - ']
suf=['',' Visible',' - Visible',' Visibility',' Mesh',' Mesh Visible',' On',' Enabled',' - Mesh Visible',' Mesh Visibility']
found={}
for f in ml:
    m=f[:-8]; s=m.replace('skM1_jesse_','')
    for cand in (m,s,s[0].upper()+s[1:],f, m.lower()):
        for a in pre:
            for b in suf:
                n=a+cand+b
                h=crc64(n)
                if h in bools: found[h]=(n,bools[h])
print(len(found)); print(list(found.values())[:60])
