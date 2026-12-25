#!/usr/bin/env python3
"""Builds the V3 app icon as an Icon Composer document (Liquid Glass layers).

    python3 tools/make_icon_v3.py docs/icon-v3/pump-source.png "Fuel Log/AppIcon.icon"

The pump is lifted from the given 1024 px artwork (a near-black pump on the
orange sun); everything else (sky, sun with stripes, ground, road and its neon
lines) is redrawn as vector layers after the V2 icon's background, so the
system can light each one as glass.
"""
import json, math, os, shutil, sys
from PIL import Image, ImageChops, ImageDraw

SIZE = 1024
SUN_C, SUN_R = (512, 385), 324     # V2's sun, lowered so the horizon cuts a chord wide enough for the pump
PUMP_SCALE = 0.95
HORIZON = 661

def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">{body}</svg>\n'

def poly(points, fill="#fff"):
    d = "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in points) + "Z"
    return f'<path fill="{fill}" d="{d}"/>'

def sun_band(y0, y1):
    """The slice of the sun's disc between two heights, as a polygon."""
    cx, cy = SUN_C
    def half(y):
        return math.sqrt(max(0.0, SUN_R ** 2 - (y - cy) ** 2))
    steps = max(2, int((y1 - y0) / 2))
    ys = [y0 + (y1 - y0) * i / steps for i in range(steps + 1)]
    return [(cx + half(y), y) for y in ys] + [(cx - half(y), y) for y in reversed(ys)]

def sun_svg():
    # Solid above the first stripe, then bands between stripes that thicken
    # toward the horizon. Nothing below the horizon: the ground covers it.
    stripes, y, gap = [], SUN_C[1] + 111.0, 6.0
    while y < HORIZON:
        stripes.append((y, y + gap)); y += 26; gap += 0.6
    parts, top = [], SUN_C[1] - SUN_R
    for s0, s1 in stripes:
        parts.append(poly(sun_band(top, s0))); top = s1
    if top < HORIZON: parts.append(poly(sun_band(top, HORIZON)))
    return svg("".join(parts))

def lane(y):
    """Half-widths at height y: road edge (cyan centre), cyan thickness, purple centre, purple thickness."""
    t = (y - HORIZON) / (SIZE - HORIZON)
    return 102 + 283 * t, 20 + 30 * t, 122 + 378 * t, 7 + 10 * t

def strip(side, which):
    """One neon line down a road edge. side: -1 left, +1 right."""
    pts_out, pts_in = [], []
    for y in (HORIZON, SIZE):
        c, ct, p, pt = lane(y)
        centre, thick = (c, ct) if which == "cyan" else (p, pt)
        pts_out.append((512 + side * (centre + thick / 2), y))
        pts_in.append((512 + side * (centre - thick / 2), y))
    return pts_out + pts_in[::-1]

def road_svg():
    (c0, t0, _, _), (c1, t1, _, _) = lane(HORIZON), lane(SIZE)
    return svg(poly([(512 - c0, HORIZON), (512 + c0, HORIZON), (512 + c1, SIZE), (512 - c1, SIZE)]))

def dashes_svg():
    parts = []
    for y0, y1 in ((672, 738), (756, 834), (852, 934), (958, SIZE)):
        w0 = 12 + 12 * (y0 - HORIZON) / (SIZE - HORIZON); w1 = 12 + 12 * (y1 - HORIZON) / (SIZE - HORIZON)
        parts.append(poly([(512 - w0 / 2, y0), (512 + w0 / 2, y0), (512 + w1 / 2, y1), (512 - w1 / 2, y1)], "#EBCB46"))
    return svg("".join(parts))

def pump_png(source, out):
    """Cuts the pump out of the source artwork and stands it on the road's start."""
    art = Image.open(source).convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
    # Soft alpha from darkness: the pump is #0D0019, the sun behind it bright orange.
    grey = art.convert("L")
    alpha = grey.point(lambda v: 255 if v < 40 else 0 if v > 120 else int(255 * (120 - v) / 80))
    # Keep only the piece connected to the pump's body, and nothing outside the sun
    # (the sky and ground are as dark as the pump).
    hard = grey.point(lambda v: 255 if v < 80 else 0).convert("L")
    keep = Image.new("L", (SIZE, SIZE), 0)
    d = ImageDraw.Draw(keep); d.rectangle([360, 150, 740, 560], fill=255)   # the pump's box in the source
    hard = ImageChops.multiply(hard, keep)
    seed = (500, 440)
    ImageDraw.floodfill(hard, seed, 128)
    body = hard.point(lambda v: 255 if v == 128 else 0)
    from PIL import ImageFilter
    body = body.filter(ImageFilter.MaxFilter(5))                             # room for the soft edge
    alpha = ImageChops.multiply(alpha, body)
    box = alpha.getbbox()
    pump = Image.new("RGBA", (SIZE, SIZE), (13, 0, 25, 0)); pump.putalpha(alpha)
    pump = pump.crop(box)
    # Body centre: the widest dark run a little below the window.
    row_y = 440 - box[1]; row = [pump.getpixel((x, row_y))[3] for x in range(pump.width)]
    xs = [x for x, a in enumerate(row) if a > 128]
    run_end = next(x for x in range(xs[0], pump.width) if row[x] <= 128)
    body_centre = (xs[0] + run_end) / 2
    # The source has thin horizon lines running through the pump's foot: keep
    # only the rows down to the foot's underside, and at the foot's height only
    # the foot itself.
    foot_bottom, foot_top = 659 - 280, 627 - 280          # in the cropped pump
    clear = (13, 0, 25, 0)
    trim = ImageDraw.Draw(pump)
    trim.rectangle([0, foot_bottom, pump.width, pump.height], fill=clear)
    trim.rectangle([0, foot_top, body_centre - 141, pump.height], fill=clear)
    trim.rectangle([body_centre + 141, foot_top, pump.width, pump.height], fill=clear)
    pump = pump.crop((0, 0, pump.width, foot_bottom))
    size = (round(pump.width * PUMP_SCALE), round(pump.height * PUMP_SCALE))
    pump = pump.resize(size, Image.LANCZOS)
    # Body centred on the road, foot sunk a few points into it so no ground shows between.
    canvas = Image.new("RGBA", (SIZE, SIZE), clear)
    canvas.alpha_composite(pump, (round(512 - body_centre * PUMP_SCALE), HORIZON + 5 - pump.height))
    # Every pump pixel above the horizon has to sit inside the sun.
    alpha_px, worst = canvas.split()[3].load(), 0.0
    for y in range(0, HORIZON):
        for x in range(SIZE):
            if alpha_px[x, y] > 40:
                worst = max(worst, math.hypot(x - SUN_C[0], y - SUN_C[1]))
    print("pump reach from sun centre: %.0f of %d" % (worst, SUN_R))
    canvas.save(out)
    return box

