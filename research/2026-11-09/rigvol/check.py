# check.py <oracle st dir> <pose.json> <bones.json>: each rig self-shadow pass of an oracle capture (its
# BufferCamera: ortho size, near, far, the centre it looks at) against the posed bone-sphere volume of
# every agent pose_dump.dart wrote, the best match per pass and its largest difference.
import json, sys
import numpy as np
st=sys.argv[1].rstrip('/')+'/'; tag=st
B=json.load(open(sys.argv[3])); P=json.load(open(sys.argv[2]))
VS='vs.03d96b9d3994fe8287a28c650f77998b'
rig={}
for l in open(st+'frame.jsonl'):
    e=json.loads(l); s=e.get('stages',{}).get('Vertex')
    if s and s['shader']==VS and e.get('viewport',[0,0,0])[2]==504.0: rig.setdefault(e['pass'],e)
def norm(s): return format(int(s,16)&(2**64-1),'016x')
def volume(a, kind='sphere', vis=False):
    lo=np.full(3,np.inf); hi=np.full(3,-np.inf)
    for stem,m in a['meshes'].items():
        if vis and m['hidden']: continue
        e=B.get(stem+'.d3dmesh')
        if not e or m['skin'] is None: continue
        pal=[norm(x) for x in m['palette']]; sk=np.array(m['skin']).reshape(-1,3,4)
        for be in e['bones']:
            nm=norm(be['mBoneName'])
            if nm not in pal: continue
            S=sk[pal.index(nm)]
            cc=S[:,:3]@np.array(be['mBoundingSphere']['mCenter'])+S[:,3]; r=be['mBoundingSphere']['mRadius']
            lo=np.minimum(lo,cc-r); hi=np.maximum(hi,cc+r)
    return lo,hi
for p,e in sorted(rig.items()):
    cam=np.frombuffer(open(st+'blob/%s.bin'%e['stages']['Vertex']['cb']['cb0'],'rb').read(),dtype='<f4').astype(float)
    Pm=cam[48:64].reshape(4,4); V=cam[64:80].reshape(4,4); Vr=V[:3,:3]
    h=np.array([1/Pm[0,0],1/Pm[1,1],0.5/abs(Pm[2,2])]); hd=(cam[22]+cam[23])/4
    cexe=cam[32:35]+2*hd*(-Vr[:,2])
    best=None
    for name,a in P.items():
        lo,hi=volume(a)
        if not np.isfinite(lo).all(): continue
        W=np.array(a['world']).reshape(4,4).T; R=W[:3,:3]; t=W[:3,3]
        ee=(hi-lo)/2; cc=(hi+lo)/2
        hv=np.abs(Vr.T@R)@ee; hw=np.linalg.norm(np.abs(R)@ee); cw=R@cc+t
        err=np.abs(hv-h).max()+abs(hw-hd)+np.abs(cw-cexe).max()
        if best is None or err<best[0]: best=(err,name,hv,hw,cw)
    err,name,hv,hw,cw=best
    print('%s pass %d: exe half %s hd %.3f centre %s | %s rule half %s hd %.3f centre %s  max err %.4f' % (tag,p,np.round(h,3),hd,np.round(cexe,3),name,np.round(hv,3),hw,np.round(cw,3),err))
