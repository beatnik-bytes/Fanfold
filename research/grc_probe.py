#!/usr/bin/env python3
"""Check the reading of a .grc/.brc/.lnc collection: item table, name table, drawing-data header. Usage: grc_probe.py FILE [n]"""
import sys, struct, collections
d = open(sys.argv[1], 'rb').read(); show = int(sys.argv[2]) if len(sys.argv) > 2 else 6
MAG = b'\0\0\xa6\x79MMMM'
def rec(o):
    k, s, p, cb, dl = struct.unpack('>5I', d[o+24:o+44]); return k, s, dl, o + 56
r = []; i = d.find(MAG)
while i >= 0: r.append((i,) + rec(i)); i = d.find(MAG, i + 1)
idx = next(n for n, x in enumerate(r) if x[3] == 8 and x[1] > 0)
count = r[idx][1]; items = r[idx+1:idx+1+count]; end = r[idx][0] + 56 + r[idx][2]
print('items', count, 'next records after them:')
sib = [x for x in r[idx+1+count:]][:12]
for x in sib: print('  ', hex(x[0]), 'kids', x[1], 'len', x[3], d[x[4]:x[4]+90])
meth = collections.Counter(); ok = bad = raweq = rawn = 0
for n, (o, k, s, dl, b) in enumerate(items):
    e = d[b:b+dl]
    if len(e) < 52: meth['short'] += 1; continue
    ident, var = struct.unpack('<IH', e[:6]); nameo, keyo = struct.unpack('<2I', e[8:16])
    clen, _, clen2, ulen = struct.unpack('<4I', e[20:36]); m, m2 = e[36], e[37]; w, h, shapes, tbl = struct.unpack('<4H', e[38:46])
    meth[(m, m2)] += 1
    body = e[36:]
    if m or tbl:
        t = [struct.unpack('<2I', body[16+j*8:24+j*8]) for j in range(tbl // 8)]
        good = tbl % 8 == 0 and 16 + tbl + sum(a for a, _ in t) in range(len(body) - 8, len(body) + 9) and abs(sum(c for _, c in t) - ulen) < 64
        ok += good; bad += not good
        if n < show: print(ident, var, 'name@', nameo, 'key@', keyo, 'clen', clen2, 'ulen', ulen, (m, m2), w, h, shapes, 'blocks', t, 'body', len(body), 'sum', sum(a for a, _ in t), sum(c for _, c in t))
    else:
        rawn += 1; raweq += abs(ulen - (len(body) - 16)) <= 16
        if rawn <= 3: print('RAW', ident, w, h, 'shapes', shapes, 'ulen', ulen, 'body', len(body), body[16:90].hex(' '))
print('methods', meth.most_common(12)); print('block table consistent', ok, 'not', bad, '| raw items', rawn, 'length matches', raweq)
