#!/usr/bin/env python3
"""Calendar settings (Calb, its FONT list, Calm) of .psf files, grouped by identical settings. Usage: psf_calb.py FILE..."""
import sys, struct
from collections import defaultdict
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
g = defaultdict(list)
for f in sys.argv[1:]:
    for x in load(f).walk():
        if x.path == '/PSD5/COMP/Calb':
            b = x.data; m = b[0x1bb:0x1c0]
            fd = x.kid('FONT').data; n = struct.unpack('<I', fd[:4])[0]
            runs = []
            for i in range(n):
                r = fd[4+282*i:4+282*i+282]; runs.append((r[:16].hex(), r[14:].split(b'\0')[0][:30], r[-14:].hex()))
            g[(b[:0x5f].hex(' ', 4), b[0x26b:].hex(' ', 4), n, len(fd))].append((f[-17:-4], m.hex(), b[:1].hex()))
for k, v in g.items(): print(k[0]); print(k[1]); print(k[2:], v, '\n')
