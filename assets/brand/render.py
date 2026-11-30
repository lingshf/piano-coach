"""PNG previews via headless Edge: python assets/brand/render.py icon.svg ... (EDGE overrides the browser path)"""
import os, subprocess, sys, tempfile, pathlib
from PIL import Image
brand = pathlib.Path("assets/brand").resolve(); out = brand / "png"; out.mkdir(exist_ok=True)
edge = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")
tmp = pathlib.Path(tempfile.mkdtemp())
for name in sys.argv[1:]:
    html = tmp / (name + ".html")
    html.write_text(f'<html><body style="margin:0;background:transparent"><img src="{(brand/name).as_uri()}" width="1024" height="1024"></body></html>')
    shot = tmp / (name + ".png")
    subprocess.run([edge, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--default-background-color=00000000",
        f"--user-data-dir={tmp/'ud'}", "--window-size=1024,1024", f"--screenshot={shot}", html.as_uri()], check=True, capture_output=True)
    im = Image.open(shot).convert("RGBA").crop((0, 0, 1024, 1024))
    stem = name[:-4]
    for size in (1024, 180, 48, 16):
        im.resize((size, size), Image.LANCZOS).save(out / f"{stem}-{size}.png")
    print(name, Image.open(shot).size)
