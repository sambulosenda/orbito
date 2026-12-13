"""Writes packs/index.json: the list of scene shots the app offers for download.

    python3 scenes/make_catalogue.py [PACKS_DIR]

PACKS_DIR (default: scenes/packs) holds <scene>/<shot>/ folders made by pack_shot.sh. The index
names each shot's files with their sizes and SHA-256, which the app checks after downloading.
Upload the folder as it is: the app reads <base>/index.json and <base>/<scene>/<shot>/<file>.
"""
import hashlib
import json
import os
import sys

FILES = ["plate.mp4", "matte.mp4", "spill.mp4", "poster.jpg", "shot.json"]


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "packs")
    shots = []
    for scene in sorted(os.listdir(root)):
        if not os.path.isdir(os.path.join(root, scene)):
            continue
        for shot in sorted(os.listdir(os.path.join(root, scene))):
            folder = os.path.join(root, scene, shot)
            info = os.path.join(folder, "shot.json")
            if not os.path.isfile(info):
                continue
            s = json.load(open(info))
            files = []
            for name in FILES:
                path = os.path.join(folder, name)
                if not os.path.isfile(path):
                    if name == "spill.mp4":
                        continue
                    raise SystemExit(f"{scene}/{shot} has no {name}")
                data = open(path, "rb").read()
                files.append({"name": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
            shots.append({"id": f"{scene}/{shot}", "portrait": s["height"] > s["width"],
                          "seconds": round(s["frames"] / s["fps"], 3), "screens": [x["id"] for x in s["screens"]],
                          "files": files})
    out = os.path.join(root, "index.json")
    json.dump({"version": 1, "shots": shots}, open(out, "w"), indent=1)
    total = sum(f["bytes"] for s in shots for f in s["files"])
    print(f"{out}: {len(shots)} shots, {total / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
