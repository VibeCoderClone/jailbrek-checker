#!/usr/bin/env python3
"""Generate the Jailbreak Checker app icon (1024x1024).

Design mirrors the reference page's .appicon block: dark vertical
gradient (#1b202b -> #0c0f16), 1px inner border (white 14%), and a
magnifier glyph in #e9edf5 with a soft glow. iOS masks the corners
automatically, so the artwork is full-bleed.
"""
from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
TOP = (0x1B, 0x20, 0x2B)
BOTTOM = (0x0C, 0x0F, 0x16)
GLYPH = (0xE9, 0xED, 0xF5)

img = Image.new("RGB", (SIZE, SIZE))
d = ImageDraw.Draw(img)

# Vertical gradient
for y in range(SIZE):
    t = y / (SIZE - 1)
    r = int(TOP[0] + (BOTTOM[0] - TOP[0]) * t)
    g = int(TOP[1] + (BOTTOM[1] - TOP[1]) * t)
    b = int(TOP[2] + (BOTTOM[2] - TOP[2]) * t)
    d.line([(0, y), (SIZE, y)], fill=(r, g, b))

# Soft center highlight (subtle radial lift)
glow = Image.new("L", (SIZE, SIZE), 0)
gd = ImageDraw.Draw(glow)
gd.ellipse([SIZE * 0.25, SIZE * 0.18, SIZE * 0.75, SIZE * 0.68], fill=26)
glow = glow.filter(ImageFilter.GaussianBlur(120))
img = Image.composite(
    Image.new("RGB", (SIZE, SIZE), (46, 54, 72)), img, glow)

d = ImageDraw.Draw(img)

# Magnifier glyph: circle + handle, stroke ~2.2% of canvas (22px @1024)
stroke = 46
cx, cy, r = 470, 440, 210
circle_bbox = [cx - r, cy - r, cx + r, cy + r]
d.ellipse(circle_bbox, outline=GLYPH, width=stroke)
# Handle: thick rounded line from lower-right of the circle outward
hx1, hy1 = cx + int(r * 0.72), cy + int(r * 0.72)
hx2, hy2 = hx1 + 150, hy1 + 150
d.line([(hx1, hy1), (hx2, hy2)], fill=GLYPH, width=int(stroke * 1.12))
# Round the handle end
end_r = int(stroke * 1.12 / 2)
d.ellipse([hx2 - end_r, hy2 - end_r, hx2 + end_r, hy2 + end_r], fill=GLYPH)

# Inner border like the reference (rgba(255,255,255,.14))
border_alpha = 36  # ~14% of 255
overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
od = ImageDraw.Draw(overlay)
od.rounded_rectangle([1, 1, SIZE - 2, SIZE - 2], radius=180,
                     outline=(255, 255, 255, border_alpha), width=3)
img = Image.alpha_composite(img.convert("RGBA"), overlay).convert("RGB")

out = "/home/z/my-project/download/JailbreakChecker/App/Assets.xcassets/AppIcon.appiconset/appicon1024.png"
img.save(out, "PNG")
print("icon written:", out, img.size)
