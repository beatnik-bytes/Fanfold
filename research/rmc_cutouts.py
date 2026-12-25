#!/usr/bin/env python3
"""Are a photo's cut-out points (03160004) in pixels of the part that shows? Compares their extent with it. Usage: rmc_cutouts.py"""
import os, struct
from collections import Counter
import rmc, rmc_paths
P = '\x03\x16\x00'
root = os.path.expanduser('~/Library/Application Support/Fanfold/Art/Photos')
have = {os.path.relpath(os.path.join(d, f), root).lower(): os.path.join(d, f) for d, _, fs in os.walk(root) for f in fs}
def pixels(b):
    at = 2
    while at < len(b) - 9:
        if b[at] != 0xff: at += 1; continue
        m = b[at+1]
        if 0xc0 <= m <= 0xcf and m not in (0xc4, 0xc8, 0xcc): return struct.unpack('>HH', b[at+5:at+9])[::-1]
        at += 2 + (struct.unpack('>H', b[at+2:at+4])[0] if m not in (0xff, 0xd8) else 0)
sizes = {}
def outline(d):
    n = struct.unpack('<I', d[:4])[0]; at, plan = 4, []
    while True:
        k = struct.unpack('<H', d[at:at+2])[0]; at += 2
        if k == 4: break
        c = 1
        if k in (2, 3): c = struct.unpack('<H', d[at:at+2])[0]; at += 2
        plan.append((k, c))
    c = struct.unpack('<I', d[at:at+4])[0]; at += 4
    assert c == sum({0: 1, 1: 0, 2: c2, 3: 3 * c2}[k] for k, c2 in plan)
    p = struct.unpack('<%df' % (2 * c), d[at:at+8*c]); return n, plan, p[::2], p[1::2], d[at+8*c:]
def main():
    fit, rect, bad, tails, off = Counter(), Counter(), Counter(), Counter(), []
    for name, nums, r, _ in rmc.designs():
        for c in rmc_paths.comps(r) if r else []:
            o, d, n = c.kid(P + '\x04'), c.kid(P + '\x01'), c.kid(P + '\x03')
            if not o: continue
            size = struct.unpack('<I', d.data[22:26])[0]
            path = n.data[4:].split(b'\0')[0].decode('mac_roman').replace('\\', '/').lower() if n and len(n.data) > 5 else ''
            if size: s = pixels(d.data[26:26+size]) if d.data[26:28] == b'\xff\xd8' else None
            elif path in have: s = sizes.get(path) or sizes.setdefault(path, pixels(open(have[path], 'rb').read()))
            else: s = None
            try: k, plan, x, y, tail = outline(o.data)
            except Exception as e: bad[repr(e)[:60]] += 1; continue
            tails[len(tail)] += 1; tw, th = struct.unpack('<2I', tail[:8])
            if not s: fit['no size'] += 1; continue
            part = struct.unpack('<4f', d.data[6:22]); w, h = s[0] * part[2], s[1] * part[3]
            q = (round(min(x) / w, 1), round(min(y) / h, 1), round(max(x) / w, 1), round(max(y) / h, 1)); fit[q] += 1
            if q != (0, 0, 1, 1): off.append((name, path, s, [round(p, 3) for p in part], q, (tw, th)))
            rect['rectangle' if all(min(abs(a), abs(a - w)) < 2 and min(abs(b), abs(b - h)) < 2 for a, b in zip(x, y)) else 'cut out'] += 1
    print(fit.most_common(12)); print(rect, bad, tails.most_common(4)); [print(*o) for o in off[:15]]
main()
