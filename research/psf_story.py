#!/usr/bin/env python3
"""Text-box stories: styles and paragraphs with their runs. Usage: psf_story.py FILE..."""
import sys, struct
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
from collections import Counter
tags, runs, tvie, heads = Counter(), Counter(), Counter(), Counter()
def story(b):
    u = lambda o: struct.unpack('<I', b[o:o+4])[0]
    assert b[:4] == b'\xab\xac\xca\xba'; o = 12; styles = {}
    o = 24  # first style: parent, 0x1000, id, -1, count
    while b[o+4:o+8] == b'\0\x10\0\0':
        par, sid, n = u(o), u(o+8), u(o+16); o += 20; t = {}
        for i in range(n): t[b[o:o+4][::-1].decode('latin1')] = (u(o+4), struct.unpack('<i', b[o+8:o+12])[0]); o += 12
        styles[sid] = (par, t)
    paras = []; o0 = o; o = b.find(b'scContUnit\0', o)
    gap = b[o0:o]
    while o >= 0:
        p = o + 32; hd = [u(p+4*i) for i in range(5)]; n = u(p+20); p += 24
        ch = [u(p+4*i) for i in range(n)]; p += 4*n
        k = u(p); p += 4; rs = [(u(p+8*i), u(p+8*i+4)) for i in range(k)]; p += 8*k
        paras.append((hd, ''.join(chr(c & 0xffff) for c in ch[:-1]), {c >> 16 for c in ch}, rs, u(p))); p += 4
        q = b.find(b'scContUnit\0', p); tail = b[p:p+4+30]
        o = q
    return styles, paras, len(gap)
if __name__ == '__main__':
    for f in sys.argv[1:]:
        for c in load(f).kid('PSD5').kids:
            if c.name == 'COMP' and c.kid('Ston'):
                s, ps, g = story(c.kid('Ston').data); tv = c.kid('VIEW').kid('TVie').data
                tvie[tv.hex()[:32]] += 1
                print(f.split('/')[-1][:-4], 'gap', g, 'tvie', tv[6])
                for k, v in s.items(): print('   style', k, v); tags.update(v[1].keys())
                for p in ps: print('   ', p)
    print(tags, tvie)
