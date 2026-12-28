"""Render the original Opening Library cover. Blender 4.3+, Cycles."""

import bpy
import sys
from mathutils import Vector
from math import cos, sin, pi

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
size = int(argv[0]) if argv else 850
quality = int(argv[1]) if len(argv) > 1 else 8
output = argv[2] if len(argv) > 2 else "cover.png"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = quality
scene.cycles.use_denoising = False
scene.cycles.max_bounces = 6
scene.cycles.transparent_max_bounces = 3
scene.render.resolution_x = size
scene.render.resolution_y = round(size * 0.432)
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "WEBP" if output.endswith("webp") else "PNG"
scene.render.image_settings.quality = 94
scene.cycles.sample_clamp_indirect = 4
scene.cycles.sample_clamp_direct = 12
scene.cycles.adaptive_threshold = 0.009
scene.render.image_settings.color_mode = "RGB"
scene.render.filepath = output
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = -0.5
scene.world = bpy.data.worlds.new("Studio")
scene.world.use_nodes = True
scene.world.node_tree.nodes.get("Background").inputs[0].default_value = (0.021, 0.035, 0.058, 1)


def mat(name, color, rough=0.4, metal=0, noise=0, coat=0.13):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nd = m.node_tree.nodes
    p = nd.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.18
    if noise:
        n = nd.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = noise
        n.inputs["Detail"].default_value = 3
        n.inputs["Roughness"].default_value = 0.62
        c = nd.new("ShaderNodeTexCoord")
        m.node_tree.links.new(c.outputs["Object"], n.inputs["Vector"])
        b = nd.new("ShaderNodeBump")
        b.inputs["Strength"].default_value = 0.17
        b.inputs["Distance"].default_value = 0.005
        m.node_tree.links.new(n.outputs["Fac"], b.inputs["Height"])
        m.node_tree.links.new(b.outputs[0], p.inputs["Normal"])
    return m


white = mat("Alabaster", (0.84, 0.819, 0.74), 0.31, 0.1, 90)
ink = mat("Obsidian", (0.023, 0.034, 0.05), 0.28, 0.22, 120, 0.25)
cyan = mat("Teal enamel", (0.004, 0.28, 0.45), 0.22, 0.52, 150)
edge = mat("Satin brass", (0.52, 0.32, 0.105), 0.27, 0.72, 120)
light = mat("Smoky silver", (0.13, 0.174, 0.21), 0.29, 0.34, 80)
dark = mat("Black marble", (0.018, 0.028, 0.044), 0.26, 0.2, 65)


def mesh(name, verts, faces, material, bevel=0, smooth=False):
    d = bpy.data.meshes.new(name)
    d.from_pydata(verts, [], faces)
    d.update()
    d.materials.append(material)
    o = bpy.data.objects.new(name, d)
    bpy.context.collection.objects.link(o)
    if bevel:
        mod = o.modifiers.new("Polished edges", "BEVEL")
        mod.width = bevel
        mod.segments = 4
        mod.harden_normals = True
        o.modifiers.new("Normals", "WEIGHTED_NORMAL")
    if smooth:
        for f in d.polygons:
            f.use_smooth = True
    return o


def box(name, loc, size, material, bevel=0.01, phi=0):
    x, y, z = (s / 2 for s in size)
    o = mesh(
        name,
        [
            (-x, -y, -z),
            (x, -y, -z),
            (x, y, -z),
            (-x, y, -z),
            (-x, -y, z),
            (x, -y, z),
            (x, y, z),
            (-x, y, z),
        ],
        [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)],
        material,
        bevel,
    )
    o.location = loc
    o.rotation_euler[2] = phi
    return o


def spin(name, pos, points, material, w=1, h=1, sub=2):
    N = 96
    vs = []
    fs = []
    for i, (r, z) in enumerate(points):
        for j in range(N):
            a = j * 2 * pi / N
            vs.append((w * r * cos(a), w * r * sin(a), h * z))
            if i:
                u = (i - 1) * N + j
                v = (i - 1) * N + (j + 1) % N
                fs.append((u, v, v + N, u + N))
    o = mesh(name, vs, fs, material, smooth=True)
    o.location = pos
    if sub:
        mod = o.modifiers.new("Turned profile", "SUBSURF")
        mod.levels = 1
        mod.render_levels = sub
    return o


