#!/usr/bin/env python3
"""Which of a design's six numbers tells its kind of project, for the kinds Fanfold makes; and names used twice. Usage: rmc_kinds.py"""
import struct
from collections import Counter, defaultdict
import rmc
want = ('Greeting Card', 'Sign', 'Letterhead', 'Certificate', 'Banner', 'Monthly Calendar')
by = [defaultdict(Counter) for _ in range(6)]; names = Counter(); same = Counter(); ps = Counter()
for name, nums, r, pre in rmc.designs():
    if not r: continue
    d = r.data; n = struct.unpack('<I', d[0xf4:0xf8])[0]; k = d[0xf8:0xf8+n].split(b'\0')[0].decode('mac_roman') if n < 200 else '?'
    for i in range(6): by[i][nums[i]][k] += 1
    if k.startswith(want): names[(name.split('/')[1], k)] += 1; same[(hash(pre), k)] += 1; ps[(k, len([1 for x in r.kids if x.name == 'PANL']))] += 1
for i in range(6): print(i, len(by[i]), 'numbers;', sum(len(c) > 1 for c in by[i].values()), 'with several kinds')
best = 2
for num, c in sorted(by[best].items()):
    if any(k.startswith(want) for k in c): print(num, c.most_common(3))
print('names twice', sum(c > 1 for c in names.values()), 'of', len(names), names.most_common(4)); print('same picture', sum(c - 1 for c in same.values())); print(ps)
