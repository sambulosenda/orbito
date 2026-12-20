#!/usr/bin/env python3
"""Makes the background wallpapers Bezelcut ships (app/Resources/Wallpapers/*.jpg).

Each is a soft mesh of coloured light with a few silk-like bands across it, square so it can be
cropped to any of the app's shapes. Deterministic: the same script makes the same files.
Usage: python3 scripts/make-wallpapers.py [size]   (default 2400)
"""
import math, os, sys
import numpy as np
from PIL import Image, ImageFilter

SIZE = int(sys.argv[1]) if len(sys.argv) > 1 else 2400
OUT = os.path.join(os.path.dirname(__file__), "..", "app", "Resources", "Wallpapers")

def hexrgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])

def lin(c): return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def enc(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)

# name: (base top, base bottom, blobs [(x, y, radius, colour)], bands [(colour, y, amplitude, freq, phase, width, strength)])
WALLPAPERS = {
    "Aurora":  ("#06122b", "#0b0520", [(0.2, 0.3, 0.5, "#0f5c6e"), (0.8, 0.2, 0.45, "#3b1d7a"), (0.5, 0.85, 0.5, "#0a2f5a")],
                [("#3ef2c4", 0.42, 0.12, 1.3, 0.4, 0.05, 0.9), ("#6a5cff", 0.55, 0.10, 1.1, 2.1, 0.07, 0.7), ("#29b6ff", 0.66, 0.08, 1.7, 4.0, 0.04, 0.5)]),
    "Bloom":   ("#ff9a5a", "#7a1f8f", [(0.15, 0.2, 0.55, "#ffc46b"), (0.85, 0.35, 0.5, "#ff4f8b"), (0.4, 0.9, 0.6, "#5b2bd1")],
                [("#ffe0b0", 0.38, 0.14, 1.2, 1.0, 0.06, 0.55), ("#ff7aa8", 0.6, 0.12, 0.9, 3.0, 0.08, 0.5)]),
    "Lagoon":  ("#0aa1d8", "#06275e", [(0.2, 0.15, 0.5, "#5ee7ff"), (0.85, 0.6, 0.55, "#1f5bd6"), (0.3, 0.9, 0.45, "#08396e")],
                [("#b4f6ff", 0.45, 0.1, 1.4, 0.2, 0.05, 0.6), ("#4fc3ff", 0.6, 0.12, 1.0, 2.6, 0.08, 0.45)]),
    "Dusk":    ("#2a1146", "#ff8a5c", [(0.2, 0.25, 0.5, "#5a2a8c"), (0.8, 0.7, 0.55, "#ff5d7a"), (0.5, 0.95, 0.5, "#ffb36b")],
                [("#ff9fd0", 0.48, 0.12, 1.1, 1.7, 0.06, 0.6), ("#ffd29a", 0.62, 0.1, 1.5, 3.4, 0.05, 0.5)]),
    "Sand":    ("#f6e7d6", "#e9b996", [(0.25, 0.2, 0.55, "#fff4e6"), (0.8, 0.6, 0.5, "#f0a882"), (0.4, 0.95, 0.5, "#d98c6e")],
                [("#fff8ef", 0.45, 0.1, 1.2, 0.6, 0.07, 0.6), ("#f7c9a8", 0.6, 0.1, 0.9, 2.2, 0.08, 0.45)]),
    "Graphite":("#2b2d33", "#0c0d10", [(0.2, 0.2, 0.55, "#45484f"), (0.8, 0.75, 0.5, "#1a1b1f")],
                [("#8a8f99", 0.45, 0.1, 1.2, 0.9, 0.04, 0.45), ("#5d616a", 0.58, 0.12, 0.9, 2.9, 0.06, 0.4)]),
    "Citrus":  ("#ffe15a", "#ff7a1a", [(0.2, 0.2, 0.5, "#fff3a1"), (0.85, 0.5, 0.5, "#ffb21a"), (0.3, 0.9, 0.5, "#ff5a1a")],
                [("#fff7c7", 0.42, 0.12, 1.3, 0.3, 0.06, 0.55), ("#ffcf5a", 0.6, 0.1, 1.0, 2.5, 0.07, 0.45)]),
    "Sky":     ("#dff0ff", "#7fb6f2", [(0.2, 0.2, 0.55, "#ffffff"), (0.8, 0.55, 0.5, "#a9d2ff"), (0.4, 0.95, 0.5, "#5f9ee8")],
                [("#ffffff", 0.45, 0.1, 1.1, 1.2, 0.07, 0.6), ("#cfe6ff", 0.6, 0.1, 1.4, 3.1, 0.06, 0.5)]),
    "Ruby":    ("#3d0618", "#120108", [(0.2, 0.3, 0.5, "#8c0f35"), (0.8, 0.25, 0.45, "#5a0a4a"), (0.5, 0.85, 0.5, "#2a0410")],
                [("#ff3d6e", 0.45, 0.11, 1.2, 0.8, 0.045, 0.75), ("#c2186b", 0.58, 0.1, 1.0, 2.7, 0.06, 0.55)]),
    "Forest":  ("#0d2b22", "#04110d", [(0.2, 0.25, 0.5, "#1f5c45"), (0.8, 0.6, 0.5, "#0f3d2e"), (0.5, 0.9, 0.45, "#06221a")],
                [("#7be0a4", 0.45, 0.1, 1.3, 1.4, 0.045, 0.6), ("#3fb37f", 0.58, 0.12, 0.9, 3.3, 0.06, 0.45)]),
    "Pastel":  ("#f3e8ff", "#ffe2ef", [(0.2, 0.2, 0.5, "#d9ccff"), (0.8, 0.4, 0.5, "#ffd0e4"), (0.4, 0.9, 0.5, "#c8f2e6")],
                [("#ffffff", 0.45, 0.12, 1.2, 0.5, 0.07, 0.55), ("#e5d9ff", 0.6, 0.1, 1.0, 2.4, 0.08, 0.45)]),
    "Midnight":("#04060d", "#000000", [(0.3, 0.35, 0.45, "#0e1a3d"), (0.75, 0.65, 0.4, "#160d33")],
                [("#3a6bff", 0.47, 0.1, 1.2, 1.1, 0.035, 0.55), ("#7a4dff", 0.57, 0.09, 1.0, 3.2, 0.045, 0.35)]),
}

