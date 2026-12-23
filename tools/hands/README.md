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
  scanner's seams and the tips it barely saw). The textures are 4096 across and the forearm's
  island is drawn at half the hand's scale, so skin on the hand has 12.5 texels to a millimetre
  (it had 4.4 at 2048 with the forearm at full scale): what the scan's fine wrinkles need to
  read as skin when the camera closes on a tap. A size after the folder builds another
  (`"$PWD/out" 2048 --scan ...`, about a minute against three).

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

- `align.py` fits a photograph of a real hand onto one of the clay views, so `project.py` can
  put its skin on the model: it finds the hand against its backdrop, its fingertips and the webs
  between its fingers, the same on the model's outline, and bends the photograph so outline
  lies on outline. A left hand comes out the right way. The photograph: the hand flat and
  spread as in the clay view, whole in the frame, the forearm running off one edge, on a plain
  backdrop that isn't skin-coloured, in even light, from straight above.

      python3 align.py "$PWD/out" back ~/photos/back.jpg out/ai/back_photo.png
      python3 project.py "$PWD/out" photo back=out/ai/back_photo.png palm=out/ai/palm_photo.png

  It prints how far the outlines agree (98.8% for the clay view itself mirrored, turned and
  stretched). The side views (fingers together) have no five fingertips to find: not handled.
- Painted skin, in place of the drawn colour: `ai_views.py` renders the hand in clay from four
  sides (`out/ai/hand_back_clay.png`, `hand_palm_clay.png`, `hand_thumbside_clay.png`,
  `hand_littleside_clay.png`) and close on the thumb's pad (`hand_thumbpad_clay.png`: the thumb
  lies on its side in a flat hand, so the four miss its pad, the part that taps the screen), with
  the cameras in `views.json`. Repaint them as skin without moving the outline (an image model
  does this well from the clay; `align.py` then takes out what the back and palm drifted), and
  `project.py` puts them onto the atlas as `out/hand_<name>.png`. Where two paintings see the
  same skin, their broad colour is mixed over several millimetres and their detail comes from
  the one that sees it best, so neither a line of tone nor blurred pores shows where they meet;
  what no painting sees squarely blends round from the painted skin beside it, and the arm past
  the wrist keeps the drawn skin tinted to match. The detail map is unchanged. About 45 s:

      <Blender> -b --python ai_views.py -- out/hand_r.blend out/ai
      PY=<Blender>/Contents/Resources/<version>/python/bin/python3.13
      $PY align.py out back back_raw.png back.png 1.5        # and palm
      TONE=108,70,52 $PY project.py out painted_dark back=back.png palm=palm.png thumbside=ts.png littleside=ls.png thumbpad=tp.png
      $PY mend.py out        # nails and unpainted skin, all three tones, in place; after project.py
      ./look.sh look.jpg SKIN=hand_painted_dark.png
      ./install.sh painted      # out/hand_painted_{light,medium,dark}.png become the app's three skins

  `mend.py` puts right what the paintings leave: a nail's wall painted twice where two of them
  meet, the middle of the thumb's nail (none sees it), and the fine grain of skin none saw. Where
  each nail lies is `NAIL_AT` in `texgen.py`, measured off the paintings: with new paintings or a
  new hand, measure again and re-run `texgen.py`, or the skin round the nails shines like nail.

  A painter gives every hand much the same warm mid tone, and marks each knuckle with a dark
  flushed patch. `TONE` (r,g,b) sets the tone the skin's average is brought to: 204,152,124
  light, 176,122,92 medium, 108,70,52 dark, so the three stand apart. And the skin over each
  knuckle is brought toward the tone of the skin round it (`KNUCKLES`, 0.7 of the way): folds
  and pores stay, the patch goes.

  The three painted skins are 15 MB each as PNG, so `install.sh` writes the app's pictures as
  JPEG (under 2 MB each; a render from them is the PNGs' to 42 dB, nothing to see at any zoom)
  and the detail map's nail channel as a grey PNG beside it. The engine (`hand::picture`) reads
  a `.jpg` first and a `.png` where there is none.

- `shades.py` makes the skins between and beyond the three painted ones (fair, brown, deep) from the
  app's own JPEGs: the nearest painting with its average brought to another tone. `install.sh` runs it.

- `lid.py` poses the hand that opens a laptop (`lid.txt`), as one does it: palm down, the thumb
  under the lid's lip at the notch and the fingers flat on top; part of the way up the fingers come
  off over the edge and the thumb pushes the lid on. Its lines are `point.py`'s, but the hand is
  aimed by its forearm and `tip` is the middle of the index fingertip's ball. After the hold of a
  shut lid come six more poses, each after a `pose` line: open round the lip, the holds of a lid
  open by 15, 30, 45 and 60 degrees, and at ease as it leaves. They are fitted: at each angle the
  thumb's ball has to be on the lid's face and the fingers' on its back. It prints `HOLD`, the table
  that `lid_hand.rs` has to have; the engine goes between the poses by the lid's own angle, so hand
  and lid can't part, and draws the last of the upper arm out longer, the way it already goes: a
  laptop's picture is wider than an arm.

- `trackpad.py` poses the same hand on the trackpad (`trackpad.txt`, laid out as `lid.txt`): palm
  down, the index fingertip on the glass, the others resting just over it. Its other poses are the
  index reaching out, drawn in and raised before a click, the whole hand loose as it comes and
  goes, and two fingers down to scroll. They are fitted: the engine (`pad_hand.rs`) moves the hand
  by its index fingertip, so a reach has to be level and a lift straight up, or the palm bobs with
  every click. `SLOPE`, `ROLL` and `RAISE` are in both files and have to agree. The finger strokes
  the pad as the recording's pointer moves and lifts to start again where the pointer rests; with
  no pointer path it goes from click to click. Its joints are listed as `lid.txt`'s are, in the
  same order, so the hand that opened the lid can turn into this one.

- `keyboard.py` poses the right hand on a laptop's keys (`keyboard.txt`; the left is its mirror
  image): fingertips on J K L ; and the thumb over the space bar. Its other poses are the reaches
  for the rows ahead and behind, the index's three reaches to the side (H, Y, N) with the thumb
  tucked in, the fingers raised, the thumb down, and the hand at ease. `type_hand.rs` moves the
  hand the rest of the way, so that each finger is on its key to the millimetre; `SLOPE`, `ROLL`,
  `YAW`, `OUT`, `IN` and `ASIDE` are in both files and have to agree. `fixed` in the file has the
  hand placed by its palm, not its index fingertip. Not named `typing.py`: Python has its own.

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

