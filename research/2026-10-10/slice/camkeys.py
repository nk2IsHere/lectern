import sys; sys.path.insert(0, sys.argv[1])
from crc import crc64
targets={'68af6db96e0722fb':600,'a78605bf8a5bb6d9':0.25}
c=[]
for a in ['Clip Plane','Clip','Plane','Clipping Plane','Clip Distance','Clipping','Clip Plane Distance']:
    for b in ['Far','Near']:
        for fmt in ['{a} {b}','{b} {a}','Camera {a} {b}','Camera {b} {a}','{b}{a}','{b} Clip Plane','Camera {b} Clip']:
            c.append(fmt.format(a=a,b=b))
c+=['Far Clip','Near Clip','Far','Near','Camera Far Plane','Camera Near Plane','Far Plane','Near Plane','Far Clip Plane','Near Clip Plane']
for n in set(c):
    h=crc64(n)
    if h in targets: print(h, n)
