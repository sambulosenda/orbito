# Hands

The hand that holds a device in Orbito (`core/crates/engine/src/hand.rs`) is built here.

- `build_hand.py` makes the asset in Blender from a MakeHuman body (the MPFB add-on; body and
  skins are CC0): `out/hand_r.glb`, a skinned right hand and forearm, and `out/hand_light.png`,
  `out/hand_dark.png`. The skins come from `makehuman_system_assets_cc0.zip`
  (files.makehumancommunity.org/asset_packs), unzipped somewhere:

      Blender -b --python build_hand.py -- <pack>/skins "$PWD/out"

- `grip.py` fits the hand round a box the size of a device (mm) and writes the grip the engine
  reads (`.txt`) beside a `.json` of the same. It needs numpy: run it with Blender's python.
  `glb.py` is its reader for the hand file.

      <Blender>/Contents/Resources/<version>/python/bin/python3.13 grip.py out/hand_r.glb out/grip.json 71.9 150 8.8

- `show.sh <name> <w> <h> <t>` fits a grip and renders it from four sides (`preview.py`) to
  `out/<name>.jpg`, to check it by eye.

In the engine: `HAND=$PWD/tools/hands/out cargo run -p engine --release --example still -- <dir>`.
