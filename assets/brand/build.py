"""Writes the Piano Coach icon SVGs from one geometry: python assets/brand/build.py"""
from pathlib import Path

HERE = Path(__file__).parent

INK, IVORY, TEAL = "#1E1D1B", "#FBF7EF", "#4E7E7B"
BG_TOP, BG_BOTTOM = "#FBF6EC", "#E4D3BA"
DARK = {"ink": "#EDE6D8", "key": "#EDE6D8", "slot": "#1C1B19", "teal": "#7FB3AE",
        "bg_top": "#2B2926", "bg_bottom": "#171614"}

# The mark, drawn around its centre (652, 590).
S_PATH = (
    "M856 438C815 405 775 392 735 392C640 392 565 450 565 518"
    "C565 590 640 628 730 667C810 702 862 728 862 752C862 800 825 845 770 850"
    "C700 852 640 815 560 808L528 808C507 808 495 797 495 778L476 778L476 845L600 845"
    "C660 847 700 860 760 876C840 895 888 800 886 745C884 690 830 650 760 618"
    "C690 588 630 560 630 490C630 440 680 403 740 402C785 402 830 418 856 438Z"
)


def mark(ink, key_fill, slot, teal, mono=False, small=False):
    key = "none" if mono else key_fill
    if small:  # 16-32 px: heavier frame, no divider, larger note head
        return f"""<rect x="372" y="290" width="108" height="540" rx="8" fill="{key}" stroke="{ink}" stroke-width="30"/>
    <rect x="408" y="286" width="36" height="230" rx="6" fill="{slot}"/>
    <path d="{S_PATH}" fill="{ink}"/>
    <ellipse cx="906" cy="872" rx="62" ry="44" transform="rotate(-28 906 872)" fill="{teal}"/>"""
    return f"""<rect x="368" y="286" width="116" height="548" rx="8" fill="{key}" stroke="{ink}" stroke-width="22"/>
    <path d="M404 286h44v222a8 8 0 0 1-8 8h-28a8 8 0 0 1-8-8z" fill="{slot}"/>
    <rect x="422" y="516" width="8" height="318" fill="{slot}"/>
    <path d="{S_PATH}" fill="{ink}"/>
    <ellipse cx="902" cy="872" rx="48" ry="33" transform="rotate(-28 902 872)" fill="{teal}"/>"""


def svg(body, scale, bg=None):
    defs = background = ""
    if bg:
        defs = f"""<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient></defs>
  """
        background = '<rect width="1024" height="1024" fill="url(#bg)"/>\n  '
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  {defs}{background}<g transform="translate(512 512) scale({scale}) translate(-652 -590)">
    {body}
  </g>
</svg>
"""


# 0.85: full-bleed app icon. 1.12: small sizes (16-32 px). 0.72: inside Android's adaptive safe circle (66/108 of the canvas).
files = {
    "icon.svg": svg(mark(INK, IVORY, INK, TEAL), 0.85, (BG_TOP, BG_BOTTOM)),
    "icon-dark.svg": svg(mark(DARK["ink"], DARK["key"], DARK["slot"], DARK["teal"]), 0.85,
                         (DARK["bg_top"], DARK["bg_bottom"])),
    "icon-small.svg": svg(mark(INK, IVORY, INK, TEAL, small=True), 1.12, (BG_TOP, BG_BOTTOM)),
    "icon-small-dark.svg": svg(mark(DARK["ink"], DARK["key"], DARK["slot"], DARK["teal"], small=True), 1.12,
                               (DARK["bg_top"], DARK["bg_bottom"])),
    "icon-foreground.svg": svg(mark(INK, IVORY, INK, TEAL), 0.72),
    "icon-background.svg": svg("", 1, (BG_TOP, BG_BOTTOM)),
    "icon-monochrome.svg": svg(mark("#000000", None, "#000000", "#000000", mono=True), 0.72),
}
for name, text in files.items():
    (HERE / name).write_text(text, encoding="utf-8", newline="\n")
    print(name)
