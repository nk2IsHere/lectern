"""vkmap.py <Minecraft2.exe> <dir holding pefile and capstone>: the key handlers' VK -> input code switch
(0x1404783a0) decoded from its jump table, grouped by what each case returns."""
import sys,struct
sys.path.insert(0,sys.argv[2])
import pefile
from capstone import Cs,CS_ARCH_X86,CS_MODE_64
pe=pefile.PE(sys.argv[1],fast_load=True);base=pe.OPTIONAL_HEADER.ImageBase;img=pe.get_memory_mapped_image()
md=Cs(CS_ARCH_X86,CS_MODE_64)
def at(a,n=3):
    return '; '.join('%s %s'%(i.mnemonic,i.op_str) for i in md.disasm(img[a-base:a-base+32],a))
for d in md.disasm(img[0x1404786d8-base:0x1404786d8-base+8],0x1404786d8): print('default',d.mnemonic,d.op_str); break
out={}
for vk in range(1,0xe0):
    idx=img[0x1404788e8-base+vk-1]
    t=struct.unpack_from('<I',img,0x1404786dc-base+idx*4)[0]+base
    ins=list(md.disasm(img[t-base:t-base+16],t))[:2]
    s='; '.join('%s %s'%(i.mnemonic,i.op_str) for i in ins)
    out.setdefault(s,[]).append(vk)
for s,v in out.items(): print(s,'<-',' '.join(hex(x) for x in v))
