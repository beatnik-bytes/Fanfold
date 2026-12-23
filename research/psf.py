#!/usr/bin/env python3
"""Print Shop 2 .psf reader for research. Record: 56-byte big-endian header (magic a679, MMMM, tag, PSD5RDOC, 0, children, payload size,
pad, data offset or ffffffff, data length, ...), payload (children and data), then one 32-byte directory entry per child
(name, index, 0200, offset, length, MMMM, 0, 0) or one blank entry. Contents are little-endian.
Usage: psf.py survey FILE...   |  psf.py tree FILE [PATHPREFIX] [MAXBYTES]"""
import sys, struct
from collections import Counter, defaultdict
class Rec:
    def __init__(s, d, o, name='ROOT', path=''):
        assert d[o:o+8] == b'\0\0\xa6\x79MMMM', hex(o)
        s.o, s.name, s.path = o, name, path
        k, size, pad, off, ln = struct.unpack('>5I', d[o+24:o+44]); s.ver = d[o+46:o+48].hex()
        p = o + 56; s.data = b'' if off == 0xffffffff else d[p+off:p+off+ln]; s.kids = []
        t = p + size; s.end = t + 32 * max(k, 1)
        for i in range(k):
            e = d[t+32*i:t+32*i+32]; nm = e[:4].decode('latin1'); eo, el = struct.unpack('>2I', e[12:20])
            s.kids.append(Rec(d, p + eo, nm, f"{path}/{nm}"))
    def walk(s):
        yield s
        for k in s.kids: yield from k.walk()
    def kid(s, n): return next((k for k in s.kids if k.name == n), None)
def load(f):
    d = open(f, 'rb').read(); return Rec(d, 0)
def hexdump(b, lim):
    for k in range(0, min(len(b), lim), 16):
        r = b[k:k+16]; print(f"      {k:4x} {r.hex(' ',4):36} {''.join(chr(c) if 32<=c<127 else '.' for c in r)}")
def compname(c): n = struct.unpack('<I', c.data[:4])[0]; return c.data[4:4+n].split(b'\0')[0].decode('latin1')
if __name__ == '__main__':
    if sys.argv[1] == 'survey':
        paths, comps, rows = defaultdict(Counter), Counter(), []
        for f in sys.argv[2:]:
            r = load(f)
            for x in r.walk(): paths[x.path][(x.ver, len(x.data))] += 1
            c = [x for x in r.kid('PSD5').kids if x.name == 'COMP']
            comps.update(compname(x) for x in c)
            rows.append((f.split('/')[-1], [compname(x) for x in c]))
        for r in rows: print(r[0][:38].ljust(38), dict(Counter(r[1])))
        print(comps)
        for p, c in sorted(paths.items()): print(p, sum(c.values()), c.most_common(4))
    else:
        r = load(sys.argv[2]); pre = sys.argv[3] if len(sys.argv) > 3 else ''; lim = int(sys.argv[4]) if len(sys.argv) > 4 else 64
        for x in r.walk():
            if x.path.startswith(pre):
                print(f"{x.o:6x} {x.path} v{x.ver} len={len(x.data)}"); hexdump(x.data, lim)
