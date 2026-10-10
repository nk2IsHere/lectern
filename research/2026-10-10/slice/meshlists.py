import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
NULL='0000000000000000'
rows=[]
for a in scene_agents():
    ps=a['mAgentSceneProps']
    r1=lookup(ps,'D3D Mesh'); r2=lookup(ps,'D3D Mesh List')
    m=r1[0] if r1 else None; ml=r2[0] if r2 else []
    n1=1 if m and m['$handle']!=NULL else 0
    rows.append((len(ml)+n1, n1, len(ml), a['mAgentName'], r2[2] if r2 else None))
rows.sort(reverse=True)
for r in rows[:25]: print(r)
print('agents with both D3D Mesh and list:', sum(1 for r in rows if r[1] and r[2]))
print('agents with neither:', sum(1 for r in rows if r[0]==0))
