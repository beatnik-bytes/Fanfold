#!/usr/bin/env python3
"""The 14 bytes before a drawing in ready-made designs (its recoloring), and the opacity in CDOC. Usage: rmc_art.py"""
from collections import Counter, defaultdict
import psf, rmc, rmc_paths
heads, op, ex, tail = Counter(), Counter(), {}, defaultdict(Counter)
for name, nums, r, _ in rmc.designs():
    for c in rmc_paths.comps(r) if r else []:
        d = c.kid('CDOC').data
        for i, b in enumerate(d): tail[i][b] += 1
        op[(d[19:27].hex(' ', 4))] += 1; ex.setdefault(d[19:27].hex(' ', 4), (name, psf.compname(c)))
        a = c.kid('\x02\x16\x00\x01')
        if a: heads[a.data[:14].hex(' ', 2)] += 1; ex.setdefault(a.data[:14].hex(' ', 2), name)
print(len(heads)); [print(c, k, ex[k]) for k, c in heads.most_common(25)]
print('opacity?', [(k, c, ex[k]) for k, c in op.most_common(25)])
for i, c in tail.items():
    if len(c) > 1: print(i, c.most_common(8))
for w in ('QL040409/Go Team', 'From My House To Yours', 'Art Collection - CD 2'):
    for name, nums, r, _ in list(rmc.designs(w))[:1]:
        print('#', name, [k.kid('\x02\x16\x00\x01').data[:50].hex(' ', 2) for k in r.kids if k.kid('\x02\x16\x00\x01')])
