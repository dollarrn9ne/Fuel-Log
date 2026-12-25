#!/usr/bin/env python3
"""Builds the flat alternate app icons: four designs in five colours.

    python3 tools/make_flat_icons.py "Fuel Log/Assets.xcassets"

Writes, for each design and colour, `AppIcon-<Design>-<Colour>.appiconset`
(light, dark and tinted artwork) and `AppIconPreview-<Design>-<Colour>.imageset`
(360 px light + dark, for the picker). The picker finds them by name; see
AppIconPicker.swift. Needs Pillow.

Designs
  Counter  a pump's price display, $03.16, the last wheel rolling 6 to 7
  Meter    the same display with four bigger wheels and the $ on a tab
  Receipt  a receipt: the V3 sun and pump, two lines, a tear line, a total bar
  Price    a receipt with the total printed big
"""
import json, os, sys
from PIL import Image, ImageDraw, ImageChops, ImageFilter, ImageFont

S = 1024; K = 3; N = S * K          # drawn at 3x and scaled down for clean edges
HERE = os.path.dirname(os.path.abspath(__file__))

def hx(h): return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))
def mask(): return Image.new("L", (N, N), 0)
def D(m): return ImageDraw.Draw(m)
def k(*v): return [x * K for x in v]
def rrect(m, x0, y0, x1, y1, r, fill=255): D(m).rounded_rectangle(k(x0, y0, x1, y1), radius=r * K, fill=fill)
def clipto(m, c): return ImageChops.multiply(m, c)

def font(size):
    f = ImageFont.truetype("/System/Library/Fonts/SFNSRounded.ttf", size * K); f.set_variation_by_name("Heavy"); return f

def digit(m, ch, cx, cy, size):
    f = font(size); bb = D(m).textbbox((0, 0), ch, font=f)
    D(m).text((cx * K - (bb[0] + bb[2]) / 2, cy * K - (bb[1] + bb[3]) / 2), ch, fill=255, font=f)

def flat(bg, layers):
    """Solid colours, back to front. No glass, no shadows."""
    im = Image.new("RGB", (S, S), hx(bg))
    for m, c in layers:
        im.paste(Image.new("RGB", (S, S), hx(c)), (0, 0), m.resize((S, S), Image.LANCZOS))
    return im

def lum(h):
    f = lambda v: v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = [f(v / 255) for v in hx(h)]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def contrast(a, b): x, y = sorted((lum(a), lum(b))); return (y + 0.05) / (x + 0.05)

def counter(p):
    house = mask(); rrect(house, 48, 290, 976, 734, 80); xs = [226, 388, 584, 746]; w = 150
    wheels = mask(); dg = mask(); cur = mask(); last = mask(); roll = mask()
    digit(cur, "$", 146, 512, 205); D(cur).ellipse(k(561 - 16, 640 - 16, 561 + 16, 640 + 16), fill=255)   # decimal point between the wheels
    for i, x in enumerate(xs): rrect(last if i == 3 else wheels, x, 344, x + w, 680, 30)
    for i, ch in enumerate("031"): digit(dg, ch, xs[i] + w / 2, 512, 216)
    digit(roll, "6", xs[3] + w / 2, 512 - 100, 216); digit(roll, "7", xs[3] + w / 2, 512 + 150, 216)
    return flat(p["bg"], [(house, p["card"]), (wheels, p["ink"]), (last, p["ink"]), (cur, p["ink"]), (dg, p["card"]), (clipto(roll, last), p["accent"])])

def meter(p):
    house = mask(); rrect(house, 70, 318, 954, 778, 84); rrect(house, 70, 214, 250, 400, 52)
    D(house).rectangle(k(70, 266, 160, 410), fill=255)      # one straight left edge from the tab down into the housing
    xs = [112, 304, 548, 740]; w = 176; wheels = mask(); last = mask(); dg = mask(); cur = mask(); roll = mask()
    digit(cur, "$", 160, 274, 104); D(cur).ellipse(k(514 - 18, 700 - 18, 514 + 18, 700 + 18), fill=255)
    for i, x in enumerate(xs): rrect(last if i == 3 else wheels, x, 366, x + w, 730, 34)
    for i, ch in enumerate("031"): digit(dg, ch, xs[i] + w / 2, 548, 250)
    digit(roll, "6", xs[3] + w / 2, 548 - 112, 250); digit(roll, "7", xs[3] + w / 2, 548 + 166, 250)
    return flat(p["bg"], [(house, p["card"]), (wheels, p["ink"]), (last, p["ink"]), (cur, p["ink"]), (dg, p["card"]), (clipto(roll, last), p["accent"])])

def paper(x0, y0, x1, y1):
    t = mask(); rrect(t, x0, y0, x1, y1 - 60, 40); D(t).rectangle(k(x0, y1 - 200, x1, y1 - 50), fill=255); w = (x1 - x0) / 10
    for i in range(10): D(t).polygon([tuple(k(x0 + i * w, y1 - 52)), tuple(k(x0 + (i + 1) * w, y1 - 52)), tuple(k(x0 + (i + .5) * w, y1))], fill=255)
    return t

