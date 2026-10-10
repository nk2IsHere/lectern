# Throwaway probe: demangle MSVC RTTI type names from the exe, normalise like Telltale, measure class-hash coverage.
import struct,glob,re,collections,sys
def crc(b):
    p=0x42F0E1EBA9EA3693;c=0
    for x in b:
        c^=x<<56
        for _ in range(8): c=((c<<1)^p)&(2**64-1) if c>>63 else (c<<1)&(2**64-1)
    return c
PRIM={'C':'signed char','D':'char','E':'unsigned char','F':'short','G':'unsigned short','H':'int','I':'unsigned int','J':'long','K':'unsigned long','M':'float','N':'double','O':'long double','X':'void'}
PRIM2={'N':'bool','J':'__int64','K':'unsigned __int64','W':'wchar_t'}
class D:
    def __init__(s,t): s.t=t; s.i=0; s.names=[]
    def peek(s): return s.t[s.i] if s.i<len(s.t) else ''
    def take(s,n=1): v=s.t[s.i:s.i+n]; s.i+=n; return v
    def number(s):
        neg=False
        if s.peek()=='?': s.take(); neg=True
        c=s.take()
        if c.isdigit(): v=int(c)+1
        else:
            v=0
            while c!='@': v=v*16+(ord(c)-ord('A')); c=s.take()
        return -v if neg else v
    def simple(s):
        c=s.peek()
        if c.isdigit(): s.take(); return s.names[int(c)]
        if c=='?' and s.t[s.i+1]=='$':
            s.take(2); saved=s.names; s.names=[]
            nm=s.take(s.t.index('@',s.i)-s.i); s.take()
            nm2=nm; s.names.append(nm)
            args=[]
            while s.peek()!='@': args.append(s.arg())
            s.take(); s.names=saved
            full=f'{nm}<{",".join(args)}>'
            s.names.append(full); return full
        nm=s.take(s.t.index('@',s.i)-s.i); s.take(); s.names.append(nm); return nm
    def qname(s):
        parts=[]
        while s.peek()!='@': parts.append(s.simple())
        s.take()
        return '::'.join(reversed(parts))
    def arg(s):
        c=s.peek()
        if c=='$':
            s.take()
            k=s.take()
            if k=='0': return str(s.number())
            if k=='$' and s.peek()=='C': s.take(); return s.arg()
            raise ValueError('tmpl arg '+k)
        return s.typ()
    def typ(s):
        c=s.take()
        if c in PRIM: return PRIM[c]
        if c=='_': return PRIM2[s.take()]
        if c=='V': return 'class '+s.qname()
        if c=='U': return 'struct '+s.qname()
        if c=='W': s.take(); return 'enum '+s.qname()
        if c in 'PQ':
            if s.peek()=='E': s.take()
            q=s.take()  # A/B cv
            return s.typ()+' *'+(' const' if c=='Q' else '')
        if c=='A':
            if s.peek()=='E': s.take()
            s.take(); return s.typ()+' &'
        raise ValueError('typ '+c+' at '+s.t)
def demangle(m):
    d=D(m[4:])  # skip '.?AV' etc
    kind=m[3]
    if kind=='W': d.take()
    q=d.qname()
    return {'V':'class ','U':'struct ','W':'enum '}[kind]+q
def norm(s):
    for p in ('class ','struct ','enum ','std::'): s=s.replace(p,'')
    s=re.sub(r'basic_string<char,char_traits<char>,(StringAllocator|allocator)<char>\s*>','String',s.replace(' ',''))
    return s.replace(' ','')
exe=sys.argv[1]; arch=sys.argv[2:]
data=open(exe,'rb').read()
names=set(m.decode() for m in re.findall(rb'\.\?A[VUW][\x21-\x7e]+?@@(?=\x00)',data))
dem={}; fails=0
for m in names:
    try: dem[m]=demangle(m)
    except Exception as e: fails+=1
print('rtti names',len(names),'demangled',len(dem),'fail',fails)
table={}
for v in dem.values():
    n=norm(v); table.setdefault(crc(n.lower().encode()),n)
for p in ['int','float','bool','long','short','char','double','unsignedint','unsigned__int64','__int64','unsignedshort','unsignedchar','unsignedlong','signedchar','uint','uint64','int64','int8','int16','int32','uint8','uint16','uint32','Symbol','String','Flags','Vector2','Vector3','Vector4','Quaternion','Color','Transform','Rect','Polar','BoundingBox','Sphere']:
    table.setdefault(crc(p.lower().encode()),p)
for s in set(m.decode() for m in re.findall(rb'[A-Za-z_][A-Za-z0-9_:<>,\* ]{2,200}',data)):
    table.setdefault(crc(s.lower().encode()),s)
classes=collections.Counter()
for path in arch:
    with open(path,'rb') as f:
        if f.read(4)!=b'NCTT': continue
        f.read(12); nts,cnt=struct.unpack('<II',f.read(8)); ents=[struct.unpack('<QQIIHH',f.read(28)) for _ in range(cnt)]
        f.read(nts); base=f.tell()
        for e in ents:
            f.seek(base+e[1]); h=f.read(20)
            if h[:4] not in (b'5VSM',b'6VSM'): continue
            n=struct.unpack('<I',h[16:20])[0]
            for i in range(n):
                tc,vc=struct.unpack('<QI',f.read(12)); classes[tc]+=1
hit=[c for c in classes if c in table]; miss=[c for c in classes if c not in table]
print('class crcs',len(classes),'resolved',len(hit))
print('sample resolved',[table[c] for c in hit if '<' in table[c]][:15])
print('sample demangled', [norm(v) for v in list(dem.values())[:8]])