- Typing. A thumb can't press much of the screen from the hold: its base is behind the phone
  and it has to hook round the edge. So before its thumb plays a touch the hand shifts to a
  second grip, as a hand does: it slides down and turns, the phone comes to lie on the fingers
  (level across its low back) and the thumb's base comes round in front of the glass, a third
  of the way up and a thumb's length to the side, so the thumb lies across the screen long and
  low (`LOW`). `grip.py --taps` fits that grip, and its thumb to the grid of screen points; for each
  point the hand may also slide a little along the phone (`SLIDE`), back for what is near and in
  for what is far, which keeps the thumb out straight (`STRAIGHT`) where one fixed hand would
  fold it double. `regrip.py` joins the hold and the typing grip into the file the engine reads
  (`held.txt`: the hold, then `taps`, `between` and `free`) and fits the hand half way between
  them, open enough that the skin stays out of the phone all the way across the shift. It also
  fits the hand that has let go (`free`): open and backed off, for a hand that reaches in to
  take the phone or lets go and leaves along its forearm, clear of the phone and never in front
  of its screen (`hand.rs`: `away`, `Grip::pose`; the times come from `Engine::set_hand_spans`,
  the still example's `HAND_SPANS="2,9"`):

      <python> grip.py out/hand_r.glb out/grip_taps.json 71.9 150 8.8 --screen 66.6 144.7 --grid 6 8 --taps
      <python> regrip.py out/hand_r.glb out/grip.json out/grip_taps.json out/held.txt
      SEAT=60,-0.34,6,1.5 <python> grip.py out/hand_r.glb out/grip_max_taps.json 78.0 163.4 8.75 --grid 6 8 --taps   # a wider phone: the hand nearer
      <python> regrip.py out/hand_r.glb out/grip_max.json out/grip_max_taps.json out/held_max.txt

  In the engine (`hand.rs`, `Grip::held`) the hand shifts in good time for the first touch its
  thumb can reach, types that one and those that follow within a few seconds, and shifts back;
  what the typing thumb can't reach is still the second hand's. A held phone also gives a
  little under every touch and springs back (`hand::nudge`).

- `tighten.py` narrows the skin's blend across each finger joint in `hand_r.glb` (the build runs
  it): spread wider than the finger is thick, a bent finger is a hose; narrowed, it has a knuckle.

- `show.sh <name> <w> <h> <t>` fits a grip and renders it from four sides (`preview.py`) to
  `out/<name>.jpg`, to check it by eye.

In the engine: `HAND=$PWD/tools/hands/out GRIP=held.txt cargo run -p engine --release --example still -- <dir>` (SKIN=hand_dark.png;
`TAP=4,0.55,0.62 TIMES=2.6,3,3.4,4.05` shows the shift and the thumb down).

