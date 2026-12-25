#!/usr/bin/env python3
"""Headline records read whole: letters' fill at 64, then 26 bytes on ... fills at +36, +24, +28, text 26 after the last. Checks that it ends where
the record does, then counts flags before the fill and outline fields, with examples. Usage: rmc_heads3.py"""
import struct
from collections import Counter, defaultdict
import rmc, rmc_paths
from rmc_heads2 import fill
def read(d):
    s = 4 + struct.unpack('<I', d[:4])[0]; f = [s + 64]; e = [f[0] + fill(d, f[0])]
    for gap in (36, 24, 28): f.append(e[-1] + gap); e.append(f[-1] + fill(d, f[-1]))
    t = e[-1] + 26; n = struct.unpack('<I', d[t:t+4])[0]
    return s, f, e, d[t+4:t+4+n], len(d) - t - 4 - n
if __name__ == '__main__':
    left, seen, ex, shapes = Counter(), Counter(), defaultdict(list), Counter()
    for name, nums, r, _ in rmc.designs():
        for c in rmc_paths.comps(r) if r else []:
            h = c.kid('Head')
            if not h: continue
            d = h.data
            try: s, f, e, t, rest = read(d)
            except Exception as x: left[repr(x)[:50]] += 1; ex[repr(x)[:50]].append(name); continue
            left[rest] += 1; ex[rest].append(name)
            pre = struct.unpack('<9H', d[s:s+18]); o = struct.unpack('<2H', d[e[0]:e[0]+4]); post = d[e[0]:]
            key = (pre, o, [struct.unpack('<H', d[x:x+2])[0] for x in f].__repr__()); seen[key] += 1
            if len(ex[key]) < 3: ex[key].append((name, t[:20], post[4:16].hex(' ', 2), d[e[0]+16:f[1]].hex(' ', 2)))
    print(left, {k: ex[k][:3] for k in left if k != 8})
    for k, c in seen.most_common(32): print(c, k); [print('      ', x) for x in ex[k]]
