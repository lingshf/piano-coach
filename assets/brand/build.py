"""Writes the Piano Coach icon SVGs from one geometry: python assets/brand/build.py"""
from pathlib import Path

HERE = Path(__file__).parent

IVORY, GOLD = "#FBF5E9", "#F0B44C"
TILE = ("#21766F", "#0E4A49")          # deep teal, top-left -> bottom-right
DARK_TILE = ("#22292A", "#0D1112")
DARK_IVORY = "#E9F2EF"

TOP, BOTTOM, R = 0, 632, 36            # white keys
BLACK_BOTTOM, BLACK_R, BLACK_W = 378, 28, 140


def keys(gap):
    """Three white keys with the two black keys cut out, so the tile (or transparency) shows through."""
    w = 200
    width = 3 * w + 2 * gap
    black = [(j + 1) * (w + gap) - gap / 2 for j in range(2)]  # black-key centres
    paths = []
    for i in range(3):
        x0, x1 = i * (w + gap), i * (w + gap) + w
        left = black[i - 1] + BLACK_W / 2 if i > 0 else None
        right = black[i] - BLACK_W / 2 if i < 2 else None
        d = f"M{left if left is not None else x0} {TOP}"
        if right is not None:
            d += (f"H{right}V{BLACK_BOTTOM - BLACK_R}"
                  f"A{BLACK_R} {BLACK_R} 0 0 0 {right + BLACK_R} {BLACK_BOTTOM}H{x1}")
        else:
            d += f"H{x1}"
        d += f"V{BOTTOM - R}A{R} {R} 0 0 1 {x1 - R} {BOTTOM}H{x0 + R}A{R} {R} 0 0 1 {x0} {BOTTOM - R}"
        if left is not None:
            d += f"V{BLACK_BOTTOM}H{left - BLACK_R}A{BLACK_R} {BLACK_R} 0 0 0 {left} {BLACK_BOTTOM - BLACK_R}"
        paths.append(d + "Z")
    return paths, (width / 2, BOTTOM / 2)


# The author's initials, engraved small at the foot of the accent key (local units, 0..84 x 0..90).
LS = "M0 0V90H32M82 14C74 1 48 0 46 20C44 40 84 44 84 68C84 90 52 94 44 78"


def mark(ivory, accent, gap=24, ls=None):
    """The middle key is the accent: the key the coach asks you to play next. ls: ink for the L·S, or None."""
    paths, centre = keys(gap)
    body = "\n    ".join(f'<path d="{d}" fill="{accent if i == 1 else ivory}"/>' for i, d in enumerate(paths))
    if ls:
        x = 200 + gap + 100 - 42  # centred on the accent key
        body += (f'\n    <path d="{LS}" transform="translate({x:g} {BOTTOM - 150})" fill="none" stroke="{ls}"'
                 f' stroke-width="15" stroke-linecap="round" stroke-linejoin="round"/>')
    return body, centre


def svg(art, scale, tile=None, radius=0):
    defs = background = group = ""
    if tile:
        defs = (f'<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">'
                f'<stop offset="0" stop-color="{tile[0]}"/><stop offset="1" stop-color="{tile[1]}"/>'
                f'</linearGradient></defs>\n  ')
        background = f'<rect width="1024" height="1024" rx="{radius}" fill="url(#bg)"/>\n  '
    if art:
        body, (cx, cy) = art
        group = f'<g transform="translate(512 512) scale({scale}) translate({-cx:g} {-cy:g})">\n    {body}\n  </g>\n'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">\n'
            f'  {defs}{background}{group}</svg>\n')


# Scales: 1.15 makes the mark ~73 % of the full-bleed tile; the small rounded tile uses wider gaps and a larger
# mark so the keys stay separate at 16 px, and drops the L·S; 0.66 keeps the corners inside Android's adaptive safe circle (66/108).
files = {
    "icon.svg": svg(mark(IVORY, GOLD, ls=TILE[1]), 1.15, TILE),
    "icon-dark.svg": svg(mark(DARK_IVORY, GOLD, ls=DARK_TILE[1]), 1.15, DARK_TILE),
    "icon-small.svg": svg(mark(IVORY, GOLD, gap=40), 1.18, TILE, radius=200),
    "icon-small-dark.svg": svg(mark(DARK_IVORY, GOLD, gap=40), 1.18, DARK_TILE, radius=200),
    "icon-foreground.svg": svg(mark(IVORY, GOLD, ls=TILE[1]), 0.66),
    "icon-background.svg": svg(None, 1, TILE),
    "icon-monochrome.svg": svg(mark("#000000", "#000000"), 0.66),
}
for name, text in files.items():
    (HERE / name).write_text(text, encoding="utf-8", newline="\n")
    print(name)
