# More skin tones from the three painted ones: each is the nearest painting with its average brought
# to another tone, as project.py's TONE does (one gain a channel, in light), so folds, pores, nails
# and the paler palm stay as painted. Reads and writes the app's own pictures. A few seconds each.
# usage: shades.py <Resources/Hands>        (needs numpy, and ffmpeg to read and write the pictures)
import os, subprocess, sys, numpy as np
AT = sys.argv[1]; SIZE = 4096
PAINTED = {"light": (204, 152, 124), "medium": (176, 122, 92), "dark": (108, 70, 52)}
SHADES = {"fair": ("light", (221, 176, 152)), "brown": ("medium", (143, 95, 69)), "deep": ("dark", (80, 50, 37))}
lin = lambda c: np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
enc = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - 0.055)
for name, (source, to) in SHADES.items():
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", os.path.join(AT, f"hand_{source}.jpg"), "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    a = np.frombuffer(raw, np.uint8).reshape(-1, 3); table = np.empty((256, 3), np.uint8)
    for c in range(3):                   # each channel by itself: a table does the whole picture
        y = lin(np.arange(256) / 255) * lin(np.float64(to[c] / 255)) / lin(np.float64(PAINTED[source][c] / 255))
        y = np.where(y > 0.6, 0.6 + 0.4 * np.tanh((y - 0.6) / 0.4), y); table[:, c] = np.clip(enc(y) * 255 + 0.5, 0, 255)
    out = np.stack([table[a[:, c], c] for c in range(3)], 1)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{SIZE}x{SIZE}", "-i", "-", "-pix_fmt", "yuvj444p", "-q:v", "2", os.path.join(AT, f"hand_{name}.jpg")], input=out.tobytes(), check=True)
    print(name, "from", source, to)
