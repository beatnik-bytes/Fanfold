#!/usr/bin/env python3
"""Draws Resources/Fanfold.icon (Icon Composer's format): continuous paper with a pixel heart.
Usage: research/make_icon.py ; build.sh compiles the result with actool."""
import json, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources", "Fanfold.icon")
os.makedirs(os.path.join(OUT, "Assets"), exist_ok=True)

L, R, TOP, FOLD = 242, 782, 116, 624          # the upright sheet
WL, WR = 178, 846                             # the folds' near edges
FOLDS = [624, 698, 772, 846, 920]             # where the paper folds, going down
HOLE = 20

def circle(x, y, rx, ry):
    return f"M{x-rx:.1f} {y:.1f}a{rx:.1f} {ry:.1f} 0 1 0 {2*rx:.1f} 0a{rx:.1f} {ry:.1f} 0 1 0 {-2*rx:.1f} 0z"

def panel(l0, r0, y0, l1, r1, y1, holes, squash, color, round_top=0):
    """A sheet between two folds, with holes cut through down both sides."""
    if round_top:
        k = round_top
        d = f"M{l0+k} {y0}H{r0-k}Q{r0} {y0} {r0} {y0+k}L{r1} {y1}H{l1}L{l0} {y0+k}Q{l0} {y0} {l0+k} {y0}z"
    else:
        d = f"M{l0} {y0}H{r0}L{r1} {y1}H{l1}z"
    for i in range(holes):
        t = (i + 0.5) / holes
        y, l, r = y0 + (y1-y0)*t, l0 + (l1-l0)*t, r0 + (r1-r0)*t
        d += circle(l+44, y, HOLE, HOLE*squash) + circle(r-44, y, HOLE, HOLE*squash)
    return f'<path fill="{color}" fill-rule="evenodd" d="{d}"/>'

def svg(name, body):
    with open(os.path.join(OUT, "Assets", name), "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{body}</svg>\n')

svg("paper.svg", panel(L, R, TOP, L, R, FOLD, 6, 1, "#FFFDF6", 14))
def fold(i, color):
    near = i % 2                              # odd panels start at the near edge
    a, b = ((WL, WR), (L, R)) if near else ((L, R), (WL, WR))
    return panel(*a, FOLDS[i], *b, FOLDS[i+1], 1, .6, color)
svg("shaded.svg", fold(0, "#BCD3DE") + fold(2, "#BCD3DE"))
svg("lit.svg", fold(1, "#FFFDF6") + fold(3, "#FFFDF6"))

HEART = [".##.##.", "#######", "#######", "#######", ".#####.", "..###..", "...#..."]
P = 50
x0, y0 = 512 - 3.5*P, (TOP+FOLD)/2 - 3.5*P
# One outline, so no seams show between the pixels: along the top of each column, then back along the bottoms.
tops = [next(r for r in range(7) if HEART[r][c] == "#") for c in range(7)]
ends = [max(r for r in range(7) if HEART[r][c] == "#") + 1 for c in range(7)]
points = [p for c in range(7) for p in ((c, tops[c]), (c+1, tops[c]))]
points += [p for c in reversed(range(7)) for p in ((c+1, ends[c]), (c, ends[c]))]
svg("heart.svg", '<path fill="#F0433A" d="M' + "L".join(f"{x0+x*P:g} {y0+y*P:g}" for x, y in points) + 'z"/>')

def layer(name, glass, dark=None):
    d = {"image-name": name + ".svg", "name": name, "glass": glass}
    if dark:   # otherwise dark mode paints white paper in the background's colors
        d["fill-specializations"] = [{"appearance": "dark", "value": {"solid": f"srgb:{dark},1.00000"}}]
    return d
def group(layers, shadow):
    return {"layers": layers, "shadow": {"kind": "neutral", "opacity": shadow},
            "translucency": {"enabled": False, "value": 0.5}}
PAPER, SHADE = "0.93000,0.92000,0.88000", "0.58000,0.68000,0.73000"
icon = {
    "fill": {"linear-gradient": ["display-p3:0.16000,0.62000,0.72000,1.00000", "display-p3:0.05000,0.30000,0.50000,1.00000"]},
    "groups": [group([layer("heart", True)], .3), group([
        layer("paper", False, PAPER), layer("lit", False, PAPER), layer("shaded", False, SHADE)], .5)],
    "supported-platforms": {"squares": ["macOS"]},
}
with open(os.path.join(OUT, "icon.json"), "w") as f:
    json.dump(icon, f, indent=2); f.write("\n")
