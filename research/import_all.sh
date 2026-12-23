#!/bin/bash
# Imports every old project and draws it. Usage: import_all.sh OUTDIR  (four at a time)
out="$1"; tool=.build/debug/fanfold-tool; mkdir -p "$out"
one() { n="$(basename "$1" .psf)"; n="${n// /_}"; rm -rf "$2/$n.fanfold"
  "$3" import "$1" "$2/$n.fanfold" > "$2/$n.txt" 2>&1 && "$3" render "$2/$n.fanfold" "$2/$n.png" || echo "FAILED $n: $(cat "$2/$n.txt")"; }
export -f one
find TWPM -name '*.psf' -print0 | xargs -0 -P 4 -I{} bash -c 'one "$0" "$1" "$2"' {} "$out" "$tool"
echo "$(ls -d "$out"/*.png | wc -l) drawn"
