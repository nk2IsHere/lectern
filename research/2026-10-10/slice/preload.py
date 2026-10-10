import sys, struct, collections, json; sys.path.insert(0, sys.argv[1])
from crc import crc64
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
files=[l.strip() for l in open(SP+'/spike2d/files.txt')]
byhash={crc64(f):f for f in files}
types={crc64(t):t for t in ['D3DMesh','T3Texture','Skeleton','Animation','Chore','PropertySet','Scene','Dlg','LanguageDB','WalkBoxes','SoundEventBankDummy','LightProbeData','ParticleProperties','ParticleSprite','Font','LanguageRes','SoundData','AnimOrChore','Rules','PhonemeTable','TransitionMap','StyleGuide','LuaScript','SoundEventData','SoundReverbDefinition','SoundAmbience::AmbienceDefinition','DialogResource','ActorAgentMapper','Procedural_LookAt','EnlightenData','BlendGraph','BlendGraphManager','T3OverlayData','D3DTexture','Map','FootSteps','Footsteps2','PreloadPackage::RuntimeDataScene','PreloadPackage::RuntimeDataDialog','InputMapper','LocomotionDB','Agent','SkeletonPose','WalkPath','LipSync2','Handle<D3DMesh>']}
def parse(path):
    b=open(path,'rb').read()
    assert b[:4]==b'5VSM'
    ncls=struct.unpack_from('<I',b,16)[0]
    off=20+ncls*12
    print(path.split('/')[-1], 'classes', ncls, [ (b[20+i*12:28+i*12][::-1].hex(), types.get(b[20+i*12:28+i*12][::-1].hex())) for i in range(ncls)])
    return b, off
for p in ['scene.rts','dlog.rtd']:
    b,off=parse(SP+'/spike2d/pp/'+p)
    print(' first bytes after classes', b[off:off+24].hex())
b,off=parse(SP+'/spike2d/pp/scene.rts')
blk,n=struct.unpack_from('<II',b,off)
ents=[struct.unpack_from('<QQ',b,off+8+16*i) for i in range(n)]
print('block',blk,'count',n,'end',off+8+16*n,'len',len(b))
tc=collections.Counter(); unres=0; ext=collections.Counter()
for nm,ty in ents:
    t=types.get('%016x'%ty, '%016x'%ty); tc[t]+=1
    f=byhash.get('%016x'%nm)
    if f: ext[f.rsplit('.',1)[-1]]+=1
    else: unres+=1
print('type crcs', tc.most_common(12)); print('resolved exts', ext.most_common(15), 'unresolved', unres)
names=sorted(byhash['%016x'%nm] for nm,ty in ents if '%016x'%nm in byhash)
json.dump(names, open(SP+'/spike2d/preload_scene.json','w'))
