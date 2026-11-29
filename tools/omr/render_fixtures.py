"""Render OMR test images from the project's own public-domain scores (see fixtures/README.md).

Usage: pip install verovio==6.4.1 resvg-py pymupdf && python tools/omr/render_fixtures.py
Writes fixtures/omr/twinkle.png (one A4 page, 300 dpi) and fixtures/omr/twinkle-canon.pdf (two A4 pages:
Twinkle and Canon in D, so Audiveris finds two movements). Development only; the wrapper needs none of these.
"""

from pathlib import Path

import pymupdf
import resvg_py
import verovio

REPO = Path(__file__).resolve().parents[2]
SCORES = REPO / "fixtures" / "scores"
OUT = REPO / "fixtures" / "omr"
A4_PX = 2480  # 210 mm at 300 dpi
OPTIONS = {
    "pageWidth": 2100,
    "pageHeight": 2970,
    "scale": 50,
    "header": "none",
    "footer": "none",
    "breaks": "auto",
    "svgViewBox": True,
}


def render(name: str) -> bytes:
    toolkit = verovio.toolkit()
    toolkit.setOptions(OPTIONS)
    if not toolkit.loadData((SCORES / f"{name}.musicxml").read_text(encoding="utf-8")):
        raise RuntimeError(f"Verovio could not load {name}")
    if toolkit.getPageCount() != 1:
        raise RuntimeError(f"{name} should fit on one page")
    svg = toolkit.renderToSVG(1)
    return bytes(
        resvg_py.svg_to_bytes(svg_string=svg, background="#ffffff", width=A4_PX)
    )


def main() -> None:
    OUT.mkdir(exist_ok=True)
    pages = {name: render(name) for name in ("twinkle", "canon-in-d")}
    (OUT / "twinkle.png").write_bytes(pages["twinkle"])
    pdf = pymupdf.open()
    for png in pages.values():
        page = pdf.new_page(width=595, height=842)  # A4 in points
        page.insert_image(page.rect, stream=png)
    pdf.save(OUT / "twinkle-canon.pdf", garbage=4, deflate=True)
    print("wrote", ", ".join(sorted(p.name for p in OUT.iterdir())))


if __name__ == "__main__":
    main()
