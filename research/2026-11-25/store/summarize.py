"""Summarizes hash_slices.py's list for track C's survey: the bytes a
store keeping each content once would hold, by season and by folder; the
content shared across seasons; and the paths that hold different content
in different episodes (what a store addressed by path alone would mix up).

usage: python3 summarize.py <hashes.tsv>
"""
import collections
import sys


def season(sl):
    return 's1' if sl.startswith(('ep1', 'adv_forest')) else 's2'


def top(path):
    p = path.split('/')
    return p[0] if len(p) > 1 else '(root files)'


rows = []
with open(sys.argv[1]) as f:
    for line in f:
        _, sl, path, size, h = line.rstrip('\n').split('\t')
        rows.append((season(sl), sl, path, int(size), h))

GB = 1e9
total = collections.Counter()
unique = {}
seasons_of = collections.defaultdict(set)
by_top = collections.Counter()
by_top_unique = {}
paths = collections.defaultdict(set)
names_of = collections.defaultdict(set)
for s, sl, path, size, h in rows:
    total[s] += size
    unique[h] = size
    seasons_of[h].add(s)
    by_top[(s, top(path))] += size
    by_top_unique[(s, top(path), h)] = size
    paths[(s, path)].add(h)
    names_of[h].add(path)

print(f'files {len(rows):,}, distinct contents {len(unique):,}')
for s in ('s1', 's2'):
    u = sum(sz for h, sz in unique.items() if s in seasons_of[h])
    print(f'{s}: {total[s] / GB:6.2f} GB in slices, {u / GB:6.2f} GB once each')
both = sum(sz for h, sz in unique.items() if len(seasons_of[h]) == 2)
print(f'both seasons: {both / GB:.2f} GB of content in each')
store = sum(unique.values())
print(f'store: {store / GB:.2f} GB of {sum(total.values()) / GB:.2f} GB '
      f'({100 * (1 - store / sum(total.values())):.0f} % saved)')
print('\nby folder (slices -> once each), GB:')
tu = collections.Counter()
for (s, t, h), sz in by_top_unique.items():
    tu[(s, t)] += sz
for (s, t), sz in sorted(by_top.items(), key=lambda x: -x[1])[:30]:
    print(f'  {s} {t:24} {sz / GB:7.2f} -> {tu[(s, t)] / GB:7.2f}')
mixed = [(k, v) for k, v in paths.items() if len(v) > 1]
mixed_by_top = collections.Counter((s, top(p)) for (s, p), _ in mixed)
print(f'\npaths with different contents across episodes: {len(mixed):,}')
for (s, t), n in mixed_by_top.most_common(20):
    print(f'  {s} {t:24} {n:,}')
renamed = sum(1 for h, n in names_of.items() if len(n) > 1)
renamed_bytes = sum(unique[h] for h, n in names_of.items() if len(n) > 1)
print(f'\ncontents under more than one path: {renamed:,} ({renamed_bytes / GB:.2f} GB)')
