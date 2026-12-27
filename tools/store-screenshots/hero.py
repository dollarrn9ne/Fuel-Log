#!/usr/bin/env python3
"""Product page header (3840x1646) and search results (3840x2560) art.

A soft pastel gradient with the unfolded Duo dashboard in the middle, kept
inside Apple's art safe area, and iPhone screens fanned out on both sides as
decoration that may be cropped on smaller displays. The app icon and the
name Fuel Log (the brand, not localized) sit in the safe area.

Usage: python3 hero.py <duo_raw_dir> <iphone_raw_dir> <app_icon_1024.png> <out_dir>
The icon is docs/icon-v3/previews/V3-Default.png (the primary icon as Icon
Composer renders it); a square icon without alpha is rounded here instead.
Needs duo_raw_dir/04_open_map.png and iphone_raw_dir/{01_map,02_log,03_trends,05_budget}.png.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter

def gradient(W, H, a, b, c):
    """Diagonal three-stop gradient a -> b -> c."""
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        for x in range(0, W, 4):
            t = (x / W) * 0.65 + (y / H) * 0.35
            if t < 0.5:
                u = t / 0.5; p, q = a, b
            else:
                u = (t - 0.5) / 0.5; p, q = b, c
            col = tuple(int(p[i] + (q[i] - p[i]) * u) for i in range(3))
            for dx in range(4):
                if x + dx < W:
                    px[x + dx, y] = col
    return img

def rounded(shot, w, radius_frac):
    h = int(shot.height * w / shot.width)
    s = shot.resize((w, h), Image.LANCZOS)
    r = int(min(w, h) * radius_frac)
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    return s, m, r

def place(bg, shot, cx, cy, w, radius_frac=0.075, shadow=0.5):
    s, m, r = rounded(shot, w, radius_frac)
    x, y = int(cx - s.width / 2), int(cy - s.height / 2)
    unit = min(s.width, s.height)
    sh = Image.new("L", bg.size, 0)
    off = int(unit * 0.025)
    ImageDraw.Draw(sh).rounded_rectangle([x, y + off, x + s.width, y + s.height + off], radius=r, fill=int(90 * shadow))
    sh = sh.filter(ImageFilter.GaussianBlur(max(8, int(unit * 0.05))))
    bg.paste((50, 60, 90), (0, 0), sh)
    border = Image.new("RGB", (s.width + 6, s.height + 6), (255, 255, 255))
    bm = Image.new("L", border.size, 0)
    ImageDraw.Draw(bm).rounded_rectangle([0, 0, border.width - 1, border.height - 1], radius=r + 3, fill=255)
    bg.paste(border, (x - 3, y - 3), bm)
    bg.paste(s, (x, y), m)

FONT = "/System/Library/Fonts/SFNS.ttf"

def brand(bg, icon, cx, cy, size):
    """App icon (rounded like on the Home Screen, soft shadow) with the name under it."""
    from PIL import ImageFont
    ic = icon.resize((size, size), Image.LANCZOS)
    r = int(size * 0.2237)  # iOS icon corner ratio
    if ic.getchannel("A").getextrema()[0] < 255:
        # An Icon Composer render (V3) already has the Home Screen shape.
        m = ic.getchannel("A")
    else:
        m = Image.new("L", (size, size), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=r, fill=255)
    ic = ic.convert("RGB")
    f = ImageFont.truetype(FONT, int(size * 0.34)); f.set_variation_by_name("Bold")
    d = ImageDraw.Draw(bg)
    name = "Fuel Log"
    tw = d.textlength(name, font=f)
    gap = int(size * 0.16)
    asc, desc = f.getmetrics()
    block_h = size + gap + asc
    x, y = int(cx - size / 2), int(cy - block_h / 2)
    sh = Image.new("L", bg.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle([x, y + size * 0.04, x + size, y + size * 1.04], radius=r, fill=80)
    sh = sh.filter(ImageFilter.GaussianBlur(int(size * 0.07)))
    bg.paste((50, 60, 90), (0, 0), sh)
    bg.paste(ic, (x, y), m)
    d.text((cx - tw / 2, y + size + gap), name, font=f, fill=(22, 24, 29))

def compose(W, H, safe, duo, phones, icon, grow=1.0, rtl=False):
    bg = gradient(W, H, (226, 236, 255), (236, 246, 250), (240, 232, 255))
    sx, sy, sw, shh = safe
    cx, cy = sx + sw / 2, sy + shh / 2
    # Safe area split: app icon + name on the left, the unfolded Duo
    # dashboard on the right. In the thin header band the Duo may overflow
    # top and bottom (grow); its top stays aligned with the safe area so the
    # stats row is inside.
    brand_w = sw * 0.34
    duo_w = int(min((sw - brand_w) * 0.96, shh * 0.97 * grow * duo.width / duo.height))
    duo_h = duo_w * duo.height / duo.width
    # Phones: fanned outward, outside the safe area (decoration).
    ph_h = max(duo_h, shh) * 1.12
    ph_w = int(ph_h * phones[0].width / phones[0].height)
    gap = ph_w * 0.18
    inner = sw / 2 + gap * 0.6 + ph_w / 2
    outer = inner + ph_w + gap
    place(bg, phones[0], cx - outer, cy + ph_h * 0.06, ph_w, 0.12, 0.35)
    place(bg, phones[3], cx + outer, cy + ph_h * 0.06, ph_w, 0.12, 0.35)
    place(bg, phones[1], cx - inner, cy + ph_h * 0.02, ph_w, 0.12, 0.45)
    place(bg, phones[2], cx + inner, cy + ph_h * 0.02, ph_w, 0.12, 0.45)
    # Right-to-left (Arabic): brand on the right, Duo on the left.
    duo_cx = sx + duo_w / 2 if rtl else sx + sw - duo_w / 2
    duo_cy = cy if duo_h <= shh else sy - shh * 0.03 + duo_h / 2
    place(bg, duo, duo_cx, duo_cy, duo_w, 0.05, 0.7)
    icon_size = int(min(brand_w * 0.62, shh * 0.52))
    brand_cx = sx + sw - (sw - duo_w) / 2 if rtl else sx + (sw - duo_w) / 2
    brand(bg, icon, brand_cx, cy, icon_size)
    return bg

def main():
    duo_dir, ip_dir, icon_path, out = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    duo = Image.open(os.path.join(duo_dir, "04_open_map.png")).convert("RGB")
    icon = Image.open(icon_path).convert("RGBA")
    phones = [Image.open(os.path.join(ip_dir, f)).convert("RGB")
              for f in ("01_map.png", "03_trends.png", "02_log.png", "05_budget.png")]
    # Safe areas from Apple's creative assets specifications.
    for rtl, suffix in ((False, ""), (True, "_arabic_rtl")):
        compose(3840, 1646, (1097, 493, 1646, 661), duo, phones, icon, grow=1.25, rtl=rtl).save(os.path.join(out, f"header_3840x1646{suffix}.png"), optimize=True)
        compose(3840, 2560, (836, 765, 2168, 1030), duo, phones, icon, rtl=rtl).save(os.path.join(out, f"search_results_3840x2560{suffix}.png"), optimize=True)
        # Universal asset (both placements), 16:9.
        compose(5244, 2950, (1921, 660, 1402, 962), duo, phones, icon, rtl=rtl).save(os.path.join(out, f"universal_5244x2950{suffix}.png"), optimize=True)

if __name__ == "__main__":
    main()
