# Offline decoder for CompressedSkeletonPoseKeys2 (S2), reconstructed from Minecraft2.exe 0x14068acc0 (see REPORT).
import struct, math
def decode(d):
    f=lambda o: struct.unpack_from('<f',d,o)[0]
    minDV=struct.unpack_from('<3f',d,0x00); rngDV=struct.unpack_from('<3f',d,0x0c)
    minDQ=struct.unpack_from('<3f',d,0x18); rngDQ=struct.unpack_from('<3f',d,0x24)
    minV=struct.unpack_from('<3f',d,0x30); rngV=struct.unpack_from('<3f',d,0x3c)
    trange=f(0x48); nb=struct.unpack_from('<H',d,0x4c)[0]; u4e=struct.unpack_from('<H',d,0x4e)[0]
    sds=struct.unpack_from('<I',d,0x50)[0]
    bones=list(struct.unpack_from('<%dQ'%nb,d,0x60+sds))
    hdr_off=0x60+sds+8*nb
    vs=0x60  # shared value stream
    packs={'absV':[],'dV':[],'absQ':[],'dQ':[]}
    cnt={'absV':4,'dV':4,'absQ':4,'dQ':4}
    def load(kind):
        nonlocal vs
        if kind in ('dV','dQ'):
            w=struct.unpack_from('<4I',d,vs); vs+=16
            mn,rg=(minDV,rngDV) if kind=='dV' else (minDQ,rngDQ)
            out=[]
            for x in w:
                a=(x&0x3ff)*rg[0]/1023+mn[0]; b=((x>>10)&0x7ff)*rg[1]/2047+mn[1]; c=((x>>21)&0x7ff)*rg[2]/2047+mn[2]
                out.append((a,b,c) if kind=='dV' else (a,b,c,math.sqrt(max(0.0,1-a*a-b*b-c*c))))
            return out
        lo=struct.unpack_from('<4I',d,vs); hi=struct.unpack_from('<4I',d,vs+16); vs+=32
        out=[]
        for l,h in zip(lo,hi):
            A=(l&0x3ff)|((h&0x3ff)<<10); B=((l>>10)&0x7ff)|(((h>>10)&0x7ff)<<11); C=((l>>21)&0x7ff)|(((h>>21)&0x7ff)<<11)
            if kind=='absV':
                out.append((A*rngV[0]/1048575+minV[0], B*rngV[1]/4194303+minV[1], C*rngV[2]/4194303+minV[2]))
            else:
                a=A*1.349e-06-0.70710677; b=B*3.37e-07-0.70710677; c=C*3.37e-07-0.70710677
                out.append((a,b,c,math.sqrt(max(0.0,1-a*a-b*b-c*c))))
        return out
    def take(kind):
        if cnt[kind]==4: packs[kind]=load(kind); cnt[kind]=0
        v=packs[kind][cnt[kind]]; cnt[kind]+=1; return v
    tracks={}  # (bone, 'R'|'T') -> list of (time, value, flags)
    cur={}
    o=hdr_off; nkeys=0
    while o+4<=len(d):
        w=struct.unpack_from('<I',d,o)[0]; o+=4; nkeys+=1
        t=(w&0xffff)/65535.0*trange; bone=(w>>16)&0xfff; rot=bool(w&0x40000000); delta=bool(w&0x80000000); sel=(w>>28)&3
        key=(bone,'R' if rot else 'T')
        if rot:
            if delta:
                dq=take('dQ'); px,py,pz,pw=cur.get(key,(0.0,0.0,0.0,1.0)); dx,dy,dz,dw=dq
                q=(pw*dx+px*dw+py*dz-pz*dy, py*dw+pw*dy+pz*dx-px*dz, pz*dw+pw*dz+px*dy-py*dx, pw*dw-px*dx-py*dy-pz*dz)
            else:
                arr=take('absQ')
                q=tuple(arr[sel^j] for j in range(4))
            cur[key]=q
        else:
            if delta:
                dv=take('dV'); p=cur.get(key,(0.0,0.0,0.0)); v=(p[0]+dv[0],p[1]+dv[1],p[2]+dv[2])
            else: v=take('absV')
            cur[key]=v
        tracks.setdefault(key,[]).append((t,cur[key],delta))
    return dict(timeRange=trange,boneCount=nb,u4e=u4e,sampleDataSize=sds,bones=bones,tracks=tracks,valueStreamEnd=vs,valueStreamExpectedEnd=0x60+sds,nkeys=nkeys,headerBytes=len(d)-hdr_off)
