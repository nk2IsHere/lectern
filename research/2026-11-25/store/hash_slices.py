"""Hashes every file of the live slices for track C's survey (the prismarine
project plan): one line per file, `season slice path size sha256`, into
argv[1] (TSV). Resumes: files already listed are skipped. Read-only on the
slices.

usage: python3 hash_slices.py <out.tsv> <slices dir>...
"""
import hashlib
import os
import sys

out, roots = sys.argv[1], sys.argv[2:]
done = set()
if os.path.exists(out):
    with open(out) as f:
        for line in f:
            p = line.split('\t')
            if len(p) == 5:
                done.add((p[1], p[2]))
with open(out, 'a') as w:
    for root in roots:
        season = os.path.basename(os.path.dirname(root.rstrip('/')))
        for sl in sorted(os.listdir(root)):
            base = os.path.join(root, sl)
            if not os.path.isdir(base):
                continue
            n = 0
            for d, _, files in os.walk(base):
                for name in files:
                    full = os.path.join(d, name)
                    rel = os.path.relpath(full, base)
                    if (sl, rel) in done or os.path.islink(full):
                        continue
                    h = hashlib.sha256()
                    with open(full, 'rb') as f:
                        while chunk := f.read(1 << 22):
                            h.update(chunk)
                    w.write(f'{season}\t{sl}\t{rel}\t{os.path.getsize(full)}\t{h.hexdigest()}\n')
                    n += 1
            w.flush()
            print(f'{season} {sl}: {n} files', flush=True)
