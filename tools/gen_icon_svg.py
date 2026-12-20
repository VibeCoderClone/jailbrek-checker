#!/usr/bin/env python3
"""Render tools/icon.svg -> App/Assets.xcassets/AppIcon.appiconset/appicon1024.png

Tries, in order: cairosvg, rsvg-convert, macOS Quick Look (qlmanage).
The result is flattened to opaque RGB (iOS app icons must not have alpha).
"""
import os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SVG = os.path.join(HERE, "icon.svg")
OUT = os.path.join(os.path.dirname(HERE), "App", "Assets.xcassets",
                   "AppIcon.appiconset", "appicon1024.png")
tmp = os.path.join(tempfile.mkdtemp(), "icon.png")

def via_cairosvg():
    import cairosvg
    cairosvg.svg2png(url=SVG, write_to=tmp, output_width=1024, output_height=1024)

def via_rsvg():
    if not shutil.which("rsvg-convert"):
        raise RuntimeError("rsvg-convert not installed")
    subprocess.run(["rsvg-convert", "-w", "1024", "-h", "1024", "-o", tmp, SVG], check=True)

def via_quicklook():
    if not shutil.which("qlmanage"):
        raise RuntimeError("qlmanage not available")
    d = tempfile.mkdtemp()
    subprocess.run(["qlmanage", "-t", "-s", "1024", "-o", d, SVG],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shutil.copy(os.path.join(d, "icon.svg.png"), tmp)

for fn in (via_cairosvg, via_rsvg, via_quicklook):
    try:
        fn()
        print("rendered with", fn.__name__)
        break
    except Exception as e:
        print(f"{fn.__name__}: skipped ({e.__class__.__name__}: {e})")
else:
    sys.exit("No SVG renderer worked. Try: brew install librsvg   (then re-run)")

from PIL import Image
im = Image.open(tmp)
if im.mode != "RGB":
    bg = Image.new("RGB", im.size, (4, 6, 11))
    bg.paste(im, mask=im.split()[-1] if im.mode in ("RGBA", "LA") else None)
    im = bg
im = im.resize((1024, 1024), Image.LANCZOS) if im.size != (1024, 1024) else im
im.save(OUT, "PNG")
print("wrote", OUT, im.size, im.mode)
