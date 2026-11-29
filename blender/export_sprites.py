"""Crop the Blender renders into the mod's sprite files and print their shifts.

Usage: python3 export_sprites.py <render_dir>

<render_dir> holds north.png, north-shadow.png, east.png and east-shadow.png
rendered from pallet-dock.blend at 64 px per tile. CANVAS must match the
canvases used for those renders: the ground point (in tiles, Blender axes,
+y = north) at the centre of each image.
"""
import os
import sys

from PIL import Image

CANVAS = {"north": (1.5, 1.25), "east": (1.5, 0.75)}
PX_PER_TILE = 64
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "graphics", "entity", "pallet-machine")


def even_box(box, size):
    """Grow a bbox by a pixel where needed so both sides are even."""
    l, t, r, b = box
    if (r - l) % 2:
        if r < size[0]:
            r += 1
        else:
            l -= 1
    if (b - t) % 2:
        if b < size[1]:
            b += 1
        else:
            t -= 1
    return l, t, r, b


def export(src_dir, view, suffix, shadow):
    im = Image.open(os.path.join(src_dir, f"{view}{suffix}.png")).convert("RGBA")
    alpha = im.getchannel("A")
    if shadow:
        # Factorio shadows: black, the darkness lives in alpha. The shadow
        # catcher leaves a faint (alpha 2-6) haze over the whole ground; drop it.
        alpha = alpha.point(lambda a: 0 if a < 10 else a)
        im = Image.merge("RGBA", (*[Image.new("L", im.size, 0)] * 3, alpha))
    box = even_box(alpha.getbbox(), im.size)
    l, t, r, b = box
    if l <= 0 or t <= 0 or r >= im.width or b >= im.height:
        print(f"WARNING: {view}{suffix} touches the canvas edge {box} {im.size}")
    cx, cy = CANVAS[view]
    shift_x = ((l + r) / 2 - im.width / 2) / PX_PER_TILE + cx
    shift_y = ((t + b) / 2 - im.height / 2) / PX_PER_TILE - cy
    out = im.crop(box)
    out.save(os.path.join(OUT, f"{view}{suffix}.png"), optimize=True)
    print(f"{view}{suffix}: width = {out.width}, height = {out.height}, shift = {{ {shift_x:g}, {shift_y:g} }}")


def main():
    src = sys.argv[1]
    for view in CANVAS:
        export(src, view, "", False)
        export(src, view, "-shadow", True)


if __name__ == "__main__":
    main()