def receipt(p, price=False):
    t = paper(272, 150, 752, 860); cy, R = 372, 168; horizon = cy + 104
    disc = mask(); D(disc).ellipse(k(512 - R, cy - R, 512 + R, cy + R), fill=255); D(disc).rectangle(k(0, horizon, S, S), fill=0)
    sun = disc.copy()
    for y, h in ((cy + 18, 9), (cy + 46, 12), (cy + 76, 15)): D(sun).rectangle(k(0, y, S, y + h), fill=0)
    # The V3 pump, its cabinet on the sun's centre line and its foot on the horizon.
    sc = 212 / PUMP.height; pm = PUMP.resize((round(PUMP.width * sc * K), round(PUMP.height * sc * K)), Image.LANCZOS)
    pump = mask(); pump.paste(pm, (round(512 * K - 136 / 351 * pm.width), round(horizon * K - pm.height)))
    ink = mask(); acc = mask()
    if price:
        for x in range(352, 672, 36): rrect(ink, x, 560, x + 20, 568, 4)
        digit(ink, "$3.16", 512, 690, 150)
    else:
        for y, xe in ((566, 672), (628, 600)): rrect(ink, 352, y, xe, y + 30, 15)
        for x in range(352, 672, 36): rrect(ink, x, 692, x + 20, 700, 4)
        rrect(acc, 352, 730, 672, 778, 24)
    on = max((p["ink"], p["card"]), key=lambda c: contrast(c, p["accent"]))
    layers = [(t, p["card"]), (sun, p["accent"])]
    if on == p["card"]:      # pump and stripes share a colour: keep a rim of sun around the pump
        layers.append((ImageChops.multiply(pump.filter(ImageFilter.MaxFilter(8 * K + 1)), disc), p["accent"]))
    return flat(p["bg"], layers + [(pump, on), (ink, p["ink"]), (acc, p["accent"])])

DESIGNS = (("Counter", counter), ("Meter", meter), ("Receipt", receipt), ("Price", lambda p: receipt(p, price=True)))

LIGHT = {
    "Forest": dict(bg="0F4D3A", card="F6EFDD", ink="0C2A21", accent="FF8A1F"),
    "Blue":   dict(bg="1F5BFF", card="FFFFFF", ink="0B1E4A", accent="FFD23F"),
    "Mono":   dict(bg="121216", card="F4F4F0", ink="121216", accent="FF4B2B"),
    "Yellow": dict(bg="FFCB1F", card="17171B", ink="FFCB1F", accent="FFFFFF"),
    "Teal":   dict(bg="0E7C86", card="F2FBFA", ink="06343A", accent="FF7A59"),
}
# Dark: the same artwork on a deep version of its background.
DARK = {
    "Forest": dict(LIGHT["Forest"], bg="061F17"),
    "Blue":   dict(LIGHT["Blue"], bg="0A1D52"),
    "Mono":   dict(LIGHT["Mono"], bg="000000"),
    "Yellow": dict(LIGHT["Yellow"], bg="0C0C0E", card="2A2A30"),
    "Teal":   dict(LIGHT["Teal"], bg="052D31"),
}
# Tinted: one greyscale per design; iOS adds the colour.
TINTED = dict(bg="1C1C1E", card="E8E8E8", ink="1C1C1E", accent="9C9C9C")

def appearance(value): return [{"appearance": "luminosity", "value": value}]

def write_json(path, images):
    with open(path, "w") as f: json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2); f.write("\n")

def main(catalog):
    global PUMP
    PUMP = Image.open(os.path.join(catalog, "ScenePump.imageset", "pump.png")).split()[3]
    for design, draw in DESIGNS:
        tinted = draw(TINTED)
        for colour in LIGHT:
            light, dark = draw(LIGHT[colour]), draw(DARK[colour])
            icon = os.path.join(catalog, f"AppIcon-{design}-{colour}.appiconset"); os.makedirs(icon, exist_ok=True)
            light.save(os.path.join(icon, "light.png")); dark.save(os.path.join(icon, "dark.png")); tinted.save(os.path.join(icon, "tinted.png"))
            base = {"idiom": "universal", "platform": "ios", "size": "1024x1024"}
            write_json(os.path.join(icon, "Contents.json"), [
                dict(base, filename="light.png"),
                dict(base, filename="dark.png", appearances=appearance("dark")),
                dict(base, filename="tinted.png", appearances=appearance("tinted")),
            ])
            preview = os.path.join(catalog, f"AppIconPreview-{design}-{colour}.imageset"); os.makedirs(preview, exist_ok=True)
            light.resize((360, 360), Image.LANCZOS).save(os.path.join(preview, "light.png"))
            dark.resize((360, 360), Image.LANCZOS).save(os.path.join(preview, "dark.png"))
            images = [{"filename": "light.png", "idiom": "universal", "scale": "1x"},
                      {"filename": "dark.png", "idiom": "universal", "scale": "1x", "appearances": appearance("dark")}]
            for scale in ("2x", "3x"):
                images += [{"idiom": "universal", "scale": scale}, {"idiom": "universal", "scale": scale, "appearances": appearance("dark")}]
            write_json(os.path.join(preview, "Contents.json"), images)
            print(f"{design}-{colour}")

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "Fuel Log", "Assets.xcassets"))
