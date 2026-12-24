#!/usr/bin/env python3
"""Parses PATH records (steps, points, bounds, fill, line) and shows what varies in the rest. Usage: rmc_paths2.py"""
import struct
from collections import Counter, defaultdict
import psf, rmc
from rmc_paths import comps
def steps(d):
    at = 4; out = []
    while True:
        op = struct.unpack('<H', d[at:at+2])[0]; at += 2
        if op == 4: break
        if op in (2, 3): n = struct.unpack('<H', d[at:at+2])[0]; at += 2; out.append((op, n))
        elif op in (0, 1): out.append((op, 1))
        else: raise ValueError(f'step {op}')
        if len(out) > 5000: raise ValueError('long')
    n = struct.unpack('<I', d[at:at+4])[0]; at += 4
    pts = [struct.unpack('<2f', d[at+8*i:at+8*i+8]) for i in range(n)]
    need = sum({0: 1, 1: 0, 2: c, 3: 3 * c}[o] for o, c in out)
    return out, pts, need == n, at + 8 * n
def fill_length(d):
    t = struct.unpack('<H', d[:2])[0]
    return {0: 4, 1: 10}.get(t)
if __name__ == '__main__':
    ok, shapes, tails, ex, first = Counter(), Counter(), Counter(), {}, Counter()
    rows = defaultdict(list)
    for name, nums, r, _ in rmc.designs():
        for c in comps(r) if r else []:
            n = psf.compname(c)
            if n not in ('Path', 'PathLine'): continue
            d = c.kid('PATH').data
            try: s, pts, good, at = steps(d)
            except Exception as e: ok[(n, str(e)[:30])] += 1; continue
            ok[(n, struct.unpack('<I', d[:4])[0], good)] += 1; shapes[tuple(s)[:8]] += 1
            v = c.kid('VIEW').data
            t = d[at:]; tag = t.find(b'praw:')
            first[(n, tag, len(t) if len(t) < 1000 else 'big', t[48:52].hex())] += 1
            rows[(n, tag, len(t))].append((name, t, v, psf.compname(c), c.data[4:], struct.unpack('<2f', v[:8])))
    print(ok); print('steps', shapes.most_common(25)); print('tails', first.most_common(30))
    for k, l in sorted(rows.items(), key=lambda x: -len(x[1]))[:7]:
        print('=====', k, len(l)); m = min(len(k and x[1]) for x in l)
        for x in l[::max(len(l)//7, 1)][:7]: print(x[0][:40].ljust(40), [round(q) for q in x[5]], x[1][:400].hex(' ', 2))
