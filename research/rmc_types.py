#!/usr/bin/env python3
"""The kinds of project among the ready-made designs, by the name in the page record: count, panels, panel size in inches, paper in inches,
a panel's scale, and the reach of the first panel's objects over panel size times scale."""
import struct
from collections import Counter, defaultdict
import rmc, rmc_panels
T = defaultdict(list)
for name, nums, r, _ in rmc.designs():
    if not r: continue
    d = r.data; n = struct.unpack('<I', d[0xf4:0xf8])[0]
    title = d[0xf8:0xf8+n].split(b'\0')[0].decode('mac_roman') if n < 200 else f'?{n}'
    at = 0xf8 + n + 0x38; size = tuple(round(x, 2) for x in struct.unpack("<4f", d[at:at+16])) if len(d) >= at + 16 else ()
    P = [k for k in r.kids if k.name == 'PANL']; pd = P[0].data
    k = struct.unpack('<I', pd[1:5])[0] if False else (len(pd) - 31) // 12
    s = tuple(round(x, 3) for x in struct.unpack('<2f', pd[24+12*(k-1):32+12*(k-1)]))
    T[title].append(((len(P), k), size, tuple(round(x/1440, 2) for x in struct.unpack('<2i', d[-110:-102])), s))
for t, l in sorted(T.items(), key=lambda x: -len(x[1])):
    print(f"{len(l):4} {t[:46]:46}", *[c.most_common(1)[0] for c in (Counter(x[i] for x in l) for i in range(4))])
