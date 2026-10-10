import sys, struct
sys.path.insert(0, sys.argv[1])
from ttprobe import *
cands = ['Chore','ChoreResource','ChoreAgent','int','long','float','bool','Symbol','String','Flags','PropertySet','Handle<PropertySet>','DCArray<String>','DCArray<int>','Map<Symbol,float,less<Symbol>>','AnimOrChore','Animation','D3DMesh','T3Texture','Font','Dlg','LanguageDB','Scene','InputMapper','Vector3','Quaternion','Color','Rule','Rules','LogicGroup','ActorAgentBinding','HandleBase','Handle<Chore>','Handle<D3DMesh>','Map<String,String,less<String>>','DCArray<Symbol>','unsignedint','uint','int32','uint32','unsigned__int64','__int64','unsignedlong','LocationInfo','Skeleton','ParticleProperties','WalkBoxes','T3MeshData','BitmapFont']
tab = {crc64(n): n for n in cands}
for season, arc, want in [('s1','MCSM_pc_Boot_anichore.ttarch2','.chore'),('s1','MCSM_pc_Boot_txmesh.ttarch2','.d3dtx'),('s2','MC2_pc_Spanish202_compressed.ttarch2','.chore')]:
    c, base, ents, ns = open_tta(f'/Users/nk2/Desktop/mcsm/{season}/Archives/{arc}', KEYS[season])
    e=[e for e in ents if e['name'].endswith(want)][0]
    d=c.read(base+e['off'], e['size'])
    dflt,dbg,asy,nv=struct.unpack_from('<IIII',d,4)
    ents2=[struct.unpack_from('<QI',d,20+12*i) for i in range(nv)]
    print(season, e['name'], 'nv',nv, [(tab.get(t, hex(t)), hex(v)) for t,v in ents2][:30])
