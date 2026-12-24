#!/usr/bin/env python3
"""Ready-made designs of the old app that have a border, with their previews. Usage: border_uses.py OUT-FOLDER COLLECTION.rmc..."""
import sys, struct, os, collections, zlib
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
R = __file__.rsplit("/", 1)[0] + '/original/app/F00170F8/Contents/Resources/Collections/'; lib = {}
for f in ('BR040409.brc', 'BR050409.brc'):
    c = load(R + f).kid('CONT'); N = c.kid('NAMS').data
    for k in c.kids[0].kids: b = k.data; no = struct.unpack('<I', b[8:12])[0]; lib[b[92:]] = (N[no:N.index(b'\0', no)].decode('mac_roman'), b[28:36].hex())
out = sys.argv[1]; os.makedirs(out, exist_ok=True); used = collections.Counter(); kinds = collections.Counter(); bad = collections.Counter(); most = {}
heads = {k[:120]: v for k, v in lib.items()}
for f in sys.argv[2:]:
    for r in load(f).walk():
        if r.name != 'PROJ': continue
        try: p = Rec(r.data, 0)
        except Exception as e: bad[type(e).__name__] += 1; continue
        jpg = next((k.data for k in p.walk() if b'\xff\xd8\xff' in k.data[:64]), b'')
        z = p.kid('ZPD5'); body = Rec(zlib.decompress(z.data[8:]), 0) if z else p  # ZPD5: size, packed size, zlib of a record
        for c in body.walk():
            if c.name != 'COMP' or not c.data: continue
            kinds[compname(c)] += 1
            if 'order' not in compname(c): continue
            b = next((k.data for k in c.kids if k.name.startswith('\x02')), b'')
            n = next((v for h, v in heads.items() if h in b[:400]), ('?', b[6:14].hex())); n = n + (compname(c),); used[n] += 1
            if jpg and len(jpg) > len(most.get(n, b'')):  # the most detailed preview
                most[n] = jpg; open(f"{out}/{n[2]} {n[0].replace('/', '-')}.jpg", 'wb').write(jpg[jpg.find(b'\xff\xd8\xff'):])
print('unread', bad); print(kinds.most_common(30)); print(len(used)); print(used.most_common(60))
