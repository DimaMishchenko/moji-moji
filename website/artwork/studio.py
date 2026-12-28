import argparse
import bpy
import sys
from math import cos, sin, pi, radians
from pathlib import Path
from mathutils import Vector

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--width", type=int, default=2000)
parser.add_argument("--samples", type=int, default=44)
parser.add_argument("--out", default="tmp/scenes/laptop")
parser.add_argument("--cpu", action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
out = root / args.out
out.mkdir(exist_ok=True, parents=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = args.samples
scene.cycles.max_bounces = 3
scene.cycles.diffuse_bounces = 1
scene.cycles.glossy_bounces = 2
scene.cycles.use_denoising = True
scene.cycles.sample_clamp_indirect = 4
scene.render.filter_size = 1.15
scene.render.dither_intensity = 0.45
scene.cycles.use_adaptive_sampling = False
scene.cycles.seed = 123
scene.render.use_persistent_data = True
scene.render.resolution_percentage = 100
scene.render.resolution_x = args.width
scene.render.resolution_y = int(args.width * 0.88) // 2 * 2
scene.render.image_settings.file_format = "PNG"
scene.render.film_transparent = True
scene.render.image_settings.color_mode = "RGBA"
scene.render.image_settings.compression = 7
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"
scene.world = bpy.data.worlds.new("Stage")
scene.world.color = (0.33, 0.365, 0.412)
if not args.cpu:
    hardware = bpy.context.preferences.addons["cycles"].preferences
    hardware.compute_device_type = "METAL"
    hardware.refresh_devices()
    for device in hardware.devices:
        device.use = device.type == "METAL"
    scene.cycles.device = "GPU"


def finish(name, rgb, roughness, metallic=0, grain=0, clear=0):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    link = material.node_tree.links.new
    shader = nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Coat Weight"].default_value = clear
    shader.inputs["Coat Roughness"].default_value = 0.18
    if grain:
        texture = nodes.new("ShaderNodeTexNoise")
        texture.inputs["Scale"].default_value = 120
        texture.inputs["Detail"].default_value = 2
        link(nodes.new("ShaderNodeTexCoord").outputs["Object"], texture.inputs["Vector"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = 0.003
        link(texture.outputs["Fac"], bump.inputs["Height"])
        link(bump.outputs["Normal"], shader.inputs["Normal"])
    return material


def light_material(name, rgb, power):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    shader = nodes.new("ShaderNodeEmission")
    shader.inputs[0].default_value = (*rgb, 1)
    shader.inputs[1].default_value = power
    material.node_tree.links.new(shader.outputs[0], nodes["Material Output"].inputs[0])
    return material


def panorama():
    m = light_material("Sierra", (1, 1, 1), 1.00)
    nodes = m.node_tree.nodes
    image = nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(root / "assets/studio/valley.webp"))
    m.node_tree.links.new(image.outputs["Color"], nodes["Emission"].inputs["Color"])
    return m


metal = finish("Silver", (0.53, 0.534, 0.55), 0.279, 0.883, 0.014)
highlight = finish("Cut aluminium", (0.74, 0.74, 0.76), 0.19, 0.93)
groove = finish("Seam", (0.006, 0.006, 0.007), 0.48, 0.4)
black = finish("Graphite", (0.012, 0.012, 0.014), 0.4, 0.34, 0.17)
glass = finish("Optical glass", (0.0028, 0.003, 0.0035), 0.12, 0.55, clear=0.1)
sensor = finish("Glass element", (0.013, 0.008, 0.055), 0.09, 0.77, clear=0.69)
pad = finish("Trackpad", (0.37, 0.382, 0.397), 0.328, 0.57, 0.018)
legend = light_material("Legends", (0.9, 0.931, 1), 1.1)
rim = light_material("Key rims", (0.55, 0.7, 0.98), 0.039)
cap = finish("Keycaps", (0.009, 0.009, 0.012), 0.42, 0.24, 0.029)
screen = panorama()


def attach(ob, position, parent=None):
    scene.collection.objects.link(ob)
    ob.parent = parent
    ob.location = position
    return ob


def anchor(name, position, parent=None):
    return attach(bpy.data.objects.new(name, None), position, parent)


def mesh(name, verts, faces, material, position, parent):
    geo = bpy.data.meshes.new(name)
    geo.from_pydata(verts, [], faces)
    geo.update()
    geo.materials.append(material)
    return attach(bpy.data.objects.new(name, geo), position, parent)


def contour(width, height, radius, z, count=10):
    points = []
    for corner, (x, y) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
        for i in range(count + 1):
            angle = (corner + i / count) * pi / 2
            points.append(
                (
                    x * (width / 2 - radius) + radius * cos(angle),
                    y * (height / 2 - radius) + radius * sin(angle),
                    z,
                )
            )
    return points


def profile(name, loc, w, h, radius, rings, material, parent=None, count=10):
    verts, faces = [], []
    n = 4 * (count + 1)
    for dz, inset in rings:
        offset = len(verts)
        verts.extend(contour(w - 2 * inset, h - 2 * inset, radius - inset, dz, count))
        if offset:
            for i in range(n):
                j = (i + 1) % n
                faces.append((offset - n + i, offset - n + j, offset + j, offset + i))
    faces.append(tuple(reversed(range(n))))
    faces.append(tuple(range(len(verts) - n, len(verts))))
    ob = mesh(name, verts, faces, material, loc, parent)
    for face in ob.data.polygons[:-2]:
        face.use_smooth = True
    return ob


def slab(name, loc, w, h, r, depth, bevel, material, parent=None, count=10):
    rings = []
    for i in range(5):
        a = i * pi / 8
        rings.append((-depth / 2 + bevel * (1 - cos(a)), bevel * (1 - sin(a))))
    rings += [(-z, d) for z, d in rings[::-1]]
    return profile(name, loc, w, h, r, rings, material, parent, count)


def vertical(name, loc, w, h, radius, depth, bevel, material, parent=None):
    ob = slab(name, loc, w, h, radius, depth, bevel, material, parent, 18)
    ob.rotation_euler.x = pi / 2
    return ob


def boxlamp(name, xyz, aim, size, height, color, watts, specular=1):
    light = bpy.data.lights.new(name, "AREA")
    ob = attach(bpy.data.objects.new(name, light), xyz)
    light.shape = "RECTANGLE"
    light.size = size
    light.size_y = height
    light.color = color
    light.energy = watts
    light.specular_factor = specular
    ob.rotation_euler = (Vector(aim) - Vector(xyz)).to_track_quat("-Z", "Y").to_euler()
    return ob


def group_key(parent, x, y, width, height=1.625):
    block = anchor("Key", (x, y, 1.06), parent)
    profile(
        "Key",
        (0, 0, 0),
        width,
        height,
        0.188,
        [
            (-0.11, 0.046),
            (-0.084, 0.008),
            (-0.048, 0.002),
            (0.016, 0),
            (0.09, 0.013),
            (0.123, 0.025),
            (0.14, 0.041),
            (0.15, 0.06),
            (0.153, 0.09),
            (0.15, 0.129),
            (0.142, 0.179),
        ],
        cap,
        block,
        5,
    )
    slab("Backlight", (0, 0, -0.071), width + 0.01, height + 0.01, 0.21, 0.03, 0.008, rim, block, 4)
    return block


def add_text(group, label, x, y, height, font=None):
    glyph = bpy.data.curves.new("Label", "FONT")
    glyph.body = label
    glyph.font = font or sans
    glyph.align_x = "CENTER"
    glyph.align_y = "CENTER"
    glyph.size = height
    glyph.resolution_u = 5
    glyph.materials.append(legend)
    return attach(bpy.data.objects.new("Legend", glyph), (x, y, 0.158), group)


def monitor(arm):
    vertical("Enclosure", (0, 0.243, 12.16), 35.57, 24.53, 1.36, 0.43, 0.117, metal, arm)
    vertical("Polished rim", (0, 0.029, 12.16), 35.457, 24.414, 1.307, 0.087, 0.033, highlight, arm)
    vertical("Gasket", (0, -0.002, 12.16), 35.418, 24.374, 1.29, 0.109, 0.04, groove, arm)
    vertical("Glass", (0, -0.052, 12.16), 35.285, 24.24, 1.21, 0.04, 0.019, glass, arm)
    width, height = 34.55, 22.35
    center = 12.673
    active = contour(width, height, 0.78, 0, 28)
    verts = [(x, -0.078, center + y) for x, y, z in active]
    lcd = mesh("Display", verts, [tuple(range(len(verts)))], screen, (0, 0, 0), arm)
    uv = lcd.data.uv_layers.new()
    for i, (x, y, z) in enumerate(active):
        uv.data[i].uv = (x / width + 0.5, y / height + 0.5)
    vertical("Notch", (0, -0.099, center + height / 2 - 0.224), 3.397, 0.825, 0.19, 0.021, 0.009, glass, arm)
    for i in range(3):
        size = 0.154 if i == 1 else 0.08
        vertical(
            "Camera",
            (0.32 * (i - 1), -0.118, center + height / 2 - 0.309),
            size,
            size,
            size * 0.499,
            0.019,
            0.008,
            sensor if i == 1 else groove,
            arm,
        )


def chassis(base):
    profile(
        "Bottom shell",
        (0, 0, 0.085),
        35.53,
        24.61,
        1.35,
        [(0, 0.483), (0.043, 0.289), (0.113, 0.149), (0.178, 0.075), (0.278, 0.019), (0.354, 0.009)],
        metal,
        base,
        16,
    )
    slab("Split", (0, 0, 0.466), 35.525, 24.61, 1.35, 0.037, 0.014, groove, base, 18)
    chassis = profile(
        "Keyboard surround",
        (0, 0, 0.46),
        35.58,
        24.68,
        1.38,
        [(0.014, 0.021), (0.045, 0), (0.557, 0), (0.59, 0.005), (0.619, 0.033), (0.628, 0.076)],
        metal,
        base,
        18,
    )
    cutter = slab("Cutout", (0, -12.595, 1.221), 7.92, 1.374, 0.61, 1.18, 0.337, metal, base, 12)
    mod = chassis.modifiers.new("Opening lip", "BOOLEAN")
    mod.object = cutter
    mod.operation = "DIFFERENCE"
    bpy.context.view_layer.objects.active = chassis
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter, do_unlink=True)
    slab("Recess", (0, -6.196, 1.089), 16.08, 9.97, 0.576, 0.01, 0.004, groove, base)
    slab("Trackpad", (0, -6.196, 1.101), 15.985, 9.875, 0.54, 0.028, 0.012, pad, base)
    slab("Keyboard", (0, 5.313, 1.088), 28.36, 11.195, 0.318, 0.08, 0.031, groove, base)
    slab("Clutch", (0, 11.86, 1.094), 31.74, 0.61, 0.255, 0.24, 0.113, black, base)
    for side in [-1, 1]:
        slab("Foot", (side * 14, -10, 0.055), 1.92, 1.92, 0.955, 0.11, 0.041, black, base)
        slab("Foot", (side * 14, 10, 0.055), 1.92, 1.92, 0.955, 0.11, 0.041, black, base)
        dots, faces = [], []
        for j in range(84):
            for k in range(12):
                x = side * (15.12 + 0.123 * (k + 0.5 * (j % 2)))
                y = 0.08 + j * 0.128
                faces.append(tuple(range(len(dots), len(dots) + 8)))
                for a in range(8):
                    angle = a * pi / 4
                    dots.append((x + cos(angle) * 0.043, y + sin(angle) * 0.043, 1.091))
        mesh("Speakers", dots, faces, groove, (0, 0, 0), base)
        for y, length, height in [(9.7, 1.68, 0.37), (7.7, 1.04, 0.35), (5.24, 2.98, 0.18)]:
            port = vertical("Port", (side * 17.79, y, 0.713), length, height, height * 0.42, 0.036, 0.015, groove, base)
            port.rotation_euler.z = pi / 2
            if y > 6:
                tongue = vertical("Connector", (side * 17.808, y, 0.713), 0.69 * length, 0.07, 0.03, 0.012, 0.005, pad, base)
                tongue.rotation_euler.z = pi / 2
    for i, row in enumerate(
        [
            ["esc", "☼", "☀", "▥", "⌕", "♩", "☾", "◀", "▶", "▶▶", "◁", "◀", "◀◀", "◉"],
            list("`1234567890-=") + ["delete"],
            ["tab"] + list("QWERTYUIOP[]\\"),
            ["caps lock"] + list("ASDFGHJKL;'") + ["return"],
            ["shift"] + list("ZXCVBNM,./") + ["shift"],
            ["fn", "control", "option", "command", "", "command", "option", "◀", "▲", "▶"],
        ]
    ):
        widths = [
            [1.5] + [1] * 12 + [1.5],
            [1] * 13 + [2],
            [1.5] + [1] * 12 + [1.5],
            [1.75] + [1] * 11 + [2.25],
            [2.25] + [1] * 10 + [2.75],
            [1, 1, 1, 1.25, 5.5, 1.25, 1, 1, 1, 1],
        ][i]
        x = -13.99
        for txt, u in zip(row, widths):
            w = u * 27.98 / 15
            key = group_key(base, x + w / 2, 9.92 - 1.855 * i, w - 0.222)
            if txt:
                add_text(key, txt, 0, -0.293 if len(txt) > 1 else 0, 0.28 if len(txt) > 1 else 0.53)
                if txt in ("control", "command", "option"):
                    add_text(
                        key,
                        {"control": "⌃", "command": "⌘", "option": "⌥"}[txt],
                        w / 2 - 0.475,
                        0.369,
                        0.47,
                        symbols,
                    )
            x += w


sans = bpy.data.fonts.load("/System/Library/Fonts/Helvetica.ttc")
symbols = bpy.data.fonts.load("/System/Library/Fonts/Apple Symbols.ttf")
camera = attach(bpy.data.objects.new("Camera", bpy.data.cameras.new("Cinema")), (0, 0, 0))
scene.camera = camera
camera.data.clip_start = 0.1
camera.data.clip_end = 1600


def look(pos, focus, lens):
    camera.location = pos
    camera.rotation_euler = (Vector(focus) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
    camera.data.lens = lens


def opening():
    base = anchor("Computer", (0, 0, 0))
    chassis(base)
    arm = anchor("Hinge", (0, 11.975, 1.185), base)
    monitor(arm)
    boxlamp("Reflected light", (30, -10, -14), (0, -6, 0), 52, 4.2, (0.65, 0.73, 1), 1490)
    boxlamp("Door", (-23, 30, 8), (0, -2, 0), 7, 18, (0.93, 0.98, 1), 1530)
    boxlamp("Horizon", (0, 32, 14), (0, 0, 5), 56, 2.45, (0.65, 0.78, 1), 2700)
    boxlamp("Trace", (0, -28, 43), (0, 0, 0), 56, 9.2, (0.95, 0.97, 1), 6200)
    boxlamp("West", (-33, -9, 12), (-10, 1, 2), 3, 34, (0.70, 0.82, 1), 1850)
    boxlamp("East", (35, 1, 12), (10, 0, 2), 22, 3.9, (1, 0.80, 0.69), 2550)
    boxlamp("Ledge", (6, -47, 1.3), (0, -9, 0.45), 56, 4, (0.81, 0.90, 1), 1590)
    boxlamp("Front bright", (-18, -31, 2.1), (0, -11, 0.5), 12, 1.7, (0.96, 0.99, 1), 525)
    boxlamp("Front warm", (22, -29, 3.8), (0, -11, 0.5), 3, 11, (1, 0.73, 0.65), 545)
    boxlamp("North", (0, 8, 36), (0, 3, 7), 43, 25, (0.73, 0.83, 1), 1120)
    boxlamp("Arc", (-22, 6, 36), (-16, 6, 10), 3, 21, (0.74, 0.84, 1), 1030)

    arm.rotation_euler.x = radians(-12)
    base.rotation_euler.z = radians(-22)
    look((9, -139, 12.4 + 139 * sin(radians(13))), (1.8, 0, 12.4), 109)
    camera.rotation_euler.rotate_axis('Z', radians(-7))


opening()
scene.render.filepath = str(out / "laptop.png")
bpy.ops.render.render(write_still=True)
