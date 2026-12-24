#!/usr/bin/env python3
"""The page record (PSD5) of ready-made designs. Usage: rmc_page.py NAME... (dumps it) | rmc_page.py types (template numbers, panels, pages)"""
import struct, sys
from collections import Counter, defaultdict
import psf, rmc
if sys.argv[1] == 'types':
    t = defaultdict(Counter); ex = {}
    for name, nums, r, _ in rmc.designs():
        if not r: continue
        P = tuple((len(k.data) - 31) // 12 for k in r.kids if k.name == 'PANL'); d = r.data; page = struct.unpack('<2i', d[-110:-102])
        title = d[4:4+struct.unpack('<I', d[:4])[0]].split(b'\0')[0].decode('mac_roman', 'replace') if d[:4] < b'\xff\0\0\0' else '?'
        t[(nums[2])][(title[:40], P[:6], page)] += 1; ex.setdefault(nums[2], name)
    for k, c in sorted(t.items(), key=lambda x: -sum(x[1].values()))[:70]: print(k, sum(c.values()), ex[k][:40], c.most_common(2))
else:
    for w in sys.argv[1:]:
        for name, nums, r, _ in list(rmc.designs(w))[:1]: print('#', name, nums, len(r.data)); psf.hexdump(r.data, 700)
