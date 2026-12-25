#!/usr/bin/env python3
"""Writes the list of the rooms' files (names, sizes, hashes) into the app, from stagebake/rooms.

The app downloads a room from https://bezelcut.com/rooms/<version>/<room>/<file> the first time a
desk needs it, and takes only files that match this list. A copy of the app keeps asking for the
version it was built with, so a room that changes needs a new version, never new files under the old.
"""
import hashlib, pathlib, re
here = pathlib.Path(__file__).resolve().parent
out = here.parent / "app/Sources/AnimatorKit/RoomFiles.swift"
version = re.search(r"version = (\d+)", out.read_text())[1] if out.exists() else "1"
rows = []
for room in sorted(p for p in (here / "rooms").iterdir() if (p / "stage.bin").is_file()):
    rows.append(f'        "{room.name}": [')
    for f in sorted(p for p in room.iterdir() if not p.name.startswith(".")):
        data = f.read_bytes()
        rows.append(f'            .init(name: "{f.name}", bytes: {len(data)}, sha256: "{hashlib.sha256(data).hexdigest()}"),')
    rows.append("        ],")
out.write_text(f"""// Made by stagebake/list_rooms.py. Don't edit, except `version` before a room's files change.
extension Rooms {{
    static let version = {version}
    static let files: [String: [PackFile]] = [
{chr(10).join(rows)}
    ]
}}
""")
print(f"{out.name}: {len([r for r in rows if r.endswith('[')])} rooms")