def gradient(top, bottom):
    return {"linear-gradient": [top, bottom], "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}

def srgb(hex_, a=1.0):
    return "srgb:%.5f,%.5f,%.5f,%.5f" % (int(hex_[0:2], 16) / 255, int(hex_[2:4], 16) / 255, int(hex_[4:6], 16) / 255, a)

def main():
    source, out = sys.argv[1], sys.argv[2]
    if os.path.exists(out): shutil.rmtree(out)
    assets = os.path.join(out, "Assets"); os.makedirs(assets)
    files = {
        "4-sun.svg": sun_svg(),
        "3-ground.svg": svg(f'<rect x="0" y="{HORIZON}" width="{SIZE}" height="{SIZE - HORIZON}" fill="#fff"/>'),
        "2-road.svg": road_svg(),
        "1-purple.svg": svg(poly(strip(-1, "purple"), "#A64FC8") + poly(strip(1, "purple"), "#A64FC8")),
        "1-cyan.svg": svg(poly(strip(-1, "cyan"), "#6FF2FC") + poly(strip(1, "cyan"), "#6FF2FC")),
        "1-dashes.svg": dashes_svg(),
    }
    for name, text in files.items():
        with open(os.path.join(assets, name), "w") as f: f.write(text)
    print("pump box in source:", pump_png(source, os.path.join(assets, "0-pump.png")))
    # The in-app road scene draws the same pump (WhatsNewScene.drawPump), which
    # hard-codes this crop's size and the cabinet's offset: update both if they change.
    layer = Image.open(os.path.join(assets, "0-pump.png")); box = layer.getbbox()
    scene = os.path.join(os.path.dirname(os.path.abspath(out)), "Assets.xcassets", "ScenePump.imageset", "pump.png")
    if os.path.isdir(os.path.dirname(scene)):
        layer.crop(box).save(scene)
        print("scene pump: %dx%d, cabinet centre %d px from the left" % (box[2] - box[0], box[3] - box[1], 512 - box[0]))

    off = {"shadow": {"kind": "none", "opacity": 0}, "translucency": {"enabled": False, "value": 0}}
    doc = {
        "fill-specializations": [{"value": gradient(srgb("2C1147"), srgb("0B0622"))},
                                 {"appearance": "dark", "value": gradient(srgb("200B36"), srgb("07041A"))}],
        "groups": [   # front to back
            {"layers": [{"image-name": "0-pump.png", "name": "Pump", "glass": True}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": False, "value": 0},
             "specular": True, "lighting": "individual"},
            {"layers": [{"image-name": "1-dashes.svg", "name": "Lane dashes", "glass": True},
                        {"image-name": "1-cyan.svg", "name": "Cyan lines", "glass": True},
                        {"image-name": "1-purple.svg", "name": "Purple lines", "glass": True}],
             **off, "specular": True, "lighting": "individual"},
            {"layers": [{"image-name": "2-road.svg", "name": "Road", "glass": False,
                         "fill-specializations": [{"value": gradient(srgb("43203C"), srgb("96443F"))}]},
                        {"image-name": "3-ground.svg", "name": "Ground", "glass": False,
                         "fill-specializations": [{"value": gradient(srgb("100A2D"), srgb("16143A"))}]}],
             **off, "specular": False, "lighting": "individual"},
            {"layers": [{"image-name": "4-sun.svg", "name": "Sun", "glass": True,
                         "fill-specializations": [{"value": gradient(srgb("F7C843"), srgb("E5602B"))}]}],
             **off, "specular": True, "lighting": "individual"},
        ],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    with open(os.path.join(out, "icon.json"), "w") as f: json.dump(doc, f, indent=2)

if __name__ == "__main__":
    main()