foot = [
    (0.001, 0),
    (0.33, 0),
    (0.392, 0.008),
    (0.398, 0.024),
    (0.398, 0.055),
    (0.395, 0.071),
    (0.372, 0.08),
    (0.392, 0.091),
    (0.419, 0.115),
    (0.418, 0.17),
    (0.397, 0.201),
    (0.358, 0.244),
    (0.322, 0.264),
    (0.302, 0.278),
    (0.293, 0.296),
    (0.295, 0.305),
    (0.326, 0.312),
    (0.337, 0.331),
    (0.32, 0.354),
    (0.282, 0.365),
    (0.269, 0.37),
    (0.25, 0.406),
]


def stem(z):
    return [
        (0.222, z * 0.21 + 0.31),
        (0.177, z * 0.52 + 0.17),
        (0.141, z * 0.79 + 0.06),
        (0.148, z - 0.094),
        (0.17, z - 0.033),
        (0.189, z - 0.03),
        (0.223, z - 0.014),
        (0.234, z + 0.006),
        (0.231, z + 0.022),
        (0.184, z + 0.033),
        (0.169, z + 0.041),
        (0.168, z + 0.058),
        (0.212, z + 0.071),
        (0.253, z + 0.091),
        (0.276, z + 0.112),
        (0.277, z + 0.138),
        (0.26, z + 0.153),
        (0.195, z + 0.163),
        (0.181, z + 0.176),
    ]


def sphere(pos, x, z, r, m, k=1):
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=64, ring_count=32, radius=r, location=(pos[0] + x, pos[1], z + pos[2])
    )
    o = bpy.context.object
    o.scale.z = k
    o.data.materials.append(m)
    for f in o.data.polygons:
        f.use_smooth = True


def piece(what, x, y, m, s=1, angle=0):
    p = (x, y, 0.004)
    if what == "king":
        outline = (
            foot
            + stem(1.32)
            + [
                (0.158, 1.53),
                (0.158, 1.548),
                (0.199, 1.56),
                (0.21, 1.57),
                (0.214, 1.63),
                (0.255, 1.735),
                (0.303, 1.82),
                (0.314, 1.841),
                (0.304, 1.865),
                (0.271, 1.881),
                (0.175, 1.885),
                (0.159, 1.93),
                (0.131, 1.961),
                (0.096, 1.967),
                (0.1, 1.99),
                (0.116, 1.996),
                (0.116, 2.03),
                (0.001, 2.04),
            ]
        )
        spin(what, p, outline, m, s, s)
        coords = [
            (-0.065, 2.015),
            (0.065, 2.015),
            (0.061, 2.163),
            (0.197, 2.154),
            (0.197, 2.284),
            (0.061, 2.273),
            (0.07, 2.407),
            (-0.07, 2.407),
            (-0.061, 2.273),
            (-0.197, 2.284),
            (-0.197, 2.154),
            (-0.061, 2.163),
        ]
        vs = [(a * s, b * s, c * s) for b in [-0.061, 0.061] for a, c in coords]
        fs = [list(range(12)), list(range(23, 11, -1))] + [
            (j, j + 12, (j + 1) % 12 + 12, (j + 1) % 12) for j in range(12)
        ]
        cr = mesh("Cross", vs, fs, m, 0.014 * s)
        cr.location = p
        cr.rotation_euler.z = angle
        spin(
            "Inlay",
            p,
            [(0.394, 0.031), (0.4, 0.031), (0.4, 0.052), (0.394, 0.052)],
            edge if m == white else cyan,
            s,
            s,
            1,
        )
    if what == "pawn":
        spin(
            what,
            p,
            foot
            + [
                (0.216, 0.53),
                (0.165, 0.77),
                (0.171, 0.88),
                (0.208, 0.892),
                (0.272, 0.928),
                (0.284, 0.967),
                (0.264, 0.989),
                (0.185, 0.996),
                (0.123, 1.029),
                (0.001, 1.03),
            ],
            m,
            s,
            s * 0.88,
        )
        sphere(p, 0, 1.095 * s, 0.254 * s, m)
    if what == "bishop":
        outline = (
            foot
            + stem(1.21)
            + [
                (0.185, 1.412),
                (0.25, 1.43),
                (0.302, 1.533),
                (0.291, 1.62),
                (0.238, 1.766),
                (0.06, 1.944),
                (0.048, 1.98),
                (0.001, 1.984),
            ]
        )
        bishop = spin(what, p, outline, m, s, s)
        blade = box("Mitre", (x + 0.18 * s, y, 1.79 * s), (0.081 * s, 1, 0.716 * s), ink, 0)
        blade.rotation_euler.y = 0.59
        mod = bishop.modifiers.new("Carving", "BOOLEAN")
        mod.object = blade
        mod.operation = "DIFFERENCE"
        blade.hide_render = True
        sphere(p, 0, 1.997 * s, 0.074 * s, m)
    if what == "rook":
        outline = foot + [
            (0.301, 0.412),
            (0.284, 0.545),
            (0.263, 0.825),
            (0.267, 1.042),
            (0.299, 1.085),
            (0.353, 1.125),
            (0.369, 1.148),
            (0.37, 1.209),
            (0.36, 1.214),
            (0.36, 1.222),
            (0.378, 1.235),
            (0.38, 1.31),
            (0.36, 1.324),
            (0.21, 1.324),
            (0.001, 1.324),
        ]
        spin(what, p, outline, m, s, s)
        for j in range(6):
            vs = []
            fs = []
            for i in range(17):
                a = j * pi / 3 + angle + i * (pi / 3 - 0.29) / 16
                vs.extend(
                    [
                        (r * s * cos(a), r * s * sin(a), z * s)
                        for r, z in [(0.38, 1.29), (0.38, 1.475), (0.264, 1.475), (0.264, 1.29)]
                    ]
                )
                if i:
                    q = i * 4
                    fs.extend(
                        [(q - 4 + k, q + k, q + (k + 1) % 4, q - 4 + (k + 1) % 4) for k in range(4)]
                    )
            fs += [(0, 1, 2, 3), (67, 66, 65, 64)]
            tooth = mesh("Crown", vs, fs, m, 0.006 * s)
            tooth.location = p


