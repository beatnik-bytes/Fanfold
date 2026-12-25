#!/usr/bin/env python3
"""The fields of a headline record after its letters' fill, by their values. Usage: rmc_heads2.py"""
import struct
from collections import Counter, defaultdict
import rmc, rmc_paths
def fill(d, at):
    k = struct.unpack('<H', d[at:at+2])[0]
    if k == 0: return 4
    if k == 1: return 10
    if k == 2: return 84 + 14 * struct.unpack('<I', d[at+80:at+84])[0]
    if k == 0x5447: return 12 + struct.unpack('<I', d[at+8:at+12])[0]
    raise ValueError('fill %x' % k)
if __name__ == '__main__':
    vals, shown, ends, sizes = defaultdict(Counter), Counter(), Counter(), Counter()
    for name, nums, r, _ in rmc.designs():
        for c in rmc_paths.comps(r) if r else []:
            h = c.kid('Head')
            if not h: continue
            d = h.data; s = 4 + struct.unpack('<I', d[:4])[0]; k = struct.unpack('<H', d[s+64:s+66])[0]
            try: e = s + 64 + fill(d, s + 64)
            except Exception as x: ends[repr(x)] += 1; continue
            rest = d[e:]
            # Where does the text begin? A length, then that many bytes to a zero near the end.
            for i in range(0, 60, 2): vals['pre%02d' % i][d[s+i:s+i+2].hex()] += 1
            for i in range(0, 150, 2): vals['post%03d' % i][rest[i:i+2].hex()] += 1
            if shown[k] < 3: shown[k] += 1; print('#', name, hex(k), len(d), 'fill', d[s+64:e][:24].hex(' ', 2)); print(rest[:330].hex(' ', 2))
    print(ends)
    for k, c in vals.items():
        if len(c) > 1: print(k, len(c), c.most_common(6))
