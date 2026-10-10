import sys, struct, glob, os, collections
sys.path.insert(0, sys.argv[1])
from ttprobe import *
OUT = sys.argv[2]
def declua(data, season):
    m = data[:4]
    bf = BF(KEYS[season])
    if m == b'\x1bLEn':
        return 'LEn', b'\x1bLua' + bf.decrypt(data[4:])
    if m == b'\x1bLEo':
        return 'LEo', bf.decrypt(data[4:])
    return 'plain:'+repr(m), data
for season in ('s1','s2'):
    stats = collections.Counter()
    for p in sorted(glob.glob(f'/Users/nk2/Desktop/mcsm/{season}/Archives/*.lua')):
        data = open(p,'rb').read()
        kind, dec = declua(data, season)
        what = 'bytecode v%02x' % dec[4] if dec[:4]==b'\x1bLua' else ('source' if dec[:1].isascii() and dec[:200].decode('latin1').isprintable() or b'\n' in dec[:200] else 'unknown:'+repr(dec[:8]))
        stats[(os.path.basename(p).split('_')[1] if p.count('_')>1 else '', kind, what)] += 1
        if os.path.basename(p) in ('_resdesc_50_Boot.lua','_resdesc_50_Menu.lua','_resdesc_50_JesseMale101.lua','_resdesc_50_Project.lua','_rescdesc_50_version_101.lua','_resdesc_50_French102.lua','_resdesc_50_Engine_Lua.lua') or kind=='LEn':
            open(os.path.join(OUT, season+'_'+os.path.basename(p)),'wb').write(dec)
    print(season, dict(stats))
