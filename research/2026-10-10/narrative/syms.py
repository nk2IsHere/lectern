# Symbol resolver: file names (catalog crc64), TTK PropertySet-Keys list, printable strings from the exe + decrypted scripts.
import json, re, os, pickle, sys, subprocess
R='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative'
CACHE=R+'/symcache_%s.pkl'
BIN=R+'/bin/crc64'
def hash_strings(strs):
    data='\n'.join(s for s in strs if '\n' not in s and '\r' not in s).encode('latin-1')
    out=subprocess.run([BIN],input=data,capture_output=True).stdout.decode('latin-1')
    res={}
    for l in out.split('\n'):
        if '\t' in l:
            c,s=l.split('\t',1); res.setdefault(int(c,16),s)
    return res
def build(season='s1', extra_dirs=()):
    p=CACHE%season
    if os.path.exists(p): return pickle.load(open(p,'rb'))
    tab={}
    names=[l.rstrip('\n') for l in open(R+f'/{season}_names_all.txt',encoding='latin-1') if l.strip()]
    for c,s in hash_strings(names).items(): tab[c]='file:'+s
    strs=set()
    for l in open('/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/hashdb/PropertySet-Keys.txt',encoding='latin-1'):
        l=l.rstrip('\r\n')
        if l: strs.add(l)
    exes={'s1':['/Users/nk2/Desktop/mcsm/s1/GameApp.exe'],'s2':['/Users/nk2/Desktop/mcsm/s2/Minecraft2.exe']}[season]
    for exe in exes:
        b=open(exe,'rb').read()
        for m in re.finditer(rb'[\x20-\x7e]{3,200}',b): strs.add(m.group().decode('latin-1'))
        for m in re.finditer(rb'(?:[\x20-\x7e]\x00){3,200}',b): strs.add(m.group().decode('utf-16-le'))
    dirs=[R+'/lua-'+season]+list(extra_dirs)
    for d in dirs:
        if os.path.isdir(d):
            for root,_,fs in os.walk(d):
                for fn in fs:
                    bb=open(os.path.join(root,fn),'rb').read()
                    for m in re.finditer(rb'[\x20-\x7e]{2,200}',bb): strs.add(m.group().decode('latin-1'))
    h=hash_strings(strs)
    for c,s in h.items(): tab.setdefault(c,s)
    pickle.dump(tab,open(p,'wb'))
    return tab
