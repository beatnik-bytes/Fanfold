#!/usr/bin/env python3
"""Blends in the ready-made designs: where, kind, numbers, angle, length, stops. Usage: rmc_blends.py NAME..."""
import struct, sys
import psf, rmc, rmc_paths, rmc_paths2
def show(d):
    n = struct.unpack('<I', d[80:84])[0]
    f = struct.unpack('<f', d[14:18])[0]
    print('   kind', struct.unpack('<H', d[4:6])[0], 'at', struct.unpack('<2i', d[6:14]), 'angle', round(f * 57.29578, 1), 'length', round(struct.unpack('<f', d[18:22])[0]), 'matrix', [round(x, 2) for x in struct.unpack('<14f', d[22:78])],
          [(d[84+14*i:90+14*i:2].hex(), *[round(x, 2) for x in struct.unpack('<2f', d[90+14*i:98+14*i])]) for i in range(n)])
for w in sys.argv[1:]:
    for name, nums, r, _ in list(rmc.designs(w))[:3]:
        print('#', name)
        for k in r.kids:
            if k.name == 'PANL' and k.kid('CBKD').data[:2] == b'\2\0': print('  page', len(k.data)); show(k.kid('CBKD').data)
        for c in rmc_paths.comps(r):
            if c.kid('PATH'):
                d = c.kid('PATH').data; at = rmc_paths2.steps(d)[3] + 60
                if d[at:at+2] == b'\2\0': print('  shape', [round(x, 2) for x in struct.unpack('<8f', c.kid('VIEW').data[:32])]); show(d[at:])
