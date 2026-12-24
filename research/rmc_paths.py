#!/usr/bin/env python3
"""Drawn shapes in the ready-made designs. Usage: rmc_paths.py [N]: N different samples of PATH, VIEW and CDOC, then which bytes vary."""
import struct, sys
from collections import Counter
import psf, rmc
def comps(r, inside=False):
    for k in r.kids:
        if k.name == 'COMP':
            yield k
            yield from comps(k)
if __name__ == '__main__':
    want = int(sys.argv[1]) if len(sys.argv) > 1 else 6
    lens, views, seen, vary, vk = Counter(), Counter(), set(), {}, Counter()
    for name, nums, r, _ in rmc.designs():
        if not r: continue
        for c in comps(r):
            n = psf.compname(c)
            if n not in ('Path', 'PathLine'): continue
            p, v = c.kid('PATH'), c.kid('VIEW')
            key = (n, len(p.data)); lens[key] += 1; views[(n, len(v.data), tuple(k.name for k in v.kids))] += 1
            for i, b in enumerate(v.data[32:]): vary.setdefault((n, i + 32), Counter())[b] += 1
            for k in v.kids: vk[(k.name, k.data[:2].hex(), len(k.data))] += 1
            if key not in seen and len(seen) < want:
                seen.add(key); print('##', name, n, 'COMP', len(c.data), 'CDOC', len(c.kid('CDOC').data)); print(' PATH'); psf.hexdump(p.data, 700); print(' VIEW'); psf.hexdump(v.data, 200)
                for k in v.kids: print('  ', k.name, len(k.data)); psf.hexdump(k.data, 130)
    print(lens.most_common(40)); print(views); print(vk.most_common(20))
    for (n, i), c in sorted(vary.items()): 
        if len(c) > 1: print(n, i, c.most_common(8))
