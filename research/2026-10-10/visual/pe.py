import struct, re, sys
class PE:
    def __init__(s,path):
        s.b=open(path,'rb').read()
        pe=struct.unpack_from('<I',s.b,0x3c)[0]
        s.machine,nsec=struct.unpack_from('<HH',s.b,pe+4)
        optsz=struct.unpack_from('<H',s.b,pe+20)[0]
        opt=pe+24
        magic=struct.unpack_from('<H',s.b,opt)[0]
        s.is64= magic==0x20b
        s.imagebase=struct.unpack_from('<Q',s.b,opt+24)[0] if s.is64 else struct.unpack_from('<I',s.b,opt+28)[0]
        s.secs=[]
        so=opt+optsz
        for i in range(nsec):
            name=s.b[so:so+8].rstrip(b'\0').decode(); vsz,va,rsz,rptr=struct.unpack_from('<IIII',s.b,so+8)
            s.secs.append((name,va,vsz,rptr,rsz)); so+=40
    def off2va(s,off):
        for n,va,vsz,rp,rs in s.secs:
            if rp<=off<rp+rs: return s.imagebase+va+off-rp
    def va2off(s,v):
        rva=v-s.imagebase
        for n,va,vsz,rp,rs in s.secs:
            if va<=rva<va+max(vsz,rs): return rp+rva-va
    def sec(s,name):
        for x in s.secs:
            if x[0]==name: return x
    def find_all(s,pat):
        return [m.start() for m in re.finditer(re.escape(pat),s.b)]