In the app: `./install.sh` copies the hand to `app/Resources/Hands` (bundled by
`scripts/bundle-app.sh`; `ORBITO_HANDS=<folder>` names another). A style's `hand` (0 none, 1 light,
2 medium, 3 dark, 4 fair, 5 brown, 6 deep), `handLeft` and `handPointer` turn it on: the Device inspector's Hand section,
`demo-animator-cli --hand fair|light|medium|brown|dark|deep [--hand-left] [--no-second-hand]`. Every phone
has a hold of its own there (`grip.txt` the Pro's, `grip_<phone>.txt` the others'), made by
`relax.sh` from two fitted ones in `settled/`: `held.txt` for the Pro-sized phones (71.9 x 150 mm)
and `held_max.txt` for the larger. `relax.py` slides the index, middle and ring fingertips along
the phone's edge and bends each differently, pressed on that phone's own width and thickness; the
seven arrangements are the table in `relax.sh`. The larger hold is fitted with:

      <python> grip.py out/hand_r.glb out/grip_max.json 78.0 163.4 8.75 --grid 6 8 --from out/grip.json

`settled/` is what the app ships from: its two holds and `pointer.txt` were changed by eye after
`out/` was last written (a finger under the phone's bottom edge, the index finger's pad flat on
the glass). To take up a new fit, copy it there, run `install.sh`, then the engine's `hand::` tests.
`install.sh` also runs `web.py`, which smooths a burr the scan has between the middle and ring finger.
Then `seams.py` closes the seams the scan was stitched along: grooves up the index and ring finger (the
longest 46 mm) that a light from the side drew as cracks in the skin. They are in the mesh, not in the
painted skins: a render with a blank skin and a blank detail map still has them.
Last, `arm.py` makes the arm behind the hand again, from the wrist's seam on: the scan has 22 cm of it,
near enough a tube in a plain drawn skin. The new one is 56 cm with the knob of the ulna, the forearm's
muscles, an elbow and an upper arm (tables at the top of the file), in skin grown from the painted back
of the hand, with veins, hairs and a paler inside. It also paints the web of the thumb. It works once on
a mesh and says so the second time. `ONLY=medium` does one tone. `out/` is older than the last repairs to
the nails, which are only in the app's pictures: to change the arm alone, give it those (`git show` the
mesh, the three painted skins, `hand_detail.jpg` and `hand_detail_a.png` from before the arm, into a
folder), not `out/`.

The files are 15 MB (9.8 MB under the DMG's LZMA: the pictures 6.6, the mesh 3.7 of its 9),
which takes a 21 MB DMG past the site's 25 MiB limit for one file.
`look.sh <out.jpg>` renders three fixed views side by side, to judge the skin by eye.

- `side.sh` writes the holds by a device's side edge (20 s, six at a time): `side*.txt`, each phone
  turned on its side, and `tablet_*.txt`, the iPads both ways round. `side.py` seats a fitted hold
  on another device's size, presses the five fingertips on its faces and fits the hand that lets go.
  The two it starts from are in `settled/`, from `grip.py`, whose `LIE` is the way the thumb lies:

      SEAT="24,-0.70,6,2" TAP_TIPS="82,60,-10, 74,40,-6, 78,20,-6, 92,-5,0" ARM_TO="0.70,-0.70,-0.15" LIE="-0.75,0.65,0" REST="46,-24,10.5" \
        ROLL="-30,60" TILT="-60,60" STARTS=2 TRIES=3500 $PY grip.py out/hand_r.glb out/side.json 150 71.9 8.75 --taps --grid 0 0
      SEAT="20,-0.10,2,3" TAP_TIPS="142.9,164.6,-8.55, 134.9,142.64,-6, 138.9,119.64,-6, 154.9,98.64,-8.55" ARM_TO="0.75,-0.64,-0.15" LIE="-0.7,0.7,0" \
        REST="44,-24,8.55" ROLL="-30,60" TILT="-60,60" STARTS=2 TRIES=3000 $PY grip.py out/hand_r.glb out/tablet.json 214.9 281.6 5.1 --taps --grid 0 0

- `duo.sh` writes the Duo's (20 s): `duo.txt`, a hand on its right half, and `duo_tall.txt`, open and
  turned a quarter. The thumb runs along the edge, off both screens. In `duo.txt` the hold has the
  fingers on the back of the open half, `taps` has them round the hinge of the shut phone, and
  `between` is the hand half-way, where `duo.py` fits the fingers clear of the other half as it
  swings (`duo::fingers_round` times it). For two hands the engine mirrors the hold onto the left
  half, so its fingers must stay short of the middle: `BEHIND` says how far, `TURN` tips the hand so
  they need not curl. Shut, the hand isn't turned: a fingertip would go into the cover.

None of these holds has thumb cells: the thumb rests, and the other hand's finger presses the taps.
The engine's tests check them all: fingertips on the device, and no more than 3 mm of flesh in it,
held, folding and letting go.
