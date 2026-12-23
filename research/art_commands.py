#!/usr/bin/env python3
"""(width is in 1/1200 inch on paper, whatever the scale: matched stroke by stroke with the October 2008 PDF.)
Clip-art drawing commands: parse(data) gives a list, and raises Unknown(position, commands so far) at what it doesn't know."""
import struct
class Unknown(Exception): pass
def u16(d, p): return d[p] | d[p+1] << 8
def s8(x): return x - 256 if x > 127 else x
def s16(x): return x - 65536 if x > 32767 else x
def poly(d, p, n):
    pts = []; x = y = 0
    for _ in range(n):
        c = d[p]; p += 1
        if c == 0xf0: x, y = s16(u16(d, p)), s16(u16(d, p+2)); p += 4
        elif c == 0xff: x -= s8(d[p]); y -= s8(d[p+1]); p += 2
        elif c >> 4 == 15 or c & 15 == 15: raise ValueError(f'poly {c:02x}')
        else: x -= (c >> 4) - 7; y -= (c & 15) - 7
        pts.append((x, y))
    return pts, p
def bezier(d, p, n):
    pts = []; x = y = 0
    for _ in range(n):
        if d[p] == 0x80: x, y = s16(u16(d, p+1)), s16(u16(d, p+3)); p += 5
        else: x -= s8(d[p]); y -= s8(d[p+1]); p += 2
        pts.append((x, y))
    return pts, p
def points(d, p, n, flag):
    """Steps BACK from the point before (subtracted; see art_closing.py; a shape's first is from the last shape's end, not done here), packed as the flag says: 8 half-bytes less 7 (ff: two bytes, f0: a place), 4 places, else bytes (80: a place)."""
    if flag & 8: return poly(d, p, n)
    if flag & 4: return [(s16(u16(d, p+4*i)), s16(u16(d, p+4*i+2))) for i in range(n)], p + 4 * n
    return bezier(d, p, n)
def segments(s):
    out = []; p = 0; need = 0
    while p < len(s):
        c = chr(s[p]); p += 1
        if c == '\0': break
        n = 1
        if c in 'LB': n = s[p]; p += 1
        elif c not in 'MC': raise ValueError('segment ' + repr(c))
        out.append((c, n)); need += {'M': 1, 'L': n, 'B': 3 * n, 'C': 0}[c]
    return out, need
def parse(d, count):
    """count is the third number after the method in the item's header; what follows the last command is leftovers."""
    p = 0; out = []
    while len(out) < count:
        if p >= len(d): raise Unknown(p, 'ended early', out)
        c = d[p]; at = p
        try:
            if c == 0x10:
                out.append(('next',)); p += 2
            elif c == 0x0c: out.append(('width', d[p+1])); p += 2
            elif c in (0x0e, 0x0f): out.append(('color' if c == 0x0e else 'color2', tuple(d[p+1:p+4]))); p += 4
            elif c == 0x0b:
                f, sl, n = d[p+1], u16(d, p+2), u16(d, p+4); segs, need = segments(d[p+6:p+6+sl])
                if need != n: raise ValueError(f'path needs {need} has {n}')
                pts, p = points(d, p + 6 + sl, n, f); out.append(('path', f, segs, pts))
            elif c == 0x08: pts, q = points(d, p + 4, u16(d, p+2), d[p+1]); out.append(('poly', d[p+1], pts)); p = q
            elif c == 0x02: out.append(('two', d[p+1], struct.unpack('<4h', d[p+2:p+10]))); p += 10
            elif c == 0x01: pts, q = points(d, p + 4, u16(d, p+2), d[p+1]); out.append(('line', d[p+1], pts)); p = q
            elif c == 0x12:
                gradients = []; q = p + 3
                for _ in range(u16(d, p+1)):
                    n = u16(d, q+2); gradients.append((u16(d, q), [(tuple(d[x:x+3]), d[x+4], d[x+5]) for x in range(q+4, q+4+6*n, 6)])); q += 4 + 6 * n
                out.append(('gradients', gradients)); p = q
            elif c == 0x13:
                n = u16(d, p+1); out.append(('placed', [struct.unpack('<H10x5h6f', d[q:q+46]) for q in range(p+3, p+3+46*n, 46)])); p += 3 + 46 * n
            elif c == 0x11: out.append(('gradient', u16(d, p+1), d[p+3])); p += 4
            else: raise ValueError(f'op {c:02x}')
        except (ValueError, IndexError, struct.error) as e: raise Unknown(at, str(e), out)
    parse.end = p
    return out
