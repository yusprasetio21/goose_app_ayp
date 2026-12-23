#!/usr/bin/env python3
"""Generate iOS AppIcon + web icons dari icon bebek (sumber terbesar: mipmap-xxxhdpi 192px)."""
from PIL import Image
import os

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png")

src = Image.open(SRC).convert("RGB")  # iOS icons: WAJIB tanpa alpha
bg = src.getpixel((2, 2))  # warna latar (untuk maskable)
print("source:", src.size, "bg:", bg)

# --- iOS AppIcon (nama file sama, jadi Contents.json tidak perlu diubah) ---
ios_dir = os.path.join(ROOT, "ios/Runner/Assets.xcassets/AppIcon.appiconset")
ios_sizes = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}
for name, s in ios_sizes.items():
    img = src.resize((s, s), Image.LANCZOS)
    img.save(os.path.join(ios_dir, name), "PNG")
    print("ios :", name, s)

# --- Web icons (sebelumnya masih default Flutter) ---
web_dir = os.path.join(ROOT, "web/icons")
web_items = [
    ("Icon-192.png", 192, 1.0),
    ("Icon-512.png", 512, 1.0),
    ("Icon-maskable-192.png", 192, 0.80),  # maskable: konten dalam safe-zone 80%
    ("Icon-maskable-512.png", 512, 0.80),
]
for name, s, frac in web_items:
    if frac < 1.0:
        canvas = Image.new("RGB", (s, s), bg)
        inner = int(s * frac)
        img = src.resize((inner, inner), Image.LANCZOS)
        off = (s - inner) // 2
        canvas.paste(img, (off, off))
        canvas.save(os.path.join(web_dir, name), "PNG")
    else:
        src.resize((s, s), Image.LANCZOS).save(os.path.join(web_dir, name), "PNG")
    print("web :", name, s)

src.resize((64, 64), Image.LANCZOS).save(os.path.join(ROOT, "web/favicon.png"), "PNG")
print("web : favicon.png 64")
print("SELESAI")
