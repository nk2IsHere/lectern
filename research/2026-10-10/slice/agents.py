import json, sys, collections
J='/Volumes/external/mcsm-data/converted/s1/json'
d=json.load(open(J+'/scene/adv_forestTreehouse.scene.json'))
agents=d['$extra']['agents']
print('extra keys', list(d['$extra'].keys()))
print('n agents', len(agents))
parentCount=collections.Counter()
keyCount=collections.Counter()
typeOfKey={}
attach=collections.Counter()
for a in agents:
    ps=a['mAgentSceneProps']
    for p in ps['parents']:
        parentCount[p.get('file') or p['$handle']]+=1
    for pr in ps['props']:
        k=pr['key'].get('name') or pr['key']['$sym']
        keyCount[k]+=1
        typeOfKey[k]=pr['type']
        if k=='Scene: Location Info':
            v=pr['value']
            attach[(v['mAttachmentAgent']!='', v['mAttachmentNode']['$sym']!='0000000000000000')]+=1
print('attach (hasAgent, hasNode):', attach)
print('--- parents (top 60)')
for k,v in parentCount.most_common(60): print(v,k)
print('distinct parents', len(parentCount))
print('--- keys')
for k,v in keyCount.most_common(): print(v,k,typeOfKey[k])
