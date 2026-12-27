#!/usr/bin/env python3
"""App Clip card header image (1800x1200, no transparency) in the V3 icon's look.

    python3 tools/make_appclip_header.py "Fuel Log/AppIcon.icon" <out.png>

Redraws the V3 icon's scene (striped sun, pump, road with neon edges) across a
3:2 canvas, using the same geometry and colours as tools/make_icon_v3.py and
the pump layer from the icon file, so the card matches the Home Screen icon.
"""
import os, sys
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_icon_v3 as v3

W, H, SS = 1800, 1200, 3            # output size, supersampling
SCALE = H / v3.SIZE                 # the icon's square fills the height
OX = (W - v3.SIZE * SCALE) / 2      # and sits in the middle

def rgb(h): return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

def vgrad(size, top, bottom, y0, y1):
    """Vertical gradient image: `top` at y0, `bottom` at y1 (canvas pixels)."""
    w, h = size
    col = Image.new("RGB", (1, h)); px = col.load()
    for y in range(h):
        t = min(1.0, max(0.0, (y - y0) / max(1, y1 - y0)))
        px[0, y] = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom))
    return col.resize((w, h))

def pt(x, y): return ((OX + x * SCALE) * SS, y * SCALE * SS)

def mask(polys):
    m = Image.new("L", (W * SS, H * SS), 0); d = ImageDraw.Draw(m)
    for p in polys: d.polygon([pt(x, y) for x, y in p], fill=255)
    return m

def main():
    icon, out = sys.argv[1], sys.argv[2]
    size = (W * SS, H * SS); hz = v3.HORIZON * SCALE * SS
    img = vgrad(size, rgb("2C1147"), rgb("0B0622"), 0, size[1])                      # sky
    # Sun: solid cap, then bands between stripes, as in the icon.
    stripes, y, gap = [], v3.SUN_C[1] + 111.0, 6.0
    while y < v3.HORIZON: stripes.append((y, y + gap)); y += 26; gap += 0.6
    bands, top = [], v3.SUN_C[1] - v3.SUN_R
    for s0, s1 in stripes: bands.append(v3.sun_band(top, s0)); top = s1
    if top < v3.HORIZON: bands.append(v3.sun_band(top, v3.HORIZON))
    sun_top = (v3.SUN_C[1] - v3.SUN_R) * SCALE * SS
    img.paste(vgrad(size, rgb("F7C843"), rgb("E5602B"), sun_top, hz), (0, 0), mask(bands))
    # Ground across the whole width, then the road and its lines.
    ground = Image.new("L", size, 0); ImageDraw.Draw(ground).rectangle([0, hz, size[0], size[1]], fill=255)
    img.paste(vgrad(size, rgb("100A2D"), rgb("16143A"), hz, size[1]), (0, 0), ground)
    (c0, _, _, _), (c1, _, _, _) = v3.lane(v3.HORIZON), v3.lane(v3.SIZE)
    road = [(512 - c0, v3.HORIZON), (512 + c0, v3.HORIZON), (512 + c1, v3.SIZE), (512 - c1, v3.SIZE)]
    img.paste(vgrad(size, rgb("43203C"), rgb("96443F"), hz, size[1]), (0, 0), mask([road]))
    img.paste(rgb("A64FC8"), (0, 0), mask([v3.strip(-1, "purple"), v3.strip(1, "purple")]))
    img.paste(rgb("6FF2FC"), (0, 0), mask([v3.strip(-1, "cyan"), v3.strip(1, "cyan")]))
    dashes = []
    for y0, y1 in ((672, 738), (756, 834), (852, 934), (958, v3.SIZE)):
        w0 = 12 + 12 * (y0 - v3.HORIZON) / (v3.SIZE - v3.HORIZON); w1 = 12 + 12 * (y1 - v3.HORIZON) / (v3.SIZE - v3.HORIZON)
        dashes.append([(512 - w0 / 2, y0), (512 + w0 / 2, y0), (512 + w1 / 2, y1), (512 - w1 / 2, y1)])
    img.paste(rgb("EBCB46"), (0, 0), mask(dashes))
    # The pump layer, exactly where the icon has it.
    pump = Image.open(os.path.join(icon, "Assets", "0-pump.png")).convert("RGBA")
    side = round(v3.SIZE * SCALE * SS)
    pump = pump.resize((side, side), Image.LANCZOS)
    img.paste(pump, (round(OX * SS), 0), pump)
    img.resize((W, H), Image.LANCZOS).save(out, optimize=True)

if __name__ == "__main__":
    main()