for x in range(-11, 12):
    for y in range(-6, 16):
        box("Square", (x, y, -0.037), (1, 1, 0.074), light if (x + y) % 2 == 0 else dark, 0.004)
piece("king", 0, 0, white, 1.07, 0.22)
piece("bishop", -2, 1, ink, 1.06)
piece("pawn", 1, 0, ink, 1)
piece("rook", 1, 3, ink, 1.15, 0.15)
piece("pawn", -3, 0, ink, 0.93)

piece("pawn", 2, -1, white, 0.74)
piece("pawn", -4, 3, white, 0.75)


piece("king", 4, 4, ink, 1.13)

piece("pawn", 4, 0, white, 1)


def track(obj, at):
    obj.rotation_euler = (Vector(at) - obj.location).to_track_quat("-Z", "Y").to_euler()


def area(x, y, z, at, energy, col, w, h):
    data = bpy.data.lights.new("Softbox", "AREA")
    data.energy = energy
    data.color = col
    data.shape = "RECTANGLE"
    data.size = w
    data.size_y = h
    o = bpy.data.objects.new("Softbox", data)
    bpy.context.collection.objects.link(o)
    o.location = (x, y, z)
    track(o, at)


area(-2.4, -3.2, 5.4, (0.1, 0, 1), 330, (1, 0.92, 0.78), 2.1, 4.6)
area(2.3, 2, 3.7, (0, 0, 1), 350, (0.035, 0.75, 1), 2.1, 4.2)
area(-3, 2.3, 2.2, (-0.25, 0, 0.7), 155, (0.055, 0.65, 1), 0.7, 3.5)
area(3, -2.5, 2.8, (0, 0.5, 0.7), 30, (0.4, 0.8, 1), 0.37, 3.3)
area(-1.3, -5, 1.5, (1, 0, 1), 45, (0.35, 0.46, 0.57), 0.95, 2.73)
cam = bpy.data.objects.new("Cover", bpy.data.cameras.new("Cover"))
bpy.context.collection.objects.link(cam)
scene.camera = cam
cam.location = (2.7, -8.26, 2.67)
track(cam, (-0.94, 0, 1.21))
cam.data.lens = 45
cam.data.dof.use_dof = True
cam.data.dof.focus_distance = (Vector((0, 0, 1.55)) - cam.location).length
cam.data.dof.aperture_fstop = 0.17
cam.data.dof.aperture_blades = 8
bpy.ops.render.render(write_still=True)
