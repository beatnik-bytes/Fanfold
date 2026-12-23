#!/usr/bin/env python3
"""Unpack The Print Shop 2 from its installer, using the catalogue catalog.m writes.
Usage: unpack_installer.py catalog.txt.xml Archive.zp OUTDIR
Each fork is one zlib stream (or stored bytes) at OffsLO, Length bytes long. Resource forks go to NAME.rsrc-fork."""
import sys, os, re, zlib, plistlib
cat, arc, out = sys.argv[1:4]
xml = open(cat, 'rb').read()
root = plistlib.loads(xml)
print('top keys', list(root)); n = bad = total = 0
pk = root['YAAllObjectsPropertiesKey']
f = open(arc, 'rb')
for uid, p in pk.items():
    if not isinstance(p, dict) or 'FilesList' not in p: continue
    files = p['FilesList']
    print(uid, {k: (v if isinstance(v, (str, int)) else type(v).__name__) for k, v in p.items()}, len(files), 'entries')
    base = os.path.join(out, uid[:8])
    for e in files:
        rel = e['EntryPath']
        if rel.startswith('/') or '..' in rel.split('/'): print('skip', rel); continue
        dst = os.path.join(base, rel); t = e['Attributes'].get('NSFileType')
        if t == 'NSFileTypeDirectory': os.makedirs(dst, exist_ok=True); continue
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if t == 'NSFileTypeSymbolicLink': continue
        if not e.get('Forks'): open(dst, 'wb').close()
        for k in e.get('Forks', []):
            data = b''
            for s in k['Segments']:
                off = s['OffsLO'] % (1 << 32) + (s.get('OffsHI', 0) << 32)
                f.seek(off); raw = f.read(s['Length'])
                try: data += zlib.decompress(raw)
                except zlib.error: data += raw; bad += 1
            open(dst + ('.rsrc-fork' if k['ForkName'] else ''), 'wb').write(data); n += 1; total += len(data)
            if not k['ForkName'] and len(data) != e['Attributes'].get('NSFileSize'): print('size?', rel, len(data), e['Attributes'].get('NSFileSize'))
print(n, 'forks', total, 'bytes;', bad, 'stored/undecodable')
