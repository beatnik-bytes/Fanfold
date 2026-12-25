#!/usr/bin/env python3
"""Headline shape numbers in ready-made designs: how many designs use each, with examples. Usage: rmc_heads.py"""
import struct
from collections import Counter, defaultdict
import rmc, rmc_paths
use, ex, kinds, extra = Counter(), defaultdict(list), Counter(), defaultdict(Counter)
for name, nums, r, _ in rmc.designs():
    for c in rmc_paths.comps(r) if r else []:
        h = c.kid('Head')
        if not h: continue
        d = h.data; s = 4 + struct.unpack('<I', d[:4])[0]; n = struct.unpack('<H', d[s+40:s+42])[0]
        t = d[s+216:s+216+struct.unpack('<I', d[s+212:s+216])[0]].decode('mac_roman', 'replace')
        v = struct.unpack('<2f', c.kid('VIEW').data[:8]); use[n] += 1
        if len(ex[n]) < 4 and name not in [e[0] for e in ex[n]]: ex[n].append((name, t[:24], round(v[0]/20), round(v[1]/20)))
        extra[n][d[s+36:s+68].hex(' ', 4)] += 1
print(sum(use.values()))
for n, c in use.most_common(): print(n, c, ex[n], extra[n].most_common(2))
