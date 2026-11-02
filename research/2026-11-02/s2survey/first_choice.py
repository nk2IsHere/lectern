"""S2 survey: from a named dlog node, walk the flow (next links, child links,
jump targets) breadth-first to the first Choices node, listing the kinds met.
usage: python3 -I first_choice.py <flow.json> <node name>"""
import json, sys
def crc64(s):
    poly=0x42F0E1EBA9EA3693; c=0
    for b in s.lower().encode():
        c^=b<<56
        for _ in range(8):
            c=((c<<1)^poly)&0xFFFFFFFFFFFFFFFF if c&(1<<63) else (c<<1)&0xFFFFFFFFFFFFFFFF
    return '%016x'%c
d=json.load(open(sys.argv[1])); nodes={n['id']:n for n in d['nodes']}
want=crc64(sys.argv[2])
start=[n for n in d['nodes'] if isinstance(n.get('name'),dict) and n['name'].get('$sym')==want]
print('start nodes',[(n['id'],n['kind']) for n in start])
def links(o):
    out=[]
    if isinstance(o,dict):
        for k,v in o.items():
            if k=='prev': continue
            if k in('to','target','jumpTo','node') and isinstance(v,str) and v in nodes: out.append(v)
            else: out+=links(v)
    elif isinstance(o,list):
        for v in o: out+=links(v)
    return out
seen=set(); q=[(s['id'],0) for s in start]; order=[]
while q:
    i,dpt=q.pop(0)
    if i in seen: continue
    seen.add(i); n=nodes[i]; order.append((dpt,n['kind']))
    if n['kind']=='choices':
        print('first choices at depth',dpt,'id',i); break
    for j in links({k:v for k,v in n.items() if k!='id'}): q.append((j,dpt+1))
from collections import Counter
print('kinds before it:',Counter(k for _,k in order))
