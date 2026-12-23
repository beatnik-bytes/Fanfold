#!/usr/bin/env python3
"""Font tables, text runs and headlines of a .psf. Usage: psf_fonts.py FILE"""
import sys, struct
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from psf import *
def fonts(b):
    n = struct.unpack('<I', b[:4])[0]; out = []
    for i in range(n):
        r = b[4+282*i:4+282*i+282]; st, sz, c1, c2 = struct.unpack('<4I', r[:16])
        out.append((i, st, sz/20, r[8:16].hex(), r[16:272].split(b'\0')[0].decode('latin1'), r[272:].hex()))
    return out, b[4+282*n:].hex()
for x in load(sys.argv[1]).walk():
    if x.name == 'FONT' and len(x.data) > 4: print(x.path); f, rest = fonts(x.data); [print('  ', y) for y in f]; print('   rest', rest[:80])
    if x.name in ('Ston',):
        b = x.data; print(x.path, len(b)); print('  head', b[:16].hex(' ',4)); i = 16
        # tagged tables until 'scContUnit'
        e = b.find(b'scContUnit'); print('  ', b[16:min(e-440,400)].hex(' ', 4))
        t = b[e:]; print('  unit', t[:60].hex(' ', 4)); n = struct.unpack('<I', t[0x34:0x38])[0]; print('  after', t[0x30:].hex(' ', 4))
    if x.name == 'Head': print(x.path, len(x.data)); hexdump(x.data, 400)
