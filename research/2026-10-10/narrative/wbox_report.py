import sys, collections, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
import meta
st,v=meta.parse(sys.argv[1])
print('consumed',st.p,'of',len(st.b),'name',repr(v['mName']))
tris=v['mTris']; verts=v['mVerts']; normals=v['mNormals']; quads=v['mQuads']
print('tris',len(tris),'verts',len(verts),'normals',len(normals),'quads',len(quads))
print('tri flags',collections.Counter(t['mFlags'][1] for t in tris).most_common(8))
print('vert flags',collections.Counter(x['mFlags'][1] for x in verts).most_common(8))
print('footstep materials',collections.Counter(t['mFootstepMaterial']['mVal'] for t in tris).most_common())
print('quadBuddy -1 count',sum(1 for t in tris if t['mQuadBuddy']==-1))
print('normal idx range',min(t['mNormal'] for t in tris),max(t['mNormal'] for t in tris))
t=tris[0]; print('tri0',{k:x for k,x in t.items() if k!='__type'})
print('edgeDest values sample',[e['mEdgeDest'] for e in t['mEdgeInfo']],[e['mEdgeDestEdge'] for e in t['mEdgeInfo']],[e['mEdgeDir'] for e in t['mEdgeInfo']])
# consistency: edge dest adjacency symmetric?
ok=bad=border=0
for i,t in enumerate(tris):
    for j,e in enumerate(t['mEdgeInfo']):
        if e['mEdgeDest']<0: border+=1; continue
        o=tris[e['mEdgeDest']]['mEdgeInfo'][e['mEdgeDestEdge']]
        if o['mEdgeDest']==i and o['mEdgeDestEdge']==j: ok+=1
        else: bad+=1
        # edge verts are tri verts j,(j+1)%3 ?
print('adjacency symmetric',ok,'asym',bad,'border edges',border)
evok=sum(1 for t in tris for j,e in enumerate(t['mEdgeInfo']) if (e['mV1'],e['mV2'])==(t['mVerts'][j],t['mVerts'][(j+1)%3]))
print('edge j == (verts[j],verts[j+1])', evok,'of',3*len(tris))
xs=[p['mPos'] for p in verts]
print('bbox', [round(min(p[i] for p in xs),2) for i in range(3)], [round(max(p[i] for p in xs),2) for i in range(3)])
print('normals sample', normals[:3])
print('vertOffsets sample', tris[0]['mVertOffsets'], 'vertScales', tris[0]['mVertScales'])
