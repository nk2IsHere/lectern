import sys; sys.path.insert(0, sys.argv[1])
from resolve import *
for a in scene_agents():
    if a['mAgentName'] in ('Jesse','Reuben','Sheep01','obj_chairTreehouseA','adv_forestTreehouse_meshesA','obj_pickaxeWoodA'):
        ps=a['mAgentSceneProps']
        print('==', a['mAgentName'])
        for k in ('D3D Mesh','D3D Mesh List','Skeleton File','Render Share Skeleton With Agent','Scene: Location Info'):
            r=lookup(ps,k)
            if r:
                v,t,path=r
                print(f'  {k} [{t}] via {path or "scene"}: {json.dumps(v)[:2000]}')
