#!/usr/bin/env python3
"""Which reading of the packed steps makes closed shapes end where they began? Counts, for polygons and paths, by packing and steps used. (Half-bytes: x is the high half; swapped, 299 of 3,983 mixed paths close instead of 3,963.)"""
import sys, struct, collections, itertools
sys.dont_write_bytecode = True
from art_items import *
from art_commands import u16, s8, s16, segments
G = 'research/original/app/F00170F8/Contents/Resources/Collections/GR040409.grc'
def raw(d, p, n, flag):
    """Points as (kind, x, y): a place, or a step in bytes or half-bytes."""
    out = []
    for _ in range(n):
        if flag & 8:
            c = d[p]; p += 1
            if c == 0xf0: out.append(('place', s16(u16(d, p)), s16(u16(d, p+2)))); p += 4
            elif c == 0xff: out.append(('byte', s8(d[p]), s8(d[p+1]))); p += 2
            else: out.append(('half', (c >> 4) - 7, (c & 15) - 7))
        elif flag & 4: out.append(('place', s16(u16(d, p)), s16(u16(d, p+2)))); p += 4
        elif d[p] == 0x80: out.append(('place', s16(u16(d, p+1)), s16(u16(d, p+3)))); p += 5
        else: out.append(('byte', s8(d[p]), s8(d[p+1]))); p += 2
    return out, p
def shapes(d, count):
    p = 0
    for _ in range(count):
        c = d[p]
        if c == 0x0c or c == 0x10: p += 2
        elif c in (0x0e, 0x0f, 0x11): p += 4
        elif c == 0x02: p += 10
        elif c in (0x01, 0x08): pts, q = raw(d, p + 4, u16(d, p+2), d[p+1]); yield c, d[p+1], None, pts; p = q
        elif c == 0x0b: sl = u16(d, p+2); segs, _ = segments(d[p+6:p+6+sl]); pts, q = raw(d, p + 6 + sl, u16(d, p+4), d[p+1]); yield c, d[p+1], segs, pts; p = q
        else: return
if __name__ == '__main__':
    tally = collections.defaultdict(collections.Counter)
    for k, h, b in itertools.islice(collection(G), 0, None, 40):
        d, _ = unpack(b)
        for c, f, segs, pts in shapes(d, struct.unpack('<H', b[6:8])[0]):
            if c == 1 or len(pts) < 3 or (segs and sum(s[0] == 'M' for s in segs) != 1): continue
            kinds = '+'.join(sorted({x[0] for x in pts[1:]})); key = ('path' if segs else 'poly', f & 12, kinds)
            for swap in (0, 1):
                x = y = 0; pos = []
                for t, a, e in pts:
                    x, y = (a, e) if t == 'place' else (x + a, y + e) if swap else (x - a, y - e); pos.append((x, y))
                if pts[0][0] != 'place' and 'place' in kinds: continue
                tally[key][('added ' if swap else 'subtracted ') + ('closes' if pos[0] == pos[-1] else 'open')] += 1
    for k, v in sorted(tally.items()): print(k, dict(v))
