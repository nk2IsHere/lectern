POLY=0x42F0E1EBA9EA3693
M=(1<<64)-1
T=[]
for i in range(256):
    c=i<<56
    for _ in range(8):
        c=((c<<1)^POLY)&M if c&(1<<63) else (c<<1)&M
    T.append(c)
def crc64(s):
    c=0
    for b in s.lower().encode():
        c=T[((c>>56)^b)&0xff]^((c<<8)&M)
    return '%016x'%c
