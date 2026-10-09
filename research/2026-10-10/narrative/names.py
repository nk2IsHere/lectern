# CRC64/ECMA-182 + name table from TTK global vdb type names (and member type names)
import json,re
POLY=0x42F0E1EBA9EA3693
_T=[]
for i in range(256):
    c=i<<56
    for _ in range(8):
        c=((c<<1)^POLY) if c&(1<<63) else (c<<1)
        c&=0xFFFFFFFFFFFFFFFF
    _T.append(c)
def crc64(s):
    if isinstance(s,str): s=s.lower().encode('latin-1')
    c=0
    for b in s: c=_T[((c>>56)^b)&0xFF]^((c<<8)&0xFFFFFFFFFFFFFFFF)
    return c
G='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/versiondb/global.vdb.json'
_g=json.load(open(G))
VDB={}
for e in _g: VDB.setdefault(e['type'],{})[e['crc32']]=e['members']
TYPENAMES=set(VDB)
for e in _g:
    for m in e['members']: TYPENAMES.add(m['type'])
EXTRA=['int','long','unsignedint','int8','uint8','int16','uint16','int32','uint32','int64','uint64','__int64','unsigned__int64','float','double','bool','String','Symbol','char','short','ushort',
 'Handle<D3DMesh>','Handle<PropertySet>','Handle<Chore>','Handle<Scene>','Handle<WalkBoxes>','Handle<Dlg>','Handle<T3Texture>','Handle<Skeleton>','Handle<Animation>','Handle<SoundData>','Handle<LanguageDB>','Handle<Font>','Handle<SoundAmbience::AmbienceDefinition>','Handle<AnimOrChore>','Handle<StyleGuide>','Handle<InputMapper>','Handle<Rules>','Handle<AgentMap>','Handle<T3OverlayData>','Handle<ParticleProperties>','Handle<LightProbeData>','Handle<SoundEventBankDummy>','Handle<SoundReverbDefinition>','Handle<PhonemeTable>','Handle<BlendGraph>','Handle<BlendGraphManager>','Handle<EnlightenData>','Handle<TransitionMap>','Handle<Rule>','Handle<DlgSystemSettings>','Handle<ParticleSprite>','Handle<LanguageResource>',
 'DCArray<Symbol>','DCArray<String>','DCArray<int>','DCArray<float>','DCArray<Handle<D3DMesh>>','DCArray<Handle<T3Texture>>','DCArray<Handle<Scene>>','DCArray<HandleLock<Scene>>','Set<Symbol,less<Symbol>>','Set<String,less<String>>','Map<Symbol,float,less<Symbol>>','Map<String,String,less<String>>','Map<Symbol,Symbol,less<Symbol>>','Map<String,int,less<String>>','Map<Symbol,int,less<Symbol>>','Map<int,Symbol,less<int>>','List<String>','List<Symbol>','DCArray<Vector3>','DCArray<Color>','DCArray<bool>','DCArray<Handle<PropertySet>>','DCArray<Handle<Chore>>','DCArray<Handle<Dlg>>','List<Handle<PropertySet>>','List<Handle<Chore>>','List<Handle<D3DMesh>>','List<Handle<Scene>>','List<Handle<T3Texture>>','List<int>','List<float>','List<Color>','List<PropertySet>','List<Vector3>','List<bool>','DCArray<unsignedint>','Set<int,less<int>>','Set<unsignedint,less<unsignedint>>','Map<int,int,less<int>>','Map<String,float,less<String>>','Map<Symbol,String,less<Symbol>>','Map<String,Symbol,less<String>>','SArray<int,3>','SArray<float,3>','Map<int,String,less<int>>','Map<String,bool,less<String>>','Map<Symbol,bool,less<Symbol>>','Set<Handle<D3DMesh>,less<Handle<D3DMesh>>>','Map<String,Vector3,less<String>>','Map<Symbol,Vector3,less<Symbol>>','DCArray<Vector2>','List<Vector2>','DCArray<PropertySet>','DCArray<Transform>','List<Transform>','List<Symbol>','List<Quaternion>','DCArray<Quaternion>','Set<Symbol,less<Symbol>>','Map<Symbol,Handle<PropertySet>,less<Symbol>>','Map<String,Handle<PropertySet>,less<String>>','ScriptEnum','EnumBase','AnimOrChore','LocationInfo','Polar','Color','Transform','Vector2','Vector3','Vector4','Quaternion','Rect','Sphere','BoundingBox','PhonemeKey','TRange<float>','TRange<unsignedint>','TRect<float>','SoundEventName<0>','SoundEventName<1>','SoundEventName<2>','LogicGroup','Rule','Rules','Flags','KeyframedValue<float>','CompressedPathBlockingValue::CompressedPathInfoKey']
NAMES={}
def add(n):
    n2=n.replace(' ','')
    NAMES[crc64(n2)]=n2
for n in TYPENAMES: add(n)
for n in EXTRA: add(n)
def name(c): return NAMES.get(c, '#%016x'%c)
