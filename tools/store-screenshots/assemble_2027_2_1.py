#!/usr/bin/env python3
"""The 2027.2.1 store sets: new and retaken slides composed from raw captures,
the other slides copied from the 2027.1.1 sets.

Usage: python3 assemble_2027_2_1.py <2027.1.1 folder> <out folder>
Raws are in "<2027.1.1 folder>/Raw captures (not for upload)/<device>-2027.2.1",
made by FunctionTourTests.test40StorePictures (iPhone, iPad, Duo) and by the
debug shortcuts on the Mac.
"""
import glob, os, shutil, sys
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compose import compose

NEW = {
    "expenses": ("Every cost, in one place", "Fuel, insurance, parking and more, added up", "#E3F6EA"),
    "milestones": ("Miles worth a stamp", "24 milestones to reach and share", "#FBEFD5"),
    "documents": ("Paperwork, sorted", "Insurance, registration and inspection reminders", "#FDE7EC"),
    "icons": ("Make it yours", "Pick the app icon that suits you", "#E6F4EF"),
    "about": ("No subscription, ever", "No ads, no tracking. Your data stays in your iCloud", "#ECEEF3"),
}
PHONE = ["map", "log", "trends", "budget", "expenses", "milestones", "trip", "documents", "icons", "about"]
SETS = {  # folder: (raw folder, canvas, order)
    "iPhone 5.5": ("iphone63", (1242, 2208), PHONE), "iPhone 6.1": ("iphone63", (1170, 2532), PHONE),
    "iPhone 6.3": ("iphone63", (1206, 2622), PHONE), "iPhone 6.5": ("iphone63", (1284, 2778), PHONE),
    "iPhone 6.9": ("iphone63", (1320, 2868), PHONE), "iPhone 6.9 alt": ("iphone63", (1290, 2796), PHONE),
    "iPad 13": ("ipad", (2064, 2752), PHONE),
    # Ten at most: the Duo's extra book-mode slide takes the icons' place.
    "iPhone Duo": ("duo", (2853, 2007), ["closed_map", "closed_log", "book_map", "open_budget", "open_trends", "expenses", "milestones", "open_trip", "documents", "about"]),
    "Mac": ("mac", (2880, 1800), ["map", "log", "trends", "budget", "expenses", "milestones", "trip", "documents", "about"]),
}

def main():
    old, out = sys.argv[1:3]
    for folder, (raws, canvas, order) in SETS.items():
        os.makedirs(os.path.join(out, folder), exist_ok=True)
        for number, name in enumerate(order, 1):
            target = os.path.join(out, folder, f"{number:02d}_{name}.png")
            if raws == "mac" and name == "trip":  # its sidebar lists Milestones now
                raw = os.path.join(old, "Raw captures (not for upload)", "mac-2027.2.1", "05_trip.png")
                compose(raw, {"title": "Track road trips", "subtitle": "Every stop and what it cost, on one map", "tint": "#E0F2FB", "radius": 0.022}, canvas).save(target, optimize=True)
                continue
            if name not in NEW:
                shutil.copy2(glob.glob(os.path.join(old, folder, f"[0-9][0-9]_{name}.png"))[0], target)
                continue
            raw = glob.glob(os.path.join(old, "Raw captures (not for upload)", f"{raws}-2027.2.1", f"[0-9][0-9]?{name}.png"))[0]
            title, subtitle, tint = NEW[name]
            slide = {"title": title, "subtitle": subtitle, "tint": tint}
            if raws == "mac":
                slide["radius"] = 0.03 if name in ("expenses", "milestones") else 0.022
                if name == "documents":  # only the car of the pictures
                    image = Image.open(raw).convert("RGB")
                    ImageDraw.Draw(image).rectangle([1230, 1095, 2300, 1420], fill=image.getpixel((1222, 1080)))
                    raw = "/tmp/mac_documents_one_car.png"; image.save(raw)
            compose(raw, slide, canvas).save(target, optimize=True)
        print(folder, len(order))

if __name__ == "__main__":
    main()
