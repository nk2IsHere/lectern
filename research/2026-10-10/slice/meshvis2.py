import sys, json, collections; sys.path.insert(0, sys.argv[1])
from crc import crc64
from resolve import *
NULL='0000000000000000'
ps=loadprop('skM1_jesse.prop')
ml=[x['file'] for x in [pr for pr in ps['props'] if keyname(pr)=='D3D Mesh List'][0]['value']]
bools={pr['key']['$sym'] for pr in ps['props'] if pr['type']=='bool'}
print('jesse meshes without a Visible key:', [f for f in ml if crc64('Mesh %s - Visible'%f[:-8]) not in bools])
# scene-level: how many unnamed scene keys resolve to Mesh X - Visible for that agent's meshes
tot=0; res=0; per=collections.Counter(); other=collections.Counter()
for a in scene_agents():
    aps=a['mAgentSceneProps']
    r1=lookup(aps,'D3D Mesh'); r2=lookup(aps,'D3D Mesh List')
    ms=([r1[0].get('file','#'+r1[0]['$handle'])] if r1 and r1[0]['$handle']!=NULL else [])+[x.get('file','#'+x['$handle']) for x in (r2[0] if r2 else []) if x['$handle']!=NULL]
    vis={crc64('Mesh %s - Visible'%f[:-8]):f for f in ms}
    for pr in aps['props']:
        if 'name' in pr['key']: continue
        tot+=1
        if pr['key']['$sym'] in vis: res+=1; per[a['mAgentName']]+=1
        else: other[(a['mAgentName'],pr['type'],pr['key']['$sym'])]+=1
print('scene unnamed keys', tot, 'resolved as Mesh X - Visible', res)
print(per.most_common(20))
print('unresolved scene keys:'); [print(' ',k) for k in list(other)[:60]]
