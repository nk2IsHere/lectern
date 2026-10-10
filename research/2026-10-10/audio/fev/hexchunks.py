import struct, sys
from collections import defaultdict
def walk(data, off, end, path, out):
    while off < end:
        cid = data[off:off+4].decode('latin1'); size = struct.unpack_from('<I', data, off+4)[0]
        if cid in ('LIST','RIFF'):
            t = data[off+8:off+12].decode('latin1')
            p = path + ['%s(%s)'%(cid,t)]
            out.append(('/'.join(p), off, size))
            walk(data, off+12, off+8+size, p, out)
        else:
            out.append(('/'.join(path+[cid]), off, size))
            if cid == 'SND ': pass
        off += 8 + size + (size & 1)
fn = sys.argv[1]; want = sys.argv[2]; n = int(sys.argv[3]) if len(sys.argv)>3 else 3
data = open(fn,'rb').read()
out=[]; walk(data, 12, len(data), [], out)
k=0
for p,off,size in out:
    if p.endswith('/'+want) or p.split('/')[-1]==want:
        body = data[off+8:off+8+size]
        print('%s @%#x size %d' % (p, off, size))
        for i in range(0, min(size, 256), 16):
            print('   %04x  %s' % (i, ' '.join('%02x'%b for b in body[i:i+16])))
        k+=1
        if k>=n: break
