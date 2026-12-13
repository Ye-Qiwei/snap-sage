"""Generate four app-icon concepts for ComposeCoach (构图助手) as 1024x1024 full-bleed SVGs.

iOS applies the rounded mask itself, so every SVG is a full square with an opaque background.
"""
import math
import os
import sys

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTCollection

OUT = os.path.dirname(os.path.abspath(__file__))
S = 1024
PHI = (1 + 5 ** 0.5) / 2


def svg(body, bg):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}" width="{S}" height="{S}">'
        f'<rect width="{S}" height="{S}" fill="{bg}"/>{body}</svg>\n'
    )


def brackets(x0, y0, x1, y1, arm, width, color, opacity=1.0):
    """Four viewfinder corner brackets on the box (x0,y0)-(x1,y1)."""
    d = (
        f"M{x0},{y0 + arm} L{x0},{y0} L{x0 + arm},{y0} "
        f"M{x1 - arm},{y0} L{x1},{y0} L{x1},{y0 + arm} "
        f"M{x1},{y1 - arm} L{x1},{y1} L{x1 - arm},{y1} "
        f"M{x0 + arm},{y1} L{x0},{y1} L{x0},{y1 - arm}"
    )
    return (
        f'<path d="{d}" fill="none" stroke="{color}" stroke-opacity="{opacity}" stroke-width="{width}" '
        f'stroke-linecap="round" stroke-linejoin="round"/>'
    )


# ---------- A 取景三分: viewfinder brackets, thirds grid, subject on a power point ----------
def concept_a():
    bg, white, green = "#121417", "#FFFFFF", "#3DDC84"
    x0, x1 = 176, 848
    t1, t2 = x0 + (x1 - x0) / 3, x0 + 2 * (x1 - x0) / 3
    grid = "".join(
        f'<line x1="{v:.1f}" y1="{x0}" x2="{v:.1f}" y2="{x1}"/><line x1="{x0}" y1="{v:.1f}" x2="{x1}" y2="{v:.1f}"/>'
        for v in (t1, t2)
    )
    body = (
        f'<g stroke="{white}" stroke-opacity="0.2" stroke-width="10">{grid}</g>'
        + brackets(x0, x0, x1, x1, 116, 44, white)
        + f'<circle cx="{t2:.1f}" cy="{t1:.1f}" r="104" fill="none" stroke="{green}" stroke-opacity="0.35" stroke-width="14"/>'
        + f'<circle cx="{t2:.1f}" cy="{t1:.1f}" r="58" fill="{green}"/>'
    )
    return svg(body, bg)


# ---------- B 引导框: tilted current frame settling into the level target frame ----------
def concept_b():
    bg, white, green = "#0F2E3C", "#FFFFFF", "#4ADE80"
    w, h = 336, 448  # 3:4 portrait, the app's capture aspect
    cx, cy = 512, 512
    current = (
        f'<g transform="rotate(-12 {cx} {cy})">'
        f'<rect x="{cx - w / 2:.1f}" y="{cy - h / 2:.1f}" width="{w}" height="{h}" rx="24" fill="none" '
        f'stroke="{white}" stroke-opacity="0.55" stroke-width="24" stroke-dasharray="50 32" stroke-linecap="round"/></g>'
    )
    tw, th = 492, 656
    target = brackets(cx - tw / 2, cy - th / 2, cx + tw / 2, cy + th / 2, 132, 46, green)
    body = current + target + f'<circle cx="{cx}" cy="{cy}" r="22" fill="{green}"/>'
    return svg(body, bg)


# ---------- C 黄金螺旋: golden spiral in a golden rectangle ----------
def golden_spiral(x, y, w, h, n=10):
    pts = [(x, y)]
    arcs = []
    splits = []
    for i in range(n):
        k = i % 4
        if k == 0:  # square on top
            s = w
            end = (x + s, y + s)
            splits.append(((x, y + s), (x + w, y + s)))
            y, h = y + s, h - s
        elif k == 1:  # square on the right
            s = h
            end = (x + w - s, y + s)
            splits.append(((x + w - s, y), (x + w - s, y + h)))
            w = w - s
        elif k == 2:  # square at the bottom
            s = w
            end = (x, y + h - s)
            splits.append(((x, y + h - s), (x + w, y + h - s)))
            h = h - s
        else:  # square on the left
            s = h
            end = (x + s, y)
            splits.append(((x + s, y), (x + s, y + h)))
            x, w = x + s, w - s
        arcs.append(f"A{s:.2f},{s:.2f} 0 0 1 {end[0]:.2f},{end[1]:.2f}")
        pts.append(end)
    d = f"M{pts[0][0]:.2f},{pts[0][1]:.2f} " + " ".join(arcs)
    return d, splits, pts[-1]


def concept_c():
    bg, ink, accent = "#F3EEE4", "#1E2430", "#D4572E"
    h = 736
    w = h / PHI
    x, y = (S - w) / 2, (S - h) / 2
    d, splits, _ = golden_spiral(x, y, w, h, n=6)
    _, _, eye = golden_spiral(x, y, w, h, n=40)
    lines = "".join(
        f'<line x1="{a[0]:.1f}" y1="{a[1]:.1f}" x2="{b[0]:.1f}" y2="{b[1]:.1f}"/>' for a, b in splits[:6]
    )
    body = (
        f'<g stroke="{ink}" stroke-opacity="0.16" stroke-width="8" fill="none">'
        f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}"/>{lines}</g>'
        f'<path d="{d}" fill="none" stroke="{ink}" stroke-width="28" stroke-linecap="round"/>'
        f'<circle cx="{eye[0]:.1f}" cy="{eye[1]:.1f}" r="30" fill="{accent}"/>'
    )
    return svg(body, bg)


# ---------- D 印章「构」: the character 构 framed by viewfinder brackets on seal red ----------
def glyph_path(char, size, cx, cy):
    ttc = TTCollection("/usr/share/fonts/opentype/noto/NotoSerifCJK-Black.ttc")
    font = next(f for f in ttc.fonts if "SC" in f["name"].getDebugName(1))
    gs = font.getGlyphSet()
    name = font.getBestCmap()[ord(char)]
    bp = BoundsPen(gs)
    gs[name].draw(bp)
    xmin, ymin, xmax, ymax = bp.bounds
    pen = SVGPathPen(gs)
    gs[name].draw(pen)
    k = size / font["head"].unitsPerEm
    tx = cx - k * (xmin + xmax) / 2
    ty = cy + k * (ymin + ymax) / 2
    return f'<path transform="translate({tx:.2f} {ty:.2f}) scale({k:.5f} {-k:.5f})" d="{pen.getCommands()}"/>'


def concept_d(bg="#B93A2C", paper="#FBF5EC"):
    body = brackets(184, 184, 840, 840, 104, 34, paper) + f'<g fill="{paper}">{glyph_path("构", 540, 512, 516)}</g>'
    return svg(body, bg)


if __name__ == "__main__":
    # iOS appearance variants of the chosen icon (D)
    with open(os.path.join(OUT, "icon_D_dark.svg"), "w") as f:
        f.write(concept_d(bg="#17110F", paper="#E2553F"))
    with open(os.path.join(OUT, "icon_D_tinted.svg"), "w") as f:
        f.write(concept_d(bg="#000000", paper="#FFFFFF"))
    for key, fn in (("A", concept_a), ("B", concept_b), ("C", concept_c), ("D", concept_d)):
        with open(os.path.join(OUT, f"icon_{key}.svg"), "w") as f:
            f.write(fn())
    print("ok")
