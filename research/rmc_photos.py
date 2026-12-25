#!/usr/bin/env python3
"""How ready-made designs hold photos: child records and sizes, then samples of those without a JPEG. Usage: rmc_photos.py"""
from collections import Counter, defaultdict
import psf, rmc, rmc_paths
P = '\x03\x16\x00'
sets, first, ex, lens = Counter(), Counter(), {}, defaultdict(Counter)
for name, nums, r, _ in rmc.designs():
    for c in rmc_paths.comps(r) if r else []:
        k = [x for x in c.kids if x.name.startswith(P) or x.name == 'alis']
        if not k: continue
        d = next((x.data for x in k if x.name == P + '\x01'), b'')
        has = b'\xff\xd8\xff' in d[:64]
        key = (psf.compname(c), tuple(repr(x.name)[1:-1].replace('\\x', '') for x in k), has)
        sets[key] += 1; ex.setdefault(key, []).append((name, c))
        for x in k: lens[(key[0], has, repr(x.name))][len(x.data)] += 1
for k, n in sets.most_common(): print(n, k)
for k, c in lens.items(): print(k, len(c), c.most_common(4))
for k, l in ex.items():
    if k[2]: continue
    for name, c in l[:2]:
        print('#', k[0], name)
        for x in c.kids:
            if x.name.startswith(P) or x.name == 'alis': print('  ', repr(x.name), len(x.data)); psf.hexdump(x.data, 420)
