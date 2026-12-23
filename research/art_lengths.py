#!/usr/bin/env python3
"""Tests the LZSS reading's lengths on every compressed block: how many give exactly the size in the block table."""
import sys, struct, collections, itertools
sys.dont_write_bytecode = True
from art_items import *
G = 'research/original/app/F00170F8/Contents/Resources/Collections/GR040409.grc'
blocks = []
for k, h, b in collection(sys.argv[1] if len(sys.argv) > 1 else G):
    m, t = b[0], struct.unpack('<H', b[8:10])[0]
    if not m: continue
    p = 16 + t
    for j in range(t // 8):
        c, u = struct.unpack('<2I', b[16+j*8:24+j*8]); blocks.append((k, j, m, b[p:p+c], u)); p += c
print(len(blocks), 'blocks')
def parse(c, m, big, high, minimum):
    out = p = 0; ops = []
    while p < len(c):
        f = c[p]; p += 1
        for i in range(8):
            if p >= len(c): break
            if f >> i & 1: out += 1; ops.append(c[p]); p += 1
            else:
                if p + 1 >= len(c): return out, ops, False
                v = c[p] << 8 | c[p+1] if big else c[p+1] << 8 | c[p]; p += 2
                n, o = (v >> (16 - m), v & ((1 << 16 - m) - 1)) if high else (v & (1 << m) - 1, v >> m)
                out += n + minimum; ops.append((n + minimum, o))
    return out, ops, True
if __name__ == '__main__':
    some = blocks[::15]
    for big, high, minimum in itertools.product((0, 1), (0, 1), (1, 2, 3, 4)):
        d = collections.Counter(parse(c, m, big, high, minimum)[0] - u for _, _, m, c, u in some)
        print('big' if big else 'little', 'high' if high else 'low', minimum, 'exact', d[0], 'of', len(some), d.most_common(3))
    for k, j, m, c, u in sorted(blocks, key=lambda x: len(x[3]))[:6]:
        o, ops, ok = parse(c, m, 1, 1, 3); print(k, 'm', m, 'u', u, 'got', o, ' '.join(f'{x:02x}' if isinstance(x, int) else f'[{x[0]}@{x[1]}]' for x in ops))
