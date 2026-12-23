#!/usr/bin/env python3
"""Headlines: font, raw style bytes, text. Usage: psf_heads.py FILE..."""
import sys, struct
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
for f in sys.argv[1:]:
    for c in load(f).kid('PSD5').kids:
        h = c.kid('Head') if c.name == 'COMP' else None
        if h:
            b = h.data; n = struct.unpack('<I', b[:4])[0]; r = b[4+n:]
            e = r.find(struct.pack('<I', 1)[:0]); t = r[-60:]
            print(f.split('/')[-1][5:-4], compname(c), n, b[4:4+n]); print('    ', r.hex(' ', 4)); 
