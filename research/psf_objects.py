#!/usr/bin/env python3
"""One line per object: place in points, matrix, border fields, fill. Usage: psf_objects.py FILE..."""
import sys, struct
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
from collections import Counter
tails = Counter()
def view(c, ind='  '):
    v = c.kid('VIEW'); w, h, a, b, cc, d, tx, ty = struct.unpack('<8f', v.data[:32]); bg = v.kid('CBKD').data
    tails[(v.data[32:].hex(' ', 4))] += 1
    print(f"{ind}w{w/20:.1f} h{h/20:.1f} [{a:.3f} {b:.3f} {cc:.3f} {d:.3f}] at {tx/20:.1f},{ty/20:.1f} tail={v.data[32:].hex()} bg={bg[:10].hex() if len(bg)>4 else '-'} XATT={c.kid('CDOC').kid('XATT').data.hex()}", end=' ')
for f in sys.argv[1:]:
    p = load(f).kid('PSD5'); print('\n#', f.split('/')[-1])
    b = p.data; n = struct.unpack('<I', b[0xf5-0:0xf9])[0] if len(b) == 581 else -1
    print('  page', len(b), b[0xf5:0x112].hex() if n < 0 else '', b[-0x6e:-0x4e].hex(' ', 4))
    for c in p.kids:
        if c.name != 'COMP': continue
        view(c); print(compname(c), {k.name: len(k.data) for k in c.kids if k.name not in ('CDOC', 'VIEW', 'CeLL')})
        for k in c.kids:
            if k.name == 'CeLL' and k.kids and k.kid('VIEW'): print('    CELL', k.data[:4].hex(), end=''); view(k); print({x.name: len(x.data) for x in k.kids})
print(); [print(n, t) for t, n in tails.most_common()]
