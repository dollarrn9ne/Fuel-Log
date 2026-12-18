#!/usr/bin/env python3
"""Compose App Store screenshots: a soft tinted background, a short headline
and subtitle on top, and the raw simulator screenshot below with rounded
corners and a gentle shadow, bleeding off the bottom edge.

Usage: python3 compose.py <raw_dir> <out_dir> <slides.json>
slides.json: {"canvas": [w, h] (optional, defaults to the raw size; a slide may set its own "canvas"),
              "slides": [{"file": "01_map.png", "title": "...", "subtitle": "...", "tint": "#E8F1FF"}]}
"""
import json, sys, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT = "/System/Library/Fonts/SFNS.ttf"

def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    f.set_variation_by_name(weight)
    return f

def wrap(draw, text, f, max_w):
    words, lines, line = text.split(), [], ""
    for w in words:
        trial = (line + " " + w).strip()
        if draw.textlength(trial, font=f) <= max_w or not line:
            line = trial
        else:
            lines.append(line); line = w
    if line: lines.append(line)
    return lines

def hex_rgb(h):
    h = h.lstrip("#"); return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

def compose(raw_path, slide, canvas):
    W, H = canvas
    top, bottom = hex_rgb(slide.get("tint", "#EEF3FB")), (255, 255, 255)
    bg = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(bg)
    for y in range(H):  # vertical gradient: tint -> white
        t = min(1, y / (H * 0.75))
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))

    landscape = W > H
    unit = min(W, H)
    title_f = font(int(unit * 0.078), "Bold")
    sub_f = font(int(unit * 0.040), "Regular")
    max_w = int(W * (0.70 if landscape else 0.86))
    y = int(H * (0.055 if not landscape else 0.06))
    for line in wrap(d, slide["title"], title_f, max_w):
        w = d.textlength(line, font=title_f)
        d.text(((W - w) / 2, y), line, font=title_f, fill=(22, 24, 29))
        y += int(title_f.size * 1.16)
    y += int(unit * 0.012)
    for line in wrap(d, slide["subtitle"], sub_f, max_w):
        w = d.textlength(line, font=sub_f)
        d.text(((W - w) / 2, y), line, font=sub_f, fill=(96, 100, 110))
        y += int(sub_f.size * 1.3)
    y += int(unit * 0.05)

    shot = Image.open(raw_path).convert("RGB")
    scale = slide.get("scale", 0.84 if not landscape else 0.72)
    sw = int(W * scale)
    sh = int(shot.height * sw / shot.width)
    avail = H - y + int(H * 0.30)  # allowed to bleed off the bottom
    if sh > avail:
        sh = avail; sw = int(shot.width * sh / shot.height)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    radius = int(min(sw, sh) * slide.get("radius", 0.075))
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=radius, fill=255)
    x = (W - sw) // 2

    shadow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x, y + int(unit * 0.012), x + sw, y + sh + int(unit * 0.012)], radius=radius, fill=70)
    shadow = shadow.filter(ImageFilter.GaussianBlur(int(unit * 0.03)))
    bg.paste((60, 70, 90), (0, 0), shadow)
    # thin hairline border so white screens separate from the background
    border = Image.new("RGB", (sw + 4, sh + 4), (214, 219, 228))
    bmask = Image.new("L", (sw + 4, sh + 4), 0)
    ImageDraw.Draw(bmask).rounded_rectangle([0, 0, sw + 3, sh + 3], radius=radius + 2, fill=255)
    bg.paste(border, (x - 2, y - 2), bmask)
    bg.paste(shot, (x, y), mask)
    return bg

def main():
    raw_dir, out_dir, cfg_path = sys.argv[1:4]
    cfg = json.load(open(cfg_path))
    os.makedirs(out_dir, exist_ok=True)
    for i, slide in enumerate(cfg["slides"], 1):
        raw = os.path.join(raw_dir, slide["file"])
        canvas = tuple(slide.get("canvas") or cfg.get("canvas") or Image.open(raw).size)
        out = os.path.join(out_dir, f"{i:02d}_{os.path.splitext(slide['file'])[0].split('_', 1)[-1]}.png")
        compose(raw, slide, canvas).save(out, optimize=True)
        print(out, canvas)

if __name__ == "__main__":
    main()
