#!/usr/bin/env python3
"""Clip-art items as (source, id, header, body). From a collection's item table, or the art records of .psf files."""
import struct
MAG = b'\0\0\xa6\x79MMMM'
def records(d):
    i = d.find(MAG)
    while i >= 0:
        k, s, p, cb, dl = struct.unpack('>5I', d[i+24:i+44]); yield i, k, s, (0 if cb == 0xffffffff else cb), dl
        i = d.find(MAG, i + 1)
def collection(path):
    d = open(path, 'rb').read(); r = list(records(d))
    idx = next(n for n, x in enumerate(r) if x[4] == 8 and x[1] > 0)
    for o, k, s, cb, dl in r[idx+1:idx+1+r[idx][1]]:
        e = d[o+56+cb:o+56+cb+dl]
        if len(e) >= 52: yield struct.unpack('<IH', e[:6]), e[:36], e[36:]
def unpack(b):
    """The drawing commands of an item's body: header (method = length bits, 1, width, height, shapes, table size), table, data.
    One LZSS stream, whatever the table says: flag bytes, lowest bit first (1 = plain byte), pairs = length - 3 in the top bits, place in ring."""
    m, t = b[0], struct.unpack('<H', b[8:10])[0]
    if not m: return b[16:], None  # up to 11 zeros follow; the entry's size at 32 is the true one
    size = sum(struct.unpack('<2I', b[16+j*8:24+j*8])[1] for j in range(t // 8))
    n = 1 << (16 - m); ring = bytearray(n); r = n - (1 << m) - 2; out = bytearray(); p = 16 + t
    while len(out) < size:
        f = b[p] | 256; p += 1
        while f > 1 and len(out) < size:
            if f & 1: c = b[p:p+1]; p += 1
            else:
                v = b[p] << 8 | b[p+1]; p += 2; o = v & (n - 1); c = None
            if c is not None: out += c; ring[r] = c[0]; r = (r + 1) % n
            else:
                for q in range((v >> (16 - m)) + 3): x = ring[(o + q) % n]; out.append(x); ring[r] = x; r = (r + 1) % n
            f >>= 1
    return bytes(out[:size]), (len(out) - size, 16 + t + sum(struct.unpack('<2I', b[16+j*8:24+j*8])[0] for j in range(t // 8)) - p)
