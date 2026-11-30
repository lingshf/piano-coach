"""Builds the Windows app icon from the brand PNGs (assets/brand/README.md): 16/24/32 from icon-small, 48/256 from icon.

Run from the repository root after assets/brand/render.py: python apps/windows/tools/make-icon.py
"""
import pathlib
from PIL import Image

png = pathlib.Path("assets/brand/png")
small = Image.open(png / "icon-small-1024.png").convert("RGBA")
large = Image.open(png / "icon-1024.png").convert("RGBA")
images = [small.resize((s, s), Image.LANCZOS) for s in (16, 24, 32)] + [large.resize((s, s), Image.LANCZOS) for s in (48, 256)]
out = pathlib.Path("apps/windows/src/PianoCoach.App/Assets/PianoCoach.ico")
images[-1].save(out, format="ICO", sizes=[im.size for im in images], append_images=images[:-1])
print(out, [im.size for im in images])
title = pathlib.Path("apps/windows/src/PianoCoach.App/Assets/TitleIcon.png")
small.resize((32, 32), Image.LANCZOS).save(title)
print(title)
