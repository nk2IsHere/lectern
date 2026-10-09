import struct
class R:
    def __init__(s,b,off=0,end=None): s.b=b; s.o=off; s.end=len(b) if end is None else end; s.trace=False
    def u8(s): v=s.b[s.o]; s.o+=1; return v
    def u16(s): v=struct.unpack_from('<H',s.b,s.o)[0]; s.o+=2; return v
    def u32(s): v=struct.unpack_from('<I',s.b,s.o)[0]; s.o+=4; return v
    def i32(s): v=struct.unpack_from('<i',s.b,s.o)[0]; s.o+=4; return v
    def u64(s): v=struct.unpack_from('<Q',s.b,s.o)[0]; s.o+=8; return v
    def f32(s): v=struct.unpack_from('<f',s.b,s.o)[0]; s.o+=4; return v
    def fs(s,n): v=struct.unpack_from('<%df'%n,s.b,s.o); s.o+=4*n; return v
    def bytes_(s,n): v=s.b[s.o:s.o+n]; s.o+=n; return v
    def string(s): n=s.u32(); v=s.b[s.o:s.o+n].decode('latin1'); s.o+=n; return v
    def bool_(s):
        v=s.u8(); assert v in (0x30,0x31,0,1), 'bad bool %x at %x'%(v,s.o-1); return v in (0x31,1)
    def block(s):
        start=s.o; n=s.u32(); return start+n
    def endblock(s,e,what=''):
        assert s.o==e, 'block %s end mismatch: at %x expected %x (diff %d)'%(what,s.o,e,e-s.o)
    def vec3(s): return s.fs(3)
    def bbox(s): return (s.fs(3),s.fs(3))
    def cnt(s,lim=200000):
        n=s.u32(); assert n<=lim, 'count %d too large at %x'%(n,s.o-4); return n
