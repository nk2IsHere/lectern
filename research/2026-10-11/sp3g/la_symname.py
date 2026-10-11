"""Name Telltale Symbol CRC64s by hashing every printable string in GameApp.exe (and extra
word lists). usage: python3 -I la_symname.py <hex64>... | --json <prop.json>...
Research aid; reads game files, writes a cache under /Volumes/external/mcsm-data/research/2026-10-11/sp3g/."""
import json, os, re, sys, pickle
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '2026-10-10', 'sp3', 'scenario'))
import dlgflat
EXE = '/Users/nk2/Desktop/mcsm/s1/GameApp.exe'
CACHE = '/Volumes/external/mcsm-data/research/2026-10-11/sp3g/lookat/symcache.pkl'
EXTRA = '/Volumes/external/mcsm-data/research/2026-10-11/sp3g/lookat/extra_names.txt'
def table():
    if os.path.exists(CACHE):
        return pickle.load(open(CACHE, 'rb'))
    b = open(EXE, 'rb').read()
    names = set(m.group().decode('latin1') for m in re.finditer(rb'[\x20-\x7e]{3,120}', b))
    for root in ['/Volumes/external/mcsm-data/research/2026-10-10/sp3/scenario/pseudo']:
        for f in os.listdir(root):
            for m in re.finditer(r'"([^"\n]{2,120})"', open(os.path.join(root, f), encoding='latin1').read()):
                names.add(m.group(1))
    t = {}
    for n in names:
        t.setdefault(dlgflat.crc64(n), n)
    pickle.dump(t, open(CACHE, 'wb'))
    return t
def main():
    t = table()
    if os.path.exists(EXTRA):
        for n in open(EXTRA).read().splitlines():
            if n: t.setdefault(dlgflat.crc64(n), n)
    args = sys.argv[1:]
    if args and args[0] == '--json':
        for f in args[1:]:
            s = open(f).read()
            for h in sorted(set(re.findall(r'"\$sym": "([0-9a-f]{16})"(?!,\s*"name")', s))):
                print(f'{h} = {t.get(h, "?")}')
        return
    for h in args:
        print(f'{h} = {t.get(h.lower(), "?")}')
if __name__ == '__main__':
    main()
