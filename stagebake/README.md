# Baked rooms

The photoreal rooms behind the desk templates. Blender Cycles lights each room once and writes the
light into pictures; the app draws the room live from them, at any angle, with the user's devices in it.

Each of the six desks (walnut, oak, concrete, obsidian, loft, midnight) has two:

- `<room>-phone`: a close-up round one phone. The phone's own shadow and stand are baked in.
- `<room>-desk`: the whole desk, in metres, with no device on it. For a laptop, a display, or several
  devices. The engine puts a stand under each phone and casts the devices' shadows live, using
  `shade_N` (how much of each spot's light is left without the key light).

A desk also holds a keyboard and trackpad (`own_only` in `rooms.py`), which the engine puts in
front of a display and leaves out without one. They shade themselves but nothing round them.
`keyboard_map.png` is their markings: change `keyboard_map.py`, then run it with python3.

Where props may go: a second phone stands about 20 cm right of a laptop's middle, or 31 cm right of a
display's; a first phone 18 to 24 cm left. Seen from in front it hides what is behind it, so keep
tall things past 50 cm on the right and the mug past 33 cm on the left.

The app uses them with Auto lighting and every prop on. Otherwise it draws its own simpler desk.

## Making one

    python3 fetch_assets.py          # scanned props and textures, CC0, into assets/ (not in git)
    B="/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P rooms.py --"
    $B look oak-desk look.png 1600 900 64 -14 9 1.1 laptop    # a picture to judge it by (or pair, display)
    $B bake oak-desk out/oak-desk 4096 72                     # about 12 minutes, 8 to 12 GB of memory
    ./pack.sh out/oak-desk oak-desk                           # into rooms/ (not in git)

The app doesn't carry the rooms: it downloads one the first time a desk needs it. After packing, raise
`version` in `app/Sources/AnimatorKit/RoomFiles.swift` if that version has been released, run
`python3 list_rooms.py` to put the files' hashes in the app, and `scripts/upload-rooms.sh` (which
`deploy-site.sh` runs too) to put them where the app looks.

`bake` takes picture names at the end (`env mat desk wall props far`) to make only those. One run a
picture needs the least memory. Don't build the app at the same time on a 24 GB Mac.

To see a pack without the app:

    BAKED=out/oak-desk STAGE=oak SIZE=laptop-oled PRESET=static TIMES=1 still <folder> 1920 1080

(`still` is the engine's example; `load_room <pack>` times loading one and drawing it.) `ORBITO_STAGES_FOLDER=<folder>` points a bare app build at packs.
