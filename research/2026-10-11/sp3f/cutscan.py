"""Byte-scan extracted .chore files for embedded chore cuts named "(<cut>) <own file name>".

An embedded chore cut serializes its mName as a length-prefixed string "(<cut name>) <chore>",
so a raw search finds every chore that carries cuts without parsing. The cut's ChoreResource
has mResName = CRC64 of that name, serialized as [i32 mVersion][u64 mResName][f32 mResLength]
[i32 mPriority][i32 mFlags]; flags & 0x4000 marks the master cut that Chore::Play substitutes
(GameApp.exe 0x6eda60 -> 0x6ec000). A cut marked "*" below is the master cut.

usage: python3 -I cutscan.py <extract-root (archive/name layout)> [--episode-filter SUBSTR]
Prints: counts per cut name and per archive, and every chore with its cut names.
Research aid; reads game files, prints names only.
"""
import os, re, sys, struct, collections
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '2026-10-10', 'sp3', 'scenario'))
import dlgflat


def main():
    root = sys.argv[1]
    filt = sys.argv[sys.argv.index('--episode-filter') + 1] if '--episode-filter' in sys.argv else None
    by_cut = collections.Counter()
    seen = {}
    for arch in sorted(os.listdir(root)):
        if filt and filt not in arch:
            continue
        d = os.path.join(root, arch)
        for f in sorted(os.listdir(d)):
            b = open(os.path.join(d, f), 'rb').read()
            pat = re.compile(rb'\((?P<cut>[ -~]{1,60}?)\) ' + re.escape(f.encode('latin-1')))
            cuts = []
            for c in sorted({m.group('cut').decode('latin-1') for m in pat.finditer(b)}):
                key = int(dlgflat.crc64(f'({c}) {f}'), 16).to_bytes(8, 'little')
                flags, i = 0, b.find(key)
                while i >= 4:
                    if struct.unpack_from('<i', b, i - 4)[0] == 2 and i + 20 <= len(b):
                        flags |= struct.unpack_from('<i', b, i + 16)[0]
                    i = b.find(key, i + 1)
                cuts.append(c + (' *' if flags & 0x4000 else ''))
            if cuts and f not in seen:
                seen[f] = (arch, cuts)
                for c in cuts:
                    by_cut[c] += 1
    print(f'{len(seen)} distinct chores carry named cuts; '
          f'{sum(1 for _, cs in seen.values() if any(c.endswith(" *") for c in cs))} have a master cut (*)')
    for c, n in by_cut.most_common():
        print(f'  {n:5d}  ({c})')
    for f, (arch, cuts) in sorted(seen.items()):
        print(f'{f}\t{arch}\t{cuts}')


if __name__ == '__main__':
    main()
