import sys, json, collections; sys.path.insert(0, sys.argv[1])
from crc import crc64
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
cands=['WalkPath','PropertySet','AnimOrChore','Rule','Rules','ActingPaletteClass','Procedural_LookAt','D3DMesh','Dlg','Scene','StyleIdleTransitionsRes','LanguageResProxy','SoundData','SoundAmbience::AmbienceDefinition','SoundReverbDefinition','SoundBusSnapshot::Snapshot','SoundEventSnapshotData','SoundEventBankDummy','SoundMusicData','DialogResource','Agent','T3Texture','ParticleProperties','PhonemeTable','LipSync2','EventStorage','ChoreInst','Animation','Chore','LanguageRes','SoundEventData','Skeleton','WalkBoxes','Font','ParticleSprite','ActorAgentMapper','PreloadPackage::RuntimeDataScene','Procedural_LookAt_Value','FootSteps','Footsteps2','StyleGuide','StyleGuideRef','LightProbeData','AgentMap','KeyframedValue<Transform>','BlendGraph','BlendGraphManager','InverseKinematics','InverseKinematicsAttach','PathTo','Procedural_LookAt::EnumLookAtComputeStage','Trigger','Mover','EnlightenData']
m={crc64(c):c for c in cands}
nonefile=collections.Counter()
def walk(s,cn):
    for i,r in enumerate(s['res']):
        if r['type'] in ('bc6b9f28cc33a947','f9f4a9c47b852d14'): print(cn, r['type'], m.get(r['type']), r['hash'])
        if r['type']=='Animation' and not r['file']: nonefile[(cn,r['hash'])]+=1
        if r['embedded']: walk(r['embedded'], cn+'#emb')
for n,s in cl.items():
    if s: walk(s,n)
print('anm without file', len(nonefile), list(nonefile)[:10])
