# Offline decoder for CompressedSkeletonPoseKeys (v1, S1), reconstructed from GameApp.exe 0x843910 (see REPORT).
import struct, math
def decode(d, qmode='hamilton'):
    H=lambda o: struct.unpack_from('<4f',d,o)
    minDV,rngDV,minDQ,rngDQ,minV,rngV=[H(o) for o in (0,16,32,48,64,80)]
    B,S,V,K=struct.unpack_from('<4i',d,96)
    bones=list(struct.unpack_from('<%dQ'%B,d,0x80))
    A=0x80+8*B; Dlt=A+B*V*16; T=Dlt+B*(S-V)*8; Dt=T+4*S
    times=list(struct.unpack_from('<%df'%S,d,T)); runs=list(struct.unpack_from('<%dI'%K,d,Dt))
    G=(B+3)//4
    def absample(j):
        out=[]
        base=A+16*B*j
        for g in range(G):
            W=[struct.unpack_from('<4I',d,base+64*g+16*k) for k in range(4)]
            for lane in range(4):
                w0,w1,w2,w3=(W[0][lane],W[1][lane],W[2][lane],W[3][lane])
                tx=(w0&0x3ff)|((w1&0x3ff)<<10); ty=((w0>>10)&0x7ff)|(((w1>>10)&0x7ff)<<11); tz=((w0>>21)&0x7ff)|(((w1>>21)&0x7ff)<<11)
                qx=(w2&0x3ff)|((w3&0x3ff)<<10); qy=((w2>>10)&0x7ff)|(((w3>>10)&0x7ff)<<11); qz=((w2>>21)&0x7ff)|(((w3>>21)&0x7ff)<<11)
                t=(tx*rngV[0]/1048575+minV[0], ty*rngV[1]/4194303+minV[1], tz*rngV[2]/4194303+minV[2])
                x=qx*2/1048575-1; y=qy*2/4194303-1; z=qz*2/4194303-1
                out.append((t,(x,y,z,math.sqrt(max(0.0,1-x*x-y*y-z*z)))))
        return out[:B]
    def dsample(k,prev):
        out=[]
        base=Dlt+8*B*k
        for g in range(G):
            X0=struct.unpack_from('<4I',d,base+32*g); X1=struct.unpack_from('<4I',d,base+32*g+16)
            for lane in range(4):
                b=4*g+lane
                if b>=B: break
                a,c=X0[lane],X1[lane]
                dt=((a&0x3ff)*rngDV[0]/1023+minDV[0], ((a>>10)&0x7ff)*rngDV[1]/2047+minDV[1], ((a>>21)&0x7ff)*rngDV[2]/2047+minDV[2])
                dx=(c&0x3ff)*rngDQ[0]/1023+minDQ[0]; dy=((c>>10)&0x7ff)*rngDQ[1]/2047+minDQ[1]; dz=((c>>21)&0x7ff)*rngDQ[2]/2047+minDQ[2]
                dw=math.sqrt(max(0.0,1-dx*dx-dy*dy-dz*dz))
                (pt,(px,py,pz,pw))=prev[b]
                t=(pt[0]+dt[0],pt[1]+dt[1],pt[2]+dt[2])
                if qmode=='hamilton':
                    q=(pw*dx+px*dw+py*dz-pz*dy, pw*dy+py*dw+pz*dx-px*dz, pw*dz+pz*dw+px*dy-py*dx, pw*dw-px*dx-py*dy-pz*dz)
                else:  # literal transcription of observed asm for w
                    q=(pw*dx+px*dw+py*dz-pz*dy, pw*dy+py*dw+pz*dx-px*dz, pw*dz+pz*dw+px*dy-py*dx, pw*dw+px*dx+py*dy-pz*dz)
                out.append((t,q))
        return out
    poses=[]; prev=[((0.0,0.0,0.0),(0.0,0.0,0.0,1.0))]*B; ai=0; di=0
    for j in range(K):
        for _ in range(runs[j]):
            prev=dsample(di,prev); di+=1; poses.append(prev)
        if j<V:
            prev=absample(ai); ai+=1; poses.append(prev)
    return dict(bones=bones,B=B,S=S,V=V,K=K,times=times,runs=runs,poses=poses,usedAbs=ai,usedDelta=di)
