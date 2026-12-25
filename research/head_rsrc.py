#!/usr/bin/env python3
"""The old app's headline resources: writes its pictures (PICT) as files and lists the settings of its sample styles (Hrmd). Usage: head_rsrc.py OUTFOLDER"""
import os, struct, sys
b = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'original/app/F00170F8/Contents/Resources/HeadlineResource.rsrc'), 'rb').read()
data, mp = struct.unpack('>2I', b[:8]); types = mp + struct.unpack('>H', b[mp+24:mp+26])[0]; names = mp + struct.unpack('>H', b[mp+26:mp+28])[0]
def resources():
    for i in range(struct.unpack('>H', b[types:types+2])[0] + 1):
        kind, n, off = struct.unpack('>4s2H', b[types+2+i*8:types+10+i*8])
        for j in range(n + 1):
            num, name, at = struct.unpack('>hhI', b[types+off+j*12:types+off+j*12+8]); at = data + (at & 0xffffff)
            label = b[names+name+1:names+name+1+b[names+name]].decode('mac_roman') if name >= 0 else ''
            yield kind.decode('mac_roman'), num, label, b[at+4:at+4+struct.unpack('>I', b[at:at+4])[0]]
if __name__ == '__main__':
    os.makedirs(sys.argv[1], exist_ok=True)
    for kind, num, label, d in resources():
        if kind == 'PICT': open(f'{sys.argv[1]}/{num}.pict', 'wb').write(bytes(512) + d)
        if kind == 'Hrmd' and num < 14204 or kind not in ('PICT', 'Hrmd'): print(kind, num, label, len(d), d[:160].hex(' ', 2))
