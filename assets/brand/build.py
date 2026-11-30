"""Writes the Piano Coach icon SVGs from one geometry: python assets/brand/build.py"""
from pathlib import Path

HERE = Path(__file__).parent

IVORY, GOLD = "#FBF5E9", "#F0B44C"
TILE = ("#21766F", "#0E4A49")          # deep teal, top-left -> bottom-right
DARK_TILE = ("#22292A", "#0D1112")
DARK_MARK, DARK_GOLD = "#E9F2EF", "#F0B44C"

S_PATH = (
    "M856 438C815 405 775 392 735 392C640 392 565 450 565 518"
    "C565 590 640 628 730 667C810 702 862 728 862 752C862 800 825 845 770 850"
    "C700 852 640 815 560 808L544 808C515 808 484 790 484 760L460 760L460 845L600 845"
    "C660 847 700 860 760 876C840 895 888 800 886 745C884 690 830 650 760 618"
    "C690 588 630 560 630 490C630 440 680 403 740 402C785 402 830 418 856 438Z"
)
CENTRE = (660, 600)


def mark(ink, accent, small=False):
    """The key is solid ink with the black key (and, large only, the key divider) cut out."""
    if small:
        key = ("M360 300a14 14 0 0 1 14-14h124a14 14 0 0 1 14 14v565H374a14 14 0 0 1-14-14z"
               "M406 328h56v214a10 10 0 0 1-10 10h-36a10 10 0 0 1-10-10z")
        s_stroke, head = 40, '<ellipse cx="912" cy="874" rx="70" ry="50" transform="rotate(-28 912 874)"'
    else:
        key = ("M356 300a14 14 0 0 1 14-14h112a14 14 0 0 1 14 14v556H370a14 14 0 0 1-14-14z"
               "M402 312h48v196a10 10 0 0 1-10 10h-28a10 10 0 0 1-10-10z"
               "M422 518h8v310h-8z")
        s_stroke, head = 22, '<ellipse cx="906" cy="872" rx="56" ry="39" transform="rotate(-28 906 872)"'
    return (f'<path d="{key}" fill="{ink}" fill-rule="evenodd"/>\n'
            f'    <path d="{S_PATH}" fill="{ink}" stroke="{ink}" stroke-width="{s_stroke}" stroke-linejoin="round"/>\n'
            f'    {head} fill="{accent}"/>')


def svg(body, scale, tile=None, radius=0):
    defs = background = ""
    if tile:
        defs = (f'<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">'
                f'<stop offset="0" stop-color="{tile[0]}"/><stop offset="1" stop-color="{tile[1]}"/>'
                f'</linearGradient></defs>\n  ')
        background = f'<rect width="1024" height="1024" rx="{radius}" fill="url(#bg)"/>\n  '
    group = (f'<g transform="translate(512 512) scale({scale}) translate({-CENTRE[0]} {-CENTRE[1]})">\n    {body}\n  </g>\n'
             if body else "")
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">\n'
            f'  {defs}{background}{group}</svg>\n')


# Scales: 1.25 puts the mark at ~76 % of the full-bleed tile; 1.2 on the small rounded tile (heavier
# strokes); 0.70 keeps it inside Android's adaptive safe circle (66/108 of the canvas).
files = {
    "icon.svg": svg(mark(IVORY, GOLD), 1.25, TILE),
    "icon-dark.svg": svg(mark(DARK_MARK, DARK_GOLD), 1.25, DARK_TILE),
    "icon-small.svg": svg(mark(IVORY, GOLD, small=True), 1.2, TILE, radius=200),
    "icon-small-dark.svg": svg(mark(DARK_MARK, DARK_GOLD, small=True), 1.2, DARK_TILE, radius=200),
    "icon-foreground.svg": svg(mark(IVORY, GOLD), 0.70),
    "icon-background.svg": svg("", 1, TILE),
    "icon-monochrome.svg": svg(mark("#000000", "#000000"), 0.70),
}
for name, text in files.items():
    (HERE / name).write_text(text, encoding="utf-8", newline="\n")
    print(name)
