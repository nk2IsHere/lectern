import sys, json; sys.path.insert(0, sys.argv[1])
from crc import crc64
from resolve import *
import collections
c=collections.Counter(); unresolved=collections.Counter()
for a in scene_agents():
    li=lookup(a['mAgentSceneProps'],'Scene: Location Info')[0]
    att=li['mAttachmentAgent']
    if not att: continue
    node=li['mAttachmentNode']['$sym']
    cands={'agentName':att, 'agentName.lower':att.lower()}
    hit=[k for k,v in cands.items() if crc64(v)==node]
    if hit: c['== crc64(attachmentAgent)']+=1
    else: unresolved[(att,node,li['mAttachmentNode'].get('name'))]+=1
print(c)
for k,v in unresolved.items(): print(v,k)
