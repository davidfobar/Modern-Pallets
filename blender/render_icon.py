"""Render the pallet machine's icon (graphics/icons/pallet-machine.png) from
pallet-dock.blend.

Two steps, both with this file:

  blender -b blender/pallet-dock.blend --python blender/render_icon.py -- <render.png>
  python3 blender/render_icon.py <render.png>

The first renders a 512 px Cycles image of the dock's forklift and the pallet
it carries, on its own (the rest of the dock is hidden; the .blend is not
saved). The whole 3x6 dock shrinks to an unreadable strip at icon sizes, the
forklift with its load still reads at 32 px. The second crops and centres the
render and writes a 64 px icon with its mipmaps (64, 32, 16, 8 side by side,
120x64), the same layout as graphics/icons/pallet.png. It also writes the
Pallets crafting-menu tab icon (graphics/item-group/pallets.png): the same
picture at 128 px plus a 64 px mipmap (192x128), like vanilla's tab icons.
"""
import math
import os
import sys

SIZE = 512
SAMPLES = 128
YAW, ELEVATION = 240, 35          # camera: degrees; forks and pallet face the viewer
SUN_TILT = 30                     # degrees from straight down
MARGIN = 0.03                     # empty border, as a fraction of the icon
MIPS = (64, 32, 16, 8)
GROUP_MIPS = (128, 64)
MOD_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(MOD_DIR, "graphics", "icons", "pallet-machine.png")
GROUP_OUT = os.path.join(MOD_DIR, "graphics", "item-group", "pallets.png")


def shown(name):
    """The forklift (fl_*) and the pallet on its forks (FKP_*)."""
    return name.startswith("fl_") or name.startswith("FKP_")


def render(out):
    import bpy
    from mathutils import Vector

    sc = bpy.context.scene
    for o in bpy.data.objects:
        if o.type == "MESH":
            o.hide_render = not shown(o.name)
            o.visible_camera = True
            o.visible_shadow = True

    bpy.data.objects["Sun"].rotation_euler.x = math.radians(SUN_TILT)
    bpy.data.objects["DockRoot"].rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()

    pts = []
    for o in bpy.data.objects:
        if o.type == "MESH" and shown(o.name):
            pts += [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    target = (lo + hi) / 2

    cam = sc.camera
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = (hi - lo).length * 1.1  # generous; post() crops
    cam.data.sensor_fit = "AUTO"
    y, e = math.radians(YAW), math.radians(ELEVATION)
    cam.location = target + Vector((math.sin(y) * math.cos(e), -math.cos(y) * math.cos(e), math.sin(e))) * 20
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
    l, t, rr, bb = im.getchannel("A").getbbox()
    if l == 0 or t == 0 or rr == im.width or bb == im.height:
        print("WARNING: the picture touches the edge of the render", (l, t, rr, bb))
    im = im.crop((l, t, rr, bb))
    side = max(im.size)
    side += 2 * int(side * MARGIN)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.alpha_composite(im, ((side - im.width) // 2, (side - im.height) // 2))

    write_mips(square, MIPS, OUT)
    write_mips(square, GROUP_MIPS, GROUP_OUT)


def write_mips(square, sizes, out):
    """Writes the picture at each size, side by side, largest first."""
    from PIL import Image

    sheet = Image.new("RGBA", (sum(sizes), sizes[0]), (0, 0, 0, 0))
    x = 0
    for size in sizes:
        sheet.alpha_composite(square.resize((size, size), Image.LANCZOS), (x, 0))
        x += size
    os.makedirs(os.path.dirname(out), exist_ok=True)
    sheet.save(out, optimize=True)
    print("wrote", os.path.normpath(out))


if __name__ == "__main__":
    if "--" in sys.argv:
        render(sys.argv[sys.argv.index("--") + 1])
    else:
        post(sys.argv[1])
