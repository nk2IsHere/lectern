import sys, struct, collections, glob, json, os
sys.path.insert(0, sys.argv[1])
from ttprobe import *
out = {}
for season in ('s1','s2'):
    exts = collections.Counter(); extbytes = collections.Counter()
    unkstat = collections.Counter(); unk_by_ext = collections.defaultdict(collections.Counter)
    arch_unk = collections.Counter()
    names_sizes = collections.Counter(); crcbad = 0; nfiles = 0
    allnames = []
    for path in sorted(glob.glob(f'/Users/nk2/Desktop/mcsm/{season}/Archives/*.ttarch2')):
        c, base, ents, ns = open_tta(path, KEYS[season])
        names_sizes[ns] += 1
        for e in ents:
            nfiles += 1
            ext = e['name'].rsplit('.',1)[-1].lower() if '.' in e['name'] else ''
            exts[ext] += 1; extbytes[ext] += e['size']
            k = 'zero' if e['unk']==0 else ('eq_size' if e['unk']==e['size'] else 'other')
            unkstat[k] += 1; unk_by_ext[ext][k] += 1
            arch_unk[(c.magic.decode(), k)] += 1
            if crc64(e['name']) != e['crc']: crcbad += 1
            allnames.append((os.path.basename(path), c.magic.decode(), e['name'], e['size'], e['unk']))
    print('==', season, 'files', nfiles, 'crc mismatches', crcbad, 'names_sizes', {hex(k):v for k,v in names_sizes.items()})
    print('  unk:', dict(unkstat), 'by archive type:', dict(arch_unk))
    print('  unk by ext:', {k:dict(v) for k,v in unk_by_ext.items()})
    print('  exts:', [(k, v, round(extbytes[k]/1e6,1)) for k,v in exts.most_common()])
    json.dump(allnames, open(f'names_{season}.json','w'))
