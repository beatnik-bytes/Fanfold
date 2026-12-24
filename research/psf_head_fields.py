#!/usr/bin/env python3
"""Headlines: which 2-byte fields of the style differ between projects. Usage: psf_head_fields.py FILE..."""
import sys, struct, collections
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
rows = []
for f in sys.argv[1:]:
    for c in load(f).kid('PSD5').kids:
        h = c.kid('Head') if c.name == 'COMP' else None
        if h:
            b = h.data; n = struct.unpack('<I', b[:4])[0]; r = b[4+n:]
            t = struct.unpack('<I', r[212:216])[0]
            rows.append((f.split('/')[-1][:-4], b[4:4+n-1].decode('mac_roman'), r[216:216+t].decode('mac_roman'), r))
seen = collections.defaultdict(list)
for name, font, text, r in rows: seen[r[:212]].append(f'{name}: {text!r}')
base = max(seen, key=lambda k: len(seen[k]))
print('most common:', base.hex(' ', 4)); print(len(seen[base]), seen[base][:3])
for k, v in seen.items():
    if k == base: continue
    print(len(v), v[:3])
    print('   ', [(i, base[i:i+2].hex(), k[i:i+2].hex()) for i in range(0, 212, 2) if k[i:i+2] != base[i:i+2]])
