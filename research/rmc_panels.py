#!/usr/bin/env python3
"""Panels of the ready-made designs: counts by kind of project, then samples with the paper, each panel's record and its objects' places.
Usage: rmc_panels.py [KIND ...]"""
import struct, sys
from collections import Counter, defaultdict
import psf, rmc
def panel(k):
    d = k.data; n = struct.unpack('<I', d[4:8])[0]; v = k.kid('VWDT').data; c = struct.unpack('<I', v[4:8])[0]
    return d, struct.unpack(f'<{c}I', v[8:8+4*c])
if __name__ == '__main__':
    want = [int(a) for a in sys.argv[1:]]
    tab, grads, ex = defaultdict(Counter), Counter(), defaultdict(list)
    for name, nums, r, pre in rmc.designs():
        if not r: continue
        P = [k for k in r.kids if k.name == 'PANL']; kind = nums[4]
        ex[kind].append((name, nums, r, P)); tab[kind][tuple((len(k.data) - 31) // 12 for k in P)[:12]] += 1
        for x in r.walk():
            if x.name == 'CBKD' and x.data[:2] == b'\2\0':
                grads[(struct.unpack('<H', x.data[4:6])[0], round(struct.unpack('<f', x.data[14:18])[0], 2))] += 1
    for k, c in sorted(tab.items()): print(k, sum(c.values()), c.most_common(5), ex[k][0][0])
    print('gradients: kind, angle', grads.most_common(30))
    for kind in want:
        for name, nums, r, P in ex[kind][::max(len(ex[kind]) // 2, 1)][:2]:
            print('=====', name, nums, 'page', struct.unpack('<27i', r.data[-110:-2]), 'len', len(r.data))
            comps = [k for k in r.kids if k.name == 'COMP']; at = {}
            for i, c in enumerate(comps):
                f = struct.unpack('<8f', c.kid('VIEW').data[:32]); at[i] = (psf.compname(c), [round(q) for q in (f[6], f[7], f[0]*f[2], f[1]*f[5])], c.data[-4:].hex(), )
            for q in P:
                d, ids = panel(q); print(' PANL', d.hex(' ', 4), 'bg', q.kid('CBKD').data[:10].hex(), 'objects', ids)
            for i, v in at.items(): print('  ', i, v)
