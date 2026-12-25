#!/usr/bin/env python3
"""How long each ready-made banner is, by its picture and by where its objects end, in sheets."""
import rmc, struct, psf, zlib, inspect
def size(j):
    p = 2
    while p < len(j) - 9:
        m, n = j[p+1], struct.unpack('>H', j[p+2:p+4])[0]
        if 0xc0 <= m <= 0xc2: return struct.unpack('>HH', j[p+5:p+9])
        p += 2 + n
for name, nums, r, jpeg in rmc.designs():
    if not r or nums[2] != 21: continue
    W, H = struct.unpack('<2i', r.data[-110:-102]); s = size(jpeg) if jpeg else None
    ends = []
    for k in r.kids:
        if k.name != 'COMP': continue
        f = struct.unpack('<8f', k.kid('VIEW').data[:32]); kind = psf.compname(k); h = k.kid('Head')
        if 'Special' in kind and h and b'\x09\0\0\0Headline' in h.data: kind = 'placeholder %.2f' % ((f[0] + 2880) / W if W > H else (f[1] + 2880) / H)
        corners = [(x*f[2]+y*f[4]+f[6], x*f[3]+y*f[5]+f[7]) for x in (0, f[0]) for y in (0, f[1])]
        ends.append((round(max(c[W < H] for c in corners) / max(W, H), 2), kind))
    if s: print(name[:44].ljust(45), 'picture %.2f' % (max(s) / min(s) * min(W, H) / max(W, H)), 'ends', sorted(ends, reverse=True)[:3], [k for _, k in ends if 'placeholder' in k])
