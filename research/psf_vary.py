#!/usr/bin/env python3
"""Which bytes of a record differ between files. Usage: psf_vary.py PATH LEN FILE..."""
import sys
from collections import Counter
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
P, L = sys.argv[1], int(sys.argv[2]); xs = [x.data for f in sys.argv[3:] for x in load(f).walk() if x.path == P and len(x.data) == L]
print(P, L, 'n=', len(xs)); base = Counter(xs).most_common(1)[0][0]; print(' common:', base[:120].hex(' ', 4), '...' if L > 120 else '')
i = 0
while i < L:
    if len({x[i] for x in xs}) > 1:
        j = i
        while j < L and len({x[j] for x in xs}) > 1: j += 1
        print(f"  {i:x}..{j-1:x}", [(k.hex(), n) for k, n in Counter(x[i:j] for x in xs).most_common(9)]); i = j
    else: i += 1
