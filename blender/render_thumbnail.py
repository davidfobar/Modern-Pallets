"""Render the mod's thumbnail.png (144x144) from pallet-dock.blend.

Two steps, both with this file:

  blender -b blender/pallet-dock.blend --python blender/render_thumbnail.py -- <render.png>
  python3 blender/render_thumbnail.py <render.png>

The first renders a 576 px Cycles image (the .blend is not saved). The
second clips the shadow catcher's faint haze, centres the picture, adds the
pallet icon (graphics/icons/pallet.png) in the empty lower-left corner and
writes thumbnail.png at 144 px. Rerun the second step after changing the
icon. It also writes the Pallets technology icon
(graphics/technology/pallets.png, 256 px): the same picture without the
pallet icon, which is too small to scale up that far.

The view is a 3/4 perspective of the dock turned as in the east sprite (canopy
at the back), with the sun raised to 60 degrees so the lamp posts' shadows
stay short. The sprites use 40 degrees; this only changes the thumbnail.
"""
import math
import os
import sys

SIZE = 576
SAMPLES = 128
YAW, ELEVATION, DISTANCE = 30, 42, 9.6  # camera: degrees, degrees, metres
DOCK_ROTATION = 90                      # same as the east sprite
AIM_OFFSET = (0.5, -0.2)                # nudges the aim so the shadow fits
SUN_TILT = 30                           # degrees from straight down
THUMB = 144
MOD_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(MOD_DIR, "thumbnail.png")
ICON = os.path.join(MOD_DIR, "graphics", "icons", "pallet.png")
TECH_OUT = os.path.join(MOD_DIR, "graphics", "technology", "pallets.png")
TECH_SIZE = 256
ICON_MARGIN = 4  # px from the thumbnail's edges
ICON_GAP = 3     # px of clear space between the icon and the dock or its shadow


def render(out):
    import bpy
    from mathutils import Vector

    sc = bpy.context.scene
    for o in bpy.data.objects:
        if o.type == "MESH" and o.name != "ShadowCatcher":
            o.visible_camera = True
            o.visible_shadow = True
            o.hide_render = False
    catcher = bpy.data.objects.get("ShadowCatcher")
    if catcher:
        catcher.is_shadow_catcher = True
        catcher.hide_render = False

    bpy.data.objects["Sun"].rotation_euler.x = math.radians(SUN_TILT)
    bpy.data.objects["DockRoot"].rotation_euler = (0, 0, math.radians(DOCK_ROTATION))
    bpy.context.view_layer.update()

    pts = []
    for o in bpy.data.objects:
        if o.type == "MESH" and o.name != "ShadowCatcher" and o.visible_get():
            pts += [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    target = (lo + hi) / 2
    target.z = (lo.z + hi.z) * 0.35
    target.x += AIM_OFFSET[0]
    target.y += AIM_OFFSET[1]

    cam = sc.camera
    cam.data.type = "PERSP"
    cam.data.lens = 50
    cam.data.sensor_fit = "AUTO"
    y, e = math.radians(YAW), math.radians(ELEVATION)
    cam.location = target + Vector((math.sin(y) * math.cos(e), -math.cos(y) * math.cos(e), math.sin(e))) * DISTANCE
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()

    r = sc.render
    r.engine = "CYCLES"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    r.resolution_x = r.resolution_y = SIZE
    r.resolution_percentage = 100
    r.pixel_aspect_x = r.pixel_aspect_y = 1
    r.film_transparent = True
    r.image_settings.file_format = "PNG"
    r.image_settings.color_mode = "RGBA"
    r.filepath = out
    bpy.ops.render.render(write_still=True)


def post(src):
    from PIL import Image

    im = Image.open(src).convert("RGBA")
    r, g, b, a = im.split()
    # The shadow catcher leaves an alpha 2-6 haze over the whole ground.
    a = a.point(lambda v: 0 if v < 10 else v)
    im = Image.merge("RGBA", (r, g, b, a))
    l, t, rr, bb = a.getbbox()
    if l == 0 or t == 0 or rr == im.width or bb == im.height:
        print("WARNING: the picture touches the edge of the render", (l, t, rr, bb))
    side = max(rr - l, bb - t)
    side += 2 * int(side * 0.04)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.alpha_composite(im.crop((l, t, rr, bb)), ((side - (rr - l)) // 2, (side - (bb - t)) // 2))
    thumb = square.resize((THUMB, THUMB), Image.LANCZOS)
    add_icon(thumb)
    thumb.save(OUT, optimize=True)
    print("wrote", os.path.normpath(OUT))

    os.makedirs(os.path.dirname(TECH_OUT), exist_ok=True)
    square.resize((TECH_SIZE, TECH_SIZE), Image.LANCZOS).save(TECH_OUT, optimize=True)
    print("wrote", os.path.normpath(TECH_OUT))


def add_icon(thumb):
    """Draws the pallet icon in the lower-left corner, as big as fits (up to
    its own size) without touching the dock or its shadow."""
    from PIL import Image

    icon = Image.open(ICON).convert("RGBA")
    # Factorio icons may hold mipmaps side by side; the first square is the
    # full-size one.
    icon = icon.crop((0, 0, icon.height, icon.height))
    icon = icon.crop(icon.getchannel("A").getbbox())

    alpha = thumb.getchannel("A")
    for percent in range(100, 29, -5):
        w = round(icon.width * percent / 100)
        h = round(icon.height * percent / 100)
        left, bottom = ICON_MARGIN, THUMB - ICON_MARGIN
        clear = (0, bottom - h - ICON_GAP, left + w + ICON_GAP, THUMB)
        if max(alpha.crop(clear).getdata()) < 10:
            scaled = icon if percent == 100 else icon.resize((w, h), Image.LANCZOS)
            thumb.alpha_composite(scaled, (left, bottom - h))
            print(f"pallet icon: {w}x{h} px ({percent}%)")
            return
    print("WARNING: no room for the pallet icon in the lower-left corner")


if __name__ == "__main__":
    if "--" in sys.argv:
        render(sys.argv[sys.argv.index("--") + 1])
    else:
        post(sys.argv[1])
