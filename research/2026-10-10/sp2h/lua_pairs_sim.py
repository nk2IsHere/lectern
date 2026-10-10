"""Simulate Lua 5.2.3 `pairs()` order over `_resourceRegistry` for random string-hash seeds.

GameApp.exe (S1) embeds Lua 5.2.3 with the stock per-state hash seed (lua_newstate 0xa11c80 calls
_time64 0xb53949 and hashes {L, &h, luaO_nilobject, lua_newstate} with luaS_hash 0xa17ec0; the
seed lives at global_State+0x2c and internshrstr 0xa180c0 uses it). AssembleResources walks
`pairs(_resourceRegistry)`, so the visit order of description names changes from launch to launch.
This replays ltable.c 5.2.3 (mainposition, getfreepos, luaH_newkey, rehash/luaH_resize, luaH_next)
for string keys only.

usage: python3 -I lua_pairs_sim.py <sets.tsv> [nseeds] [--show-sets a,b,...]
  sets.tsv: one description per line, registration order:
            descriptor  name  setName  enableMode  priority  descriptionPriority  ...
Prints, for every setName shared by several descriptions, how often each description is
visited first (=> the set's priority) and the most common full visit orders.
"""
import sys, random
from collections import Counter, defaultdict

M32 = 0xffffffff


def luas_hash(s: bytes, seed: int) -> int:
    l = len(s)
    h = (seed ^ l) & M32
    step = (l >> 5) + 1
    l1 = l
    while l1 >= step:
        h = (h ^ (((h << 5) & M32) + (h >> 2) + s[l1 - 1])) & M32
        l1 -= step
    return h


def ceillog2(x: int) -> int:
    n = 0
    while (1 << n) < x:
        n += 1
    return n


class Table:
    """Hash part of a Lua 5.2.3 table with only short-string keys."""

    def __init__(self, seed):
        self.seed = seed
        self._setnodevector(0)

    def _setnodevector(self, size):
        if size == 0:
            self.dummy = True
            self.lsize = 0
            n = 1
        else:
            self.dummy = False
            self.lsize = ceillog2(size)
            n = 1 << self.lsize
        self.key = [None] * n
        self.val = [None] * n
        self.nxt = [None] * n
        self.lastfree = n if not self.dummy else 0  # gnode(t, size); dummy: size 0 -> node+0

    def _mp(self, k):
        return self.hash[k] & ((1 << self.lsize) - 1)

    def get(self, k):
        if self.dummy:
            return None
        i = self._mp(k)
        while i is not None:
            if self.key[i] == k:
                return i
            i = self.nxt[i]
        return None

    def _getfreepos(self):
        while self.lastfree > 0:
            self.lastfree -= 1
            if self.key[self.lastfree] is None:
                return self.lastfree
        return None

    def set(self, k, v):
        i = self.get(k)
        if i is not None:
            self.val[i] = v
            return
        self._newkey(k, v)

    def _newkey(self, k, v):
        mp = 0 if self.dummy else self._mp(k)
        if self.dummy or self.val[mp] is not None:
            n = None if self.dummy else self._getfreepos()
            if n is None:
                self._rehash()
                self.set(k, v)
                return
            othern = self._mp(self.key[mp])
            if othern != mp:
                while self.nxt[othern] != mp:
                    othern = self.nxt[othern]
                self.nxt[othern] = n
                self.key[n], self.val[n], self.nxt[n] = self.key[mp], self.val[mp], self.nxt[mp]
                self.nxt[mp] = None
                self.val[mp] = None
                self.key[mp] = None  # setnilvalue(gval(mp)); key is overwritten below
            else:
                self.nxt[n] = self.nxt[mp]
                self.nxt[mp] = n
                mp = n
        self.key[mp] = k
        self.val[mp] = v

    def _rehash(self):
        used = sum(1 for i in range(len(self.val)) if self.val[i] is not None and not self.dummy)
        total = used + 1
        oldk, oldv, olddummy = self.key, self.val, self.dummy
        self._setnodevector(total)
        if not olddummy:
            for i in range(len(oldk) - 1, -1, -1):
                if oldv[i] is not None:
                    self.set(oldk[i], oldv[i])

    def pairs(self):
        if self.dummy:
            return []
        return [self.key[i] for i in range(len(self.key)) if self.val[i] is not None]


def visit_order(names, seed):
    t = Table(seed)
    t.hash = {n: luas_hash(n.encode('latin1'), seed) for n in names}
    for n in names:
        t.set(n, True)
    return t.pairs()


def main():
    rows = [l.rstrip('\n').split('\t') for l in open(sys.argv[1]) if l.strip()]
    nseeds = int(sys.argv[2]) if len(sys.argv) > 2 and not sys.argv[2].startswith('--') else 20000
    names, setname, prio = [], {}, {}
    for r in rows:
        name = r[1]
        if name not in setname:  # equal descriptionPriority duplicates keep the first (no new key)
            names.append(name)
            setname[name] = r[2]
            prio[name] = int(r[4])
    groups = defaultdict(list)
    for n in names:
        groups[setname[n]].append(n)
    shared = {s: ms for s, ms in groups.items() if len(ms) > 1}
    first = {s: Counter() for s in shared}
    orders = {s: Counter() for s in shared}
    rng = random.Random(12345)
    for _ in range(nseeds):
        order = visit_order(names, rng.getrandbits(32))
        assert len(order) == len(names)
        pos = {n: i for i, n in enumerate(order)}
        for s, ms in shared.items():
            o = sorted(ms, key=pos.get)
            first[s][o[0]] += 1
            orders[s][tuple(o)] += 1
    print('# %d descriptions (keys), %d seeds' % (len(names), nseeds))
    for s in sorted(shared):
        print('\nset %s: %d descriptions' % (s, len(shared[s])))
        for n, c in first[s].most_common():
            print('  first=%-14s prio=%5d  %6.2f%%' % (n, prio[n], 100.0 * c / nseeds))
        print('  distinct visit orders seen: %d' % len(orders[s]))
        for o, c in orders[s].most_common(6):
            print('    %6.2f%%  %s' % (100.0 * c / nseeds, ' > '.join(o)))


if __name__ == '__main__':
    main()
