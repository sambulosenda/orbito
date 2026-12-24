"""Downloads the CC0 Poly Haven assets the baked stages use into stagebake/assets/ (not committed)."""
import json, os, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets")
MODELS = ["potted_plant_02", "potted_plant_04", "potted_plant_01", "ceramic_vase_01", "ceramic_vase_03",
          "book_encyclopedia_set_01", "standing_picture_frame_02", "hanging_picture_frame_01", "desk_lamp_arm_01",
          "planter_pot_clay", "brass_vase_01", "brass_vase_03", "cheiridopsis_succulent", "fern_02",
          "ceramic_vase_02", "ceramic_vase_04"]
TEXTURES = ["black_walnut_veneer_02", "walnut_veneer_02", "smoked_walnut_veneer", "poly_wool_herringbone",
            "wool_boucle", "fabric_leather_01", "rough_linen", "plastered_wall_04", "beige_wall_001", "wood_floor", "oak_veneer_01", "white_oak_veneer",
            "concrete_slab_wall", "brushed_concrete_03", "concrete_floor_02", "brick_wall_02", "brown_leather", "grey_plaster_02", "black_oak_veneer"]
RES = "2k"

def get(url, dest):
    # Paths and links come from the site's listing: nothing outside assets/, and from its own host.
    root = os.path.realpath(OUT)
    if os.path.commonpath([os.path.realpath(dest), root]) != root:
        raise ValueError(f"outside the assets folder: {dest}")
    link = urllib.parse.urlparse(url)
    if link.scheme != "https" or not (link.hostname or "").endswith(".polyhaven.org"):
        raise ValueError(f"not a Poly Haven download: {url}")
    if os.path.exists(dest):
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "scene-fetch"})
    with urllib.request.urlopen(req) as r, open(dest + ".part", "wb") as f:
        f.write(r.read())
    os.rename(dest + ".part", dest)
    print("got", os.path.relpath(dest, OUT), flush=True)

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
    for key in ("Diffuse", "nor_gl", "Rough", "AO", "Displacement"):
        if key in f and RES in f[key]:
            u = f[key][RES]["jpg"]["url"]
            get(u, os.path.join(OUT, t, os.path.basename(u)))
