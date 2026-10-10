import json
J='/Volumes/external/mcsm-data/converted/s1/json'
d=json.load(open(J+'/scene/adv_forestTreehouse.scene.json'))
for a in d['$extra']['agents']:
    ps=a['mAgentSceneProps']
    par=[p.get('file') or p['$handle'] for p in ps['parents']]
    li=[p for p in ps['props'] if p['key'].get('name')=='Scene: Location Info'][0]['value']
    att=li['mAttachmentAgent']
    node=li['mAttachmentNode']
    s=f"{a['mAgentName']:50s} {','.join(par):60s}"
    if att: s+=f" @ {att}:{node.get('name') or node['$sym']}"
    print(s)
