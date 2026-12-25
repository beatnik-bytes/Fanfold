#!/usr/bin/env python3
"""For each headline shape number: samples of the old app (HeadlineResource.rsrc) and places in design previews that show it.
Usage: rmc_headpics.py OUTFOLDER  (writes jpegs and list.txt: number, kind, file, x y w h as parts of the picture, text)"""
import struct, sys
from collections import Counter
import psf, rmc, head_rsrc
from rmc_heads3 import read
out = sys.argv[1]; lines = []
for kind, num, label, d in head_rsrc.resources():
    if kind != 'Hrmd': continue
    n = struct.unpack('<H', d[:2])[0] if d[1] == 0 else d[0]
    # A name without a length, a number, the length of the font's name, and from there on as in a project.
    for at in range(0, 60):
        L = struct.unpack('<I', d[at:at+4])[0]
        if 3 < L < 40 and d[at+4:at+4+L-1].isascii() and d[at+3+L] == 0 and all(c >= 32 for c in d[at+4:at+3+L]):
            s = at + 4 + L; f = struct.unpack('<9H', d[s:s+18]); print(num, label, d[at+4:s-1].decode(), 'pre', f, 'kind', struct.unpack('<H', d[s+38:s+40])[0], 'shape', struct.unpack('<H', d[s+40:s+42])[0], 'warp', struct.unpack('<H', d[s+54:s+56])[0]); break
    else: print(num, label, '?')
have = Counter()
for name, nums, r, pre in rmc.designs():
    if not r or not isinstance(pre, bytes): continue
    comps = [k for k in r.kids if k.name == 'COMP']; panels = [k for k in r.kids if k.name == 'PANL']; d = r.data
    n = struct.unpack('<I', d[0xf4:0xf8])[0]; title = d[0xf8:0xf8+n].split(b'\0')[0].decode('mac_roman')
    area = struct.unpack('<6i', d[-110:-86]); W, H = area[0], area[1]; ox, oy = area[2], area[3]; show = range(len(comps))
    if panels:
        o = panels[0].kid('VWDT').data; show = struct.unpack('<%dI' % struct.unpack('<I', o[4:8])[0], o[8:8+4*struct.unpack('<I', o[4:8])[0]])
        p = 0xf8 + n + 0x38; w, h = struct.unpack('<2f', d[p:p+8]) if n < 200 and len(d) >= p + 8 else (0, 0); a, b = struct.unpack('<2f', panels[0].data[-19:-11]) if len(panels[0].data) > 19 else (1, 1)
        if 0.5 < w < 60 and 0.5 < h < 60: W, H, ox, oy = w * 1440 * a, h * 1440 * b, 0, 0
        if ('Wide' in title) != (W > H): W, H = H, W
    for i in show:
        if i >= len(comps) or not comps[i].kid('Head'): continue
        c = comps[i]; s, f, e, text, rest = read(c.kid('Head').data); num = struct.unpack('<H', c.kid('Head').data[s+40:s+42])[0]
        text = text.split(b'\0')[0].decode('mac_roman').replace('\r', '/').replace('\n', '')
        v = struct.unpack('<8f', c.kid('VIEW').data[:32])
        if num == 1 or have[num] >= 4 or len(text) < 4 or abs(v[3]) > 0.01: continue
        x, y, w, h = (v[6] + ox) / W, (v[7] + oy) / H, v[0] * v[2] / W, v[1] * v[5] / H
        if w < 0.35 or x < -0.1 or y < -0.1 or x + w > 1.1 or y + h > 1.1: continue
        have[num] += 1; fn = f'{num:03d}-{have[num]}.jpg'; open(f'{out}/{fn}', 'wb').write(pre)
        lines.append(f'{num}\t{fn}\t{x:.4f}\t{y:.4f}\t{w:.4f}\t{h:.4f}\t{text[:30]}')
open(out + '/list.txt', 'w').write('\n'.join(sorted(lines))); print(sorted(have.items()))
