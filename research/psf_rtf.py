#!/usr/bin/env python3
"""Which RTF controls and fonts the day texts use, and odd cells. Usage: psf_rtf.py FILE..."""
import sys, re, struct
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
from collections import Counter
c, fonts, flags, empt = Counter(), Counter(), Counter(), 0
for f in sys.argv[1:]:
    for x in load(f).walk():
        if x.name == 'CeLL':
            b = x.data; flags[(len(b) == 17, b[4:8].hex())] += 1
            if len(b) > 17:
                n = struct.unpack('<I', b[8:12])[0]; t = b[12:12+n].decode('latin1')
                if t[:5] != '{\\rtf': print('odd', f, b[:20])
                fonts.update(re.findall(r'\\fcharset\d+ ([^;]+);', t)); c.update(set(re.findall(r'\\([a-z]+)-?\d*', t)))
                rest = b[12+n:]
                flags[('rest', rest.hex()[:20], len(rest))] += 1
print(c); print(fonts); print(flags.most_common(8))
