#!/usr/bin/env python3
"""Effects on objects (records SF.. of VWDT and others): counts, and those of the shapes in NAME. Usage: rmc_effects.py [NAME...]"""
import struct, sys
from collections import Counter, defaultdict
import psf, rmc, rmc_paths, rmc_paths2
if len(sys.argv) == 1:
    where, vals = Counter(), defaultdict(Counter)
    for name, nums, r, _ in rmc.designs():
        for x in r.walk() if r else []:
            if x.name.startswith('SF') or x.name in ('PVFT',): where[(x.path, len(x.data))] += 1; vals[x.name][x.data.hex()] += 1
    for k, c in where.most_common(60): print(k, c)
    for k, c in vals.items(): print(k, len(c), c.most_common(5))
for w in sys.argv[1:]:
    for name, nums, r, _ in list(rmc.designs(w))[:1]:
        print('#', name)
        for i, c in enumerate(k for k in r.kids if k.name == 'COMP'):
            v = c.kid('VIEW').data; print(i, psf.compname(c), [round(x, 2) for x in struct.unpack('<8f', v[:32])], v[32:].hex(' ', 4), 'CDOC', c.kid('CDOC').data.hex(' ', 4), 'kids', [k.name for k in c.kids], [(k.name, k.data.hex()) for x in c.kid('VIEW').kids for k in [x] + x.kids if k.name not in ('PVFT', 'CBKD')])
            if c.kid('PATH'): d = c.kid('PATH').data; at = rmc_paths2.steps(d)[3] + 48; print('     fill', d[at:at+60].hex(' ', 2))
