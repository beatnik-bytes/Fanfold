#!/usr/bin/env python3
"""Every object of the designs whose name has one of the words given: kind, place, flags, opacity and effects.  rmc_objects.py WORD..."""
import rmc, struct, psf, sys
def walk(k, depth=0):
    for c in k.kids:
        if c.name == 'COMP': yield depth, c; yield from walk(c, depth + 1)
for word in sys.argv[1:]:
    for name, nums, r, _ in rmc.designs(word):
        if not r: continue
        print('#', name, 'kind', nums[2], 'sheet', struct.unpack('<6i', r.data[-110:-86]))
        for p in (x for x in r.kids if x.name == 'PANL'):
            v = p.kid('VWDT').data; n = struct.unpack('<I', v[4:8])[0]; print('  panel', v[:4].hex(), 'order', struct.unpack(f'<{n}I', v[8:8+4*n]), 'background', p.kid('CBKD').data[:16].hex() if p.kid('CBKD') else None)
        for i, (depth, c) in enumerate(walk(r)):
            v = c.kid('VIEW'); f = struct.unpack('<8f', v.data[:32]); w = v.kid('VWDT'); h = c.kid('Head'); words = ''
            if h: words = h.data[-60:].decode('latin1').encode('ascii', 'replace').decode().replace('\0', '.')
            print('  ', i, '  ' * depth + psf.compname(c), [round(x, 2) for x in f], 'rest', v.data[32:].hex(), 'doc', c.kid('CDOC').data.hex() if c.kid('CDOC') else None, 'vw', w.data.hex() if w else None,
                  {k.name: k.data.hex() for k in (w.kids if w else []) if k.name[:2] == 'SF' and k.data[0]}, words)
