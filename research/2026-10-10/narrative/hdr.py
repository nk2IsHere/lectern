import sys,struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
from names import name
for p in sys.argv[1:]:
    b=open(p,'rb').read()
    mg,ds,dbg,asy,n=struct.unpack_from('<4sIIII',b,0)
    print(p.split('/')[-1], mg, 'default',ds,'debug',dbg,'async',asy,'n',n,'filesize',len(b), 'hdr',20+12*n)
    for i in range(n):
        c,v=struct.unpack_from('<QI',b,20+12*i)
        print('   %-60s %08x'%(name(c),v))
