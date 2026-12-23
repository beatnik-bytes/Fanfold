#!/usr/bin/env python3
"""Outline of a Print Shop 2 .psf: the record tree. Usage: psf_dump.py FILE [maxbytes]
Record header (56 bytes, big-endian): 0000a679 'MMMM' tag(4) 'PSD5RDOC' 0(4) children(4) size(4) pad(4) childBytes(4) dataLen(4)
 0d0d version(2) ffffffff 0000ff00. Field meanings are worked out from samples; '?' marks guesses."""
import sys, struct
d = open(sys.argv[1], 'rb').read(); lim = int(sys.argv[2]) if len(sys.argv) > 2 else 24
MAG = b'\0\0\xa6\x79MMMM'
pos = []; i = d.find(MAG)
while i >= 0: pos.append(i); i = d.find(MAG, i + 1)
stack = []
for n, o in enumerate(pos):
    kids, size, pad, cb, dl = struct.unpack('>5I', d[o+24:o+44]); ver = d[o+46:o+48].hex()
    end = o + 56 + size
    while stack and o >= stack[-1]: stack.pop()
    nxt = pos[n+1] if n+1 < len(pos) else len(d)
    data = d[o+56:o+56+min(dl, lim)]
    after = o + 56 + dl + pad
    print(f"{o:6x} {'  '*len(stack)}kids={kids} size={size} pad={pad} cb={cb} len={dl} v={ver} gap={nxt-after} | {data.hex(' ',4)} | {''.join(chr(b) if 32<=b<127 else '.' for b in data)}")
    if kids: stack.append(end)
