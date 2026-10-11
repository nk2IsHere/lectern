"""Grep extracted Telltale files for symbol CRC64s (little-endian u64) and/or ASCII strings.

usage: python3 -I symgrep.py <root-dir> <term>...
  term: 16-hex-digit CRC64 (searched as LE u64), or 'name:<text>' (CRC64 of the lowercased
        text, via the scenario dlgflat.crc64), or 'str:<text>' (raw ASCII bytes).
Prints <relative path>: <term> @offsets. Research aid; reads game files, writes nothing.
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '2026-10-10', 'sp3', 'scenario'))
import dlgflat


def pat(term):
    if term.startswith('str:'):
        return term, term[4:].encode('latin-1')
    if term.startswith('name:'):
        h = dlgflat.crc64(term[5:])
        return f'{term} ({h})', int(h, 16).to_bytes(8, 'little')
    return term, int(term, 16).to_bytes(8, 'little')


def main():
    root, terms = sys.argv[1], [pat(t) for t in sys.argv[2:]]
    for dp, _, fs in os.walk(root):
        for f in fs:
            p = os.path.join(dp, f)
            try:
                b = open(p, 'rb').read()
            except OSError:
                continue
            for label, pb in terms:
                i = b.find(pb)
                if i >= 0:
                    offs = []
                    while i >= 0 and len(offs) < 6:
                        offs.append(i); i = b.find(pb, i + 1)
                    print(f'{os.path.relpath(p, root)}: {label} @{offs}')


if __name__ == '__main__':
    main()
