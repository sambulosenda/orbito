"""Downloads the CC0 Poly Haven assets the scene scripts use into scenes/assets/ (not committed)."""
import json, os, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets")
MODELS = ["potted_plant_02"]
TEXTURES = ["beige_wall_001", "black_walnut_veneer_02", "concrete_wall_008", "marble_rock_01"]
RES = "2k"

def get(url, dest):
    if os.path.exists(dest):
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "scene-fetch"})
    with urllib.request.urlopen(req) as r, open(dest + ".part", "wb") as f:
        f.write(r.read())
    os.rename(dest + ".part", dest)
    print("got", os.path.relpath(dest, OUT))

def files(asset):
    req = urllib.request.Request(f"https://api.polyhaven.com/files/{asset}", headers={"User-Agent": "scene-fetch"})
    return json.load(urllib.request.urlopen(req))

for m in MODELS:
    g = files(m)["gltf"][RES]["gltf"]
    base = os.path.join(OUT, m)
    get(g["url"], os.path.join(base, os.path.basename(g["url"])))
    for rel, inc in g["include"].items():
        get(inc["url"], os.path.join(base, rel))

for t in TEXTURES:
    f = files(t)
    for key in ("Diffuse", "nor_gl", "Rough", "AO"):
        if key in f and RES in f[key]:
            u = f[key][RES]["jpg"]["url"]
            get(u, os.path.join(OUT, t, os.path.basename(u)))
