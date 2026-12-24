"""Draws keyboard_map.png, the keyboard's markings as rooms.py lays its keys: red is the legends, green
the thin dark gap round each key. python3 keyboard_map.py (needs Pillow; run again after changing the layout)."""
import os

W, D = 278.9, 114.9        # the keyboard, mm
MARGIN, GAP = 3.6, 2.6     # round all the keys, and between two
UNIT = (W - 2 * MARGIN + GAP) / 14.5
FN = D - 2 * MARGIN + GAP - 5 * UNIT  # the function row's pitch


def keys():
    """Each key: its left, front, width and depth in mm from the keyboard's left front corner, and its legend."""
    rows = [
        [(14.5 / 14, k) for k in ["esc"] + [f"F{i}" for i in range(1, 13)] + [""]],
        [(1, k) for k in ["~ `", "! 1", "@ 2", "# 3", "$ 4", "% 5", "^ 6", "& 7", "* 8", "( 9", ") 0", "_ -", "+ ="]] + [(1.5, "delete>")],
        [(1.5, "tab<")] + [(1, k) for k in "QWERTYUIOP"] + [(1, "{ ["), (1, "} ]"), (1, "| \\")],
        [(1.75, "caps lock<")] + [(1, k) for k in "ASDFGHJKL"] + [(1, ": ;"), (1, "\" '"), (1.75, "return>")],
        [(2.25, "shift<")] + [(1, k) for k in "ZXCVBNM"] + [(1, "< ,"), (1, "> ."), (1, "? /"), (2.25, "shift>")],
        [(1, "fn<"), (1, "control<"), (1, "option<"), (1.25, "command<"), (5, ""), (1.25, "command>"), (1, "option>"),
         (1, "\u25c2v"), (1, "\u25b4\u25be"), (1, "\u25b8v")],
    ]
    out, back = [], D - MARGIN
    for r, row in enumerate(rows):
        pitch = FN if r == 0 else UNIT
        x, depth = MARGIN, pitch - GAP
        for units, name in row:
            w = units * UNIT - GAP
            half = (depth - 0.9) / 2
            if name == "\u25b4\u25be":
                out += [(x, back - half, w, half, "\u25b4"), (x, back - depth, w, half, "\u25be")]
            elif r == 5 and name.endswith("v"):
                out.append((x, back - depth, w, half, name[0]))
            else:
                out.append((x, back - depth, w, depth, name))
            x += units * UNIT
        back -= pitch
    return out


def main():
    from PIL import Image, ImageDraw, ImageFont
    k = 16  # pixels a millimetre
    img = Image.new("RGB", (round(W * k), round(D * k)))
    draw = ImageDraw.Draw(img)
    faces = {}

    def face(mm):
        if mm not in faces:
            faces[mm] = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", round(mm * k))
        return faces[mm]

    def text(x, y, s, mm, anchor):
        draw.text((x * k, (D - y) * k), s, font=face(mm), fill=(255, 0, 0), anchor=anchor)

    for x, y, w, d, name in keys():
        g = 0.38
        draw.rounded_rectangle([(x - g) * k, (D - y - d - g) * k, (x + w + g) * k, (D - y + g) * k], (1.9 if d > 9 else 1.5) * k, fill=(0, 255, 0))
    for x, y, w, d, name in keys():
        cx, cy = x + w / 2, y + d / 2
        if name in ("\u25c2", "\u25b8", "\u25b4", "\u25be"):
            t = 1.0
            way = {"\u25c2": (-1, 0), "\u25b8": (1, 0), "\u25b4": (0, 1), "\u25be": (0, -1)}[name]
            pts = [(cx + way[0] * t, cy + way[1] * t), (cx - way[0] * t * 0.7 + way[1] * t, cy - way[1] * t * 0.7 + way[0] * t),
                   (cx - way[0] * t * 0.7 - way[1] * t, cy - way[1] * t * 0.7 - way[0] * t)]
            draw.polygon([(px * k, (D - py) * k) for px, py in pts], fill=(255, 0, 0))
        elif len(name) == 1:
            text(cx, cy, name, 5.4, "mm")
        elif len(name) == 3 and name[1] == " ":
            text(cx, cy + 3.0, name[0], 4.0, "mm")
            text(cx, cy - 3.0, name[2], 4.0, "mm")
        elif name.endswith("<"):
            text(x + 1.6, y + 2.0, name[:-1], 2.7, "ls")
        elif name.endswith(">"):
            text(x + w - 1.6, y + 2.0, name[:-1], 2.7, "rs")
        elif name == "esc":
            text(x + 1.6, y + 2.0, name, 2.7, "ls")
        elif name:
            text(cx, cy, name, 2.7, "mm")
    img.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "keyboard_map.png"), optimize=True)


if __name__ == "__main__":
    main()
