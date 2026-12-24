#!/usr/bin/env python3
"""The ready-made designs (.rmc): every project in them as psf.py records.
Usage: rmc.py survey   counts of panel backgrounds, panels, and children of drawn shapes ("Path")
       rmc.py tree COLLECTION/NAME [PATHPREFIX] [MAXBYTES]"""
import glob, os, struct, sys, zlib
from collections import Counter, defaultdict
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import psf
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'original', 'app')
def designs(word=None):
    """(collection/name, numbers, project record with PSD5, preview jpeg)"""
    for f in sorted(glob.glob(ROOT + '/**/*.rmc', recursive=True)):
        c = psf.load(f).kid('CONT'); names = c.kid('NAMS').data
        for k in c.kid('RMHD').kids:
            p = k.kid('PROJ')
            if not p: continue
            at = struct.unpack('<I', k.data[:4])[0]
            name = os.path.basename(f)[:-4] + '/' + names[at:names.index(b'\0', at)].decode('mac_roman')
            if word and word.lower() not in name.lower(): continue
            nums = struct.unpack('<6H', k.data[4:16])
            try:
                r = psf.Rec(p.data, 0); tm = r.kid('TMBN')
                if r.kid('ZPD5'):
                    d = r.kid('ZPD5').data; r = psf.Rec(zlib.decompress(d[8:]), 0)
                yield name, nums, r.kid('PSD5'), tm.data[4:] if tm else None
            except Exception as e: yield name, nums, None, repr(e)
if __name__ == '__main__':
    if sys.argv[1] == 'tree':
        pre = sys.argv[3] if len(sys.argv) > 3 else ''; lim = int(sys.argv[4]) if len(sys.argv) > 4 else 64
        for name, nums, r, _ in designs(sys.argv[2]):
            print('#', name, nums)
            for x in r.walk() if r else []:
                if x.path.startswith(pre): print(f"{x.o:6x} {x.path} v{x.ver} len={len(x.data)}"); psf.hexdump(x.data, lim)
        sys.exit()
    kinds, bad, paths, panl, bg, bglen, multi, pk = Counter(), Counter(), Counter(), Counter(), Counter(), defaultdict(Counter), Counter(), defaultdict(Counter)
    ex = {}
    for name, nums, r, pre in designs():
        if r is None: bad[pre[:60]] += 1; continue
        for x in r.kids:
            kinds[x.name] += 1
            if x.name == 'COMP':
                n = psf.compname(x)
                if n in ('Path', 'Shape') or not any(k.name in ('Ston', 'Head', 'Calb', '\x03\x16\x00\x01', '\x02\x16\x00\x01', '\x02\x16\x00\x06', '\x02\x16\x00\x05') for k in x.kids):
                    pk[n][tuple(repr(k.name) for k in x.kids)] += 1; ex.setdefault((n, tuple(k.name for k in x.kids)), name)
            if x.name == 'PANL':
                panl[(len(x.data), nums[1])] += 1; multi[tuple(k.name for k in x.kids)] += 1
                for k in x.kids:
                    if k.name == 'CBKD': t = k.data[:2].hex(); bg[t] += 1; bglen[t][len(k.data)] += 1; ex.setdefault('bg' + t, name)
    print('damaged', bad); print('top', kinds); print('PANL sizes, kind', panl.most_common(30)); print('PANL kids', multi.most_common(8))
    print('backgrounds', bg); [print(' ', t, c.most_common(6), ex['bg' + t]) for t, c in bglen.items()]
    for n, c in sorted(pk.items()): print(n, [(a, b, ex.get((n, tuple(eval(q) for q in a)))) for a, b in c.most_common(4)])
