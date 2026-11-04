"""ours_as_exe.py <replay dir>: renames the targets a replay of our own plan wrote (ours/<name>.bin,
<name>.L<k>.bin) to the exe's resource names (r<res>.bin) by s2_plan_check's targets.json into <replay>/as_exe/ours, so
research/2026-11-03/s2r/compare_targets.py compares our CPU-built frame with the oracle capture's
targets. A target the exe reuses for several of ours keeps the last of ours in the plan's order."""
import json, os, sys

rp = sys.argv[1]
pairs = json.load(open(os.path.join(rp, 'targets.json')))
ours = os.path.join(rp, 'ours')
out = os.path.join(rp, 'as_exe', 'ours')
os.makedirs(out, exist_ok=True)
for name, res in pairs.items():
    for f in os.listdir(ours):
        stem, _, rest = f.partition('.')
        if stem != name:
            continue
        dst = os.path.join(out, res + (('.' + rest[:-4]) if rest != 'bin' else '') + '.bin')
        if os.path.exists(dst):
            os.remove(dst)
        os.link(os.path.join(ours, f), dst)
print('%d files in %s' % (len(os.listdir(out)), out))
