# Hands

The hand that holds a device in Orbito (`core/crates/engine/src/hand.rs`) is built here.

- `build_hand.py` makes the asset in Blender from a MakeHuman body (the MPFB add-on, CC0):
  `out/hand_r.glb`, a skinned right hand and forearm with its UVs repacked so the hand fills the
  texture. It bakes what each texel of that atlas shows (the point of the skin in mm, the way it
  faces, how near a nail, a fingertip, a knuckle) to `out/geometry.npz` and `out/joints.json`,
  then runs `texgen.py`. No photographed skin is used.

      Blender -b --python build_hand.py -- "$PWD/out"

- With `--scan <scene.gltf>` the hand takes a real person's shape from a 3D scan (`fit_scan.py`):
  the template is posed onto the scan bone by bone and its skin drawn onto the scan's surface;
  the finger joints go back from the webs to the knuckles and the thumb's base to the wrist's
  thumb side, where a hand has them; the hand is then bound as the scan lies (its rest pose is
  the scanned pose, nothing is unposed), its skin split four times finer and laid on the scan
  again (117k points, half a millimetre apart), and its weights worked out afresh from the
  bones where they now are. UVs, nails and the atlas carry over. The scan's relief finer than
  the mesh is baked into the detail map; the forearm and fingertips are smoothed a little (the
  scanner's seams and the tips it barely saw).

      Blender -b --python build_hand.py -- "$PWD/out" --scan ~/Downloads/hand_arm/scene.gltf

  The scan used is "Hand Arm" by thunk3d.scanner, CC BY 4.0
  (https://sketchfab.com/3d-models/hand-arm-98a7d5a11f754259916d9f49ffe977ca), downloaded from
  Sketchfab (it needs a login; not in the repo, 85 MB). CC BY means the app has to credit it
  wherever the hands ship:
  This work is based on "Hand Arm" (https://sketchfab.com/3d-models/hand-arm-98a7d5a11f754259916d9f49ffe977ca)
  by thunk3d.scanner (https://sketchfab.com/thunk3d.scanner) licensed under CC-BY-4.0
  (http://creativecommons.org/licenses/by/4.0/)

- `texgen.py` draws the textures from those, in millimetres on the hand: `out/hand_light.png`,
  `hand_medium.png`, `hand_dark.png` (colour from melanin and blood: redder knuckles, tips and
  palm, paler palms on darker skin, veins, freckles on fair skin; the dark tone's back, palm and nail are
  colours measured off a photographed reference; the thumb's palm skin is its pad's side; the nail's bed, half-moon and
  free edge) and `out/hand_detail.png` (height: the folds over each knuckle, the creases under
  it, the skin's grain, tendons, veins, the nail and the groove round it; ambient occlusion; how
  thin the flesh is; fingernail). It takes seconds, without Blender (numpy):

      <Blender>/Contents/Resources/<version>/python/bin/python3.13 texgen.py out

- Painted skin, in place of the drawn colour: `ai_views.py` renders the hand in clay from four
  sides (`out/ai/hand_back_clay.png`, `hand_palm_clay.png`, `hand_thumbside_clay.png`,
  `hand_littleside_clay.png`, and the cameras in `views.json`). Repaint them as skin without
  moving the outline, then `project.py` puts them onto the atlas as `out/hand_<name>.png`: skin
  seen squarely takes the painting that sees it best, what no painting sees squarely blends
  round from the painted skin beside it, and the arm past the wrist keeps the drawn skin tinted
  to match. The detail map is unchanged. About 5 s:

      <Blender> -b --python ai_views.py -- out/hand_r.blend out/ai
      <Blender>/Contents/Resources/<version>/python/bin/python3.13 project.py out photo back=back.png palm=palm.png thumbside=ts.png littleside=ls.png
      ./look.sh look.jpg SKIN=hand_photo.png

- `clay.py` renders the hand in grey clay, at rest or holding its device as a grip says, to
  judge its shape with no skin to flatter it:

      <Blender> -b --python clay.py -- out/hand_r.glb clay.png [out/grip.json]

- `grip.py` fits the hand round a box the size of a device (mm) and writes the grip the engine
  reads (`.txt`) beside a `.json` of the same. It needs numpy: run it with Blender's python.
  `glb.py` is its reader for the hand file.

      <Blender>/Contents/Resources/<version>/python/bin/python3.13 grip.py out/hand_r.glb out/grip.json 71.9 150 8.8

  Its search is random: `--from out/grip.json` adds an earlier grip as one more start, so a rebuilt
  hand keeps the hold it had (the scanned hand: `--screen 66.6 144.7 --grid 6 8 --from out/grip.json`).
  The hold is the one a hand takes with a phone upright in front of it: the thumb's base beside
  the near edge, the thumb straight up that edge with its pad on the frame, the four fingertips
  on the far edge, the wrist bent so the forearm leaves down and to the thumb's side. SEAT,
  TIPS_UP, TIP_OUT, REST, ARM_TO (environment) move those; STARTS and TRIES set how long it
  searches (`STARTS=0 ... --from` only refines an earlier grip).

- `show.sh <name> <w> <h> <t>` fits a grip and renders it from four sides (`preview.py`) to
  `out/<name>.jpg`, to check it by eye.

In the engine: `HAND=$PWD/tools/hands/out cargo run -p engine --release --example still -- <dir>` (SKIN=hand_dark.png).

In the app: `./install.sh` copies the hand to `app/Resources/Hands` (bundled by
`scripts/bundle-app.sh`; `ORBITO_HANDS=<folder>` names another). A style's `hand` (0 none, 1 light,
2 medium, 3 dark), `handLeft` and `handPointer` turn it on: the Device inspector's Hand section,
`demo-animator-cli --hand light|medium|dark [--hand-left] [--no-second-hand]`. `grip.txt` holds the
Pro-sized phones (71.9 x 150 mm), `grip_max.txt` the larger ones:

      <python> grip.py out/hand_r.glb out/grip_max.json 78.0 163.4 8.75 --grid 6 8 --from out/grip.json

Not in git yet: the files are 14 MB (8.5 MB compressed), which takes the DMG past the site's
25 MiB limit.
`look.sh <out.jpg>` renders three fixed views side by side, to judge the skin by eye.
