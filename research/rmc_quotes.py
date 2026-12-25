#!/usr/bin/env python3
"""The old app's quotes and verses (QV*.qvc): categories with counts, and what is unusual in them.  rmc_quotes.py [WORD] shows those with it."""
import psf, struct, sys
from collections import Counter
c = psf.load('original/app/F00170F8/Contents/Resources/Collections/QV040409.qvc').kid('CONT')
names, words, cats = (c.kid(n).data for n in ('NAMS', 'QVKW', 'CTQV'))
def z(d, p): return d[p:d.index(b'\0', p)]
n = struct.unpack('<I', cats[:4])[0]; p = 4; kinds = {}
for _ in range(n):
    a, b = struct.unpack('<2H', cats[p:p+4]); s = z(cats, p+4); kinds[a] = (b, s.decode('mac_roman')); p += 5 + len(s)
quotes = []
for k in c.kid('QVHD').kids:
    name, key, size, cat = struct.unpack('<4I', k.data[:16]); klen = struct.unpack('<I', words[key:key+4])[0]
    quotes.append((z(names, name), k.data[16:16+size], cat & 0xffff, cat >> 16, words[key+4:key+4+klen].split(b'\0')[:-1], len(k.data) - 16 - size))
if __name__ == '__main__':
    if len(sys.argv) > 1:
        for q in quotes:
            if sys.argv[1].encode() in q[1]: print(q[0], q[2], q[4], q[1])
        sys.exit()
    uses = Counter(q[2] for q in quotes)
    print(len(quotes), 'quotes', len(kinds), 'categories, end', p, len(cats)); 
    for k, v in kinds.items(): print(k, v, uses.get(k, 0))
    print('unknown categories', [k for k in uses if k not in kinds], 'high', Counter(q[3] for q in quotes), 'left over', Counter(q[5] for q in quotes))
    odd = Counter(b for q in quotes for b in q[0] + q[1] if b > 126 or b < 32); print('odd bytes', {hex(k): v for k, v in odd.items()})
    for b in odd:
        if b > 126: print(hex(b), next(q[1][max(0, q[1].find(b)-15):q[1].find(b)+15] for q in quotes if b in q[1] or b in q[0]))
    print('lengths', sorted(len(q[1]) for q in quotes)[::200], 'with author line', sum(b'\n--' in q[1] or b'\n -' in q[1] for q in quotes))
    print('ends', Counter(q[1][-3:] for q in quotes).most_common(5), 'same twice', len(quotes) - len({q[1] for q in quotes}))
