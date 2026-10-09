"""Stream selected S1 data files via `mcsm cat` (no disk writes) and look for
ForestTreehouse references: plain strings and CRC64(lowercase) symbol hashes.
usage: python3 -I find_refs_data.py <cli> <season> <all_listing.tsv> <setregex> <extregex> <out.json>"""
import sys, re, json, struct, subprocess
cli, season, listing, setrx, extrx, outp = sys.argv[1:7]
POLY = 0x42F0E1EBA9EA3693
T = []
for i in range(256):
    c = i << 56
    for _ in range(8):
        c = ((c << 1) ^ POLY) if c & (1 << 63) else (c << 1)
        c &= (1 << 64) - 1
    T.append(c)
def crc64(s):
    c = 0
    for b in s.lower().encode():
        c = T[((c >> 56) ^ b) & 0xFF] ^ ((c << 8) & ((1 << 64) - 1))
    return c
targets = ["foresttreehouse.lua", "foresttreehouse", "adv_foresttreehouse.scene", "adv_foresttreehouse", "env_foresttreehouse.dlog"]
hashes = {t: struct.pack("<Q", crc64(t)) for t in targets}
res = {"hashes": {t: crc64(t).to_bytes(8, 'big').hex() for t in targets}, "hits": {}}
n = 0
for ln in open(listing):
    p = ln.rstrip("\n").split("\t")
    if len(p) < 4 or not re.search(setrx, p[3]) or not re.search(extrx, p[0]):
        continue
    n += 1
    data = subprocess.run([cli, "cat", season, p[0]], capture_output=True).stdout
    hit = {}
    for t, h in hashes.items():
        c = data.count(h)
        if c:
            hit["hash:" + t] = c
    for m in re.finditer(rb"[\x20-\x7e]*[Tt]ree[Hh]ouse[\x20-\x7e]*", data):
        s = m.group(0).decode()[:100]
        if "foresttreehouse" in s.lower():
            hit.setdefault("strings", []).append(s)
    if hit:
        res["hits"][p[0]] = hit
res["scanned"] = n
json.dump(res, open(outp, "w"), indent=1)
print("scanned", n, "files with hits", len(res["hits"]))
