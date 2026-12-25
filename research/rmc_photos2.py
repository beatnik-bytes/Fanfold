#!/usr/bin/env python3
"""Which named photos of the ready-made designs are in the photo library, formats of embedded ones, and cut-out outlines (03160004) against photo sizes."""
import os, struct, subprocess, sys
from collections import Counter, defaultdict
import psf, rmc, rmc_paths
P = '\x03\x16\x00'
root = os.path.expanduser('~/Library/Application Support/Fanfold/Art/Photos')
have = {}
for d, _, fs in os.walk(root):
    for f in fs: have[os.path.relpath(os.path.join(d, f), root).lower()] = os.path.join(d, f)
bases = defaultdict(list)
for k in have: bases[os.path.basename(k)].append(k)
res, miss, fmt, clip, parts, samples, flags = Counter(), Counter(), Counter(), Counter(), Counter(), [], Counter()
for name, nums, r, _ in rmc.designs():
    for c in rmc_paths.comps(r) if r else []:
        d = c.kid(P + '\x01'); n = c.kid(P + '\x03')
        if not d: continue
        d = d.data; size = struct.unpack('<I', d[22:26])[0]; flags[d[:6].hex()] += 1
        part = [round(x, 3) for x in struct.unpack('<4f', d[6:22])]; parts['whole' if part == [0, 0, 1, 1] else 'part'] += 1
        path = n.data[4:].split(b'\0')[0].decode('mac_roman').replace('\\', '/').lower() if n and len(n.data) > 5 else None
        if size: fmt[d[26:34].hex()] += 1
        else:
            if path is None: res['no name'] += 1
            elif path in have: res['found'] += 1
            elif os.path.basename(path) in bases: res['other folder %d' % min(len(bases[os.path.basename(path)]), 2)] += 1; miss[path] += 1
            else: res['missing'] += 1; miss[path] += 1
        o = c.kid(P + '\x04')
        if o:
            cnt = struct.unpack('<I', o.data[:4])[0]; v = struct.unpack('<8f', c.kid('VIEW').data[:32])
            clip[(cnt, len(o.data))] += 1
            if path in have and len(samples) < 14 and (len(samples) < 7 or cnt > 1): samples.append((name, have[path], cnt, o.data, v, part))
print(res); print('missing', len(miss), miss.most_common(12)); print('formats', fmt.most_common(12)); print(parts, flags.most_common(5)); print('clips', clip.most_common(12))
for name, f, cnt, d, v, part in samples:
    o = subprocess.run(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', '-g', 'dpiWidth', f], capture_output=True, text=True).stdout.split()
    print(name, os.path.basename(f), o[-5:], 'view', [round(x, 2) for x in v], part, 'n', cnt, len(d)); print('   ', d[:176].hex(' ', 4))