def render(spec, n):
    top, bottom, blobs, bands = spec
    y, x = np.mgrid[0:n, 0:n] / (n - 1)
    img = lin(hexrgb(top))[None, None, :] * (1 - y[..., None]) + lin(hexrgb(bottom))[None, None, :] * y[..., None]
    # Mesh: soft pools of colour, mixed by weight.
    for bx, by, r, c in blobs:
        w = np.exp(-((x - bx) ** 2 + (y - by) ** 2) / (2 * (r * 0.5) ** 2))[..., None]
        img = img * (1 - w * 0.85) + lin(hexrgb(c))[None, None, :] * w * 0.85
    # Silk: bands of light that wave across, brighter at their crest.
    for c, cy, amp, f, ph, width, strength in bands:
        curve = cy + amp * np.sin(2 * math.pi * f * x + ph) * 0.6 + amp * 0.4 * np.sin(2 * math.pi * f * 2.3 * x + ph * 1.7)
        d = (y - curve) / width
        glow = np.exp(-d ** 2) + 0.35 * np.exp(-(d / 3.5) ** 2)
        sheen = 0.5 + 0.5 * np.cos(2 * math.pi * f * 0.7 * x + ph)
        a = np.clip(glow * strength * (0.55 + 0.45 * sheen), 0, 1)[..., None]
        img = img * (1 - a) + lin(hexrgb(c))[None, None, :] * a
    out = enc(img)
    rng = np.random.default_rng(7)
    out = out + rng.normal(0, 0.006, out.shape)  # a little grain against banding
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(n / 800))

os.makedirs(OUT, exist_ok=True)
for name, spec in WALLPAPERS.items():
    path = os.path.join(OUT, f"{name}.jpg")
    render(spec, SIZE).save(path, quality=88, optimize=True, progressive=True)
    print(path, os.path.getsize(path) // 1024, "KB")
