import struct
def c565(c): return (((c>>11)&31)*255//31, ((c>>5)&63)*255//63, (c&31)*255//31)
def bc1_block(blk):
    c0,c1,bits=struct.unpack('<HHI',blk)
    p0=c565(c0); p1=c565(c1)
    if c0>c1: pal=[p0+(255,),p1+(255,),tuple((2*a+b)//3 for a,b in zip(p0,p1))+(255,),tuple((a+2*b)//3 for a,b in zip(p0,p1))+(255,)]
    else: pal=[p0+(255,),p1+(255,),tuple((a+b)//2 for a,b in zip(p0,p1))+(255,),(0,0,0,0)]
    return [pal[(bits>>(2*i))&3] for i in range(16)]
def bc4_block(blk):
    a0,a1=blk[0],blk[1]; bits=int.from_bytes(blk[2:8],'little')
    if a0>a1: pal=[a0,a1]+[((6-i)*a0+(i+1)*a1)//7 for i in range(6)]
    else: pal=[a0,a1]+[((4-i)*a0+(i+1)*a1)//5 for i in range(4)]+[0,255]
    return [pal[(bits>>(3*i))&7] for i in range(16)]
def bc3_block(blk):
    a=bc4_block(blk[:8]); c=bc1_block(blk[8:])
    return [(c[i][0],c[i][1],c[i][2],a[i]) for i in range(16)]
def decode(fmt,data,w,h):
    bs={64:8,66:16,67:8,68:16}[fmt]
    bw=(w+3)//4; bh=(h+3)//4
    out=bytearray(w*h*4)
    for by in range(bh):
        for bx in range(bw):
            blk=data[(by*bw+bx)*bs:(by*bw+bx+1)*bs]
            if fmt==64: px=bc1_block(blk)
            elif fmt==66: px=bc3_block(blk)
            elif fmt==67: px=[(v,v,v,255) for v in bc4_block(blk)]
            elif fmt==68:
                r=bc4_block(blk[:8]); g=bc4_block(blk[8:]); px=[(r[i],g[i],0,255) for i in range(16)]
            for i in range(16):
                x=bx*4+i%4; y=by*4+i//4
                if x<w and y<h: out[(y*w+x)*4:(y*w+x)*4+4]=bytes(px[i])
    return bytes(out)
