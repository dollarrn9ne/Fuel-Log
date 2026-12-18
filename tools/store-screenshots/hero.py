#!/usr/bin/env python3
"""Product page header (3840x1646) and search results (3840x2560) art.

A soft pastel gradient with the unfolded Duo dashboard in the middle, kept
inside Apple's art safe area, and iPhone screens fanned out on both sides as
decoration that may be cropped on smaller displays. No text, so the art does
not need localizing.

Usage: python3 hero.py <duo_raw_dir> <iphone_raw_dir> <out_dir>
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

def compose(W, H, safe, duo, phones, grow=1.0):
    bg = gradient(W, H, (226, 236, 255), (236, 246, 250), (240, 232, 255))
    sx, sy, sw, shh = safe
    cx, cy = sx + sw / 2, sy + shh / 2
    # Duo unfolded dashboard: fits the safe area height times `grow` (the
    # header's safe area is a thin band, so there it may overflow top and
    # bottom; the map and stats in its middle stay inside).
    duo_w = int(min(sw * 0.9, shh * 0.97 * grow * duo.width / duo.height))
    duo_h = duo_w * duo.height / duo.width
    # Phones: sized relative to the Duo, fanned outward.
    ph_h = duo_h * 1.18
    ph_w = int(ph_h * phones[0].width / phones[0].height)
    gap = ph_w * 0.18
    inner = max(duo_w / 2 + gap, sw / 2 + gap * 0.5) + ph_w / 2  # phones stay outside the safe area
    outer = inner + ph_w + gap
    # Outer phones first so inner ones overlap them.
    place(bg, phones[0], cx - outer, cy + ph_h * 0.06, ph_w, 0.12, 0.35)
    place(bg, phones[3], cx + outer, cy + ph_h * 0.06, ph_w, 0.12, 0.35)
    place(bg, phones[1], cx - inner, cy + ph_h * 0.02, ph_w, 0.12, 0.45)
    place(bg, phones[2], cx + inner, cy + ph_h * 0.02, ph_w, 0.12, 0.45)
    # When the Duo overflows the safe area, align its top with the safe
    # area's top so the stats row stays inside; only the list bottom overflows.
    duo_cy = cy if duo_h <= shh else sy - shh * 0.03 + duo_h / 2
    place(bg, duo, cx, duo_cy, duo_w, 0.05, 0.7)
    return bg

def main():
    duo_dir, ip_dir, out = sys.argv[1:4]
    os.makedirs(out, exist_ok=True)
    duo = Image.open(os.path.join(duo_dir, "04_open_map.png")).convert("RGB")
    phones = [Image.open(os.path.join(ip_dir, f)).convert("RGB")
              for f in ("01_map.png", "03_trends.png", "02_log.png", "05_budget.png")]
    # Safe areas from Apple's creative assets specifications.
    compose(3840, 1646, (1097, 493, 1646, 661), duo, phones, grow=1.4).save(os.path.join(out, "header_3840x1646.png"), optimize=True)
    compose(3840, 2560, (836, 765, 2168, 1030), duo, phones).save(os.path.join(out, "search_results_3840x2560.png"), optimize=True)

if __name__ == "__main__":
    main()
