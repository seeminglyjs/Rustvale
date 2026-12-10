"""소품을 블렌더로 모델링해 렌더한다. build_sprites.py 가 이 렌더를 픽셀 그림으로 줄여 쓴다.

    blender --background --python tools/blender_props.py -- assets/source/own [이름 ...]

만드는 것: cave / cave_1(동굴), rock_0~2(바위), woodpile(장작 패는 곳), stove_on / stove_off(난로).
카메라는 게임과 같은 2:1 등각(수평 45도, 위에서 30도 내려다봄), 직교 투영. 1 단위 = 타일 한 변.
512px 로 렌더해서 8분의 1(64px)로 줄이면 1 단위가 22.6px(타일 마름모 32x16)이 된다.
n x n 칸짜리는 가운데가 원점이고, 줄인 그림의 맨 아래 가운데가 바닥의 아래 꼭짓점이다.
"""
import math
import os
import sys

import bpy
from mathutils import Vector, noise

OUT_DIR = sys.argv[sys.argv.index("--") + 1]
MATS = {}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()


# --- 재질 ---------------------------------------------------------------------

def material(name, build):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 1.0
    build(nt, bsdf)
    return m


def rock_nodes(nt, bsdf):
    n, l = nt.nodes, nt.links
    tex = n.new("ShaderNodeTexNoise")          # 바위마다 얼룩덜룩한 밝기
    tex.inputs["Scale"].default_value = 7.0
    tex.inputs["Detail"].default_value = 6.0
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.3
    ramp.color_ramp.elements[0].color = (0.06, 0.054, 0.05, 1)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (0.26, 0.235, 0.19, 1)
    l.new(tex.outputs["Fac"], ramp.inputs["Fac"])
    geo = n.new("ShaderNodeNewGeometry")       # 위를 보는 면에는 이끼
    sep = n.new("ShaderNodeSeparateXYZ")
    l.new(geo.outputs["Normal"], sep.inputs["Vector"])
    up = n.new("ShaderNodeValToRGB")
    up.color_ramp.elements[0].position = 0.45
    up.color_ramp.elements[1].position = 0.65
    l.new(sep.outputs["Z"], up.inputs["Fac"])
    patch = n.new("ShaderNodeTexNoise")
    patch.inputs["Scale"].default_value = 2.2
    pr = n.new("ShaderNodeValToRGB")
    pr.color_ramp.elements[0].position = 0.44
    pr.color_ramp.elements[1].position = 0.54
    l.new(patch.outputs["Fac"], pr.inputs["Fac"])
    mul = n.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    l.new(up.outputs["Color"], mul.inputs[0])
    l.new(pr.outputs["Color"], mul.inputs[1])
    mix = n.new("ShaderNodeMixRGB")
    mix.inputs["Color2"].default_value = (0.10, 0.21, 0.04, 1)
    l.new(mul.outputs["Value"], mix.inputs["Fac"])
    l.new(ramp.outputs["Color"], mix.inputs["Color1"])
    l.new(mix.outputs["Color"], bsdf.inputs["Base Color"])


def flat(color, emit=0.0):
    def build(nt, bsdf):
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
        if emit:
            bsdf.inputs["Emission Color"].default_value = color
            bsdf.inputs["Emission Strength"].default_value = emit
    return build


def noisy(dark, light, scale, spec=0.0, rough=1.0):
    """두 색 사이를 얼룩덜룩하게 오가는 재질."""
    def build(nt, bsdf):
        tex = nt.nodes.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = scale
        tex.inputs["Detail"].default_value = 5.0
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.32
        ramp.color_ramp.elements[0].color = (*dark, 1)
        ramp.color_ramp.elements[1].position = 0.72
        ramp.color_ramp.elements[1].color = (*light, 1)
        nt.links.new(tex.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Specular IOR Level"].default_value = spec
        bsdf.inputs["Roughness"].default_value = rough
    return build


def M(name):
    """장면마다 새로 만드는 재질."""
    if name not in MATS:
        MATS[name] = {
            "rock": lambda: material("rock", rock_nodes),
            "concrete": lambda: material("concrete", noisy((0.07, 0.07, 0.065), (0.20, 0.195, 0.18), 9.0)),
            "wood": lambda: material("wood", flat((0.20, 0.11, 0.05, 1))),
            "oldwood": lambda: material("oldwood", noisy((0.035, 0.035, 0.025), (0.15, 0.115, 0.07), 16.0)),   # 비바람에 삭은 널
            "soil": lambda: material("soil", noisy((0.035, 0.022, 0.014), (0.10, 0.065, 0.04), 22.0)),
            "herb": lambda: material("herb", noisy((0.04, 0.16, 0.04), (0.20, 0.40, 0.09), 9.0)),
            "sage": lambda: material("sage", noisy((0.10, 0.20, 0.17), (0.26, 0.38, 0.32), 9.0)),          # 잿빛 도는 약초
            "bloom": lambda: material("bloom", flat((0.42, 0.14, 0.80, 1))),                        # 연보라 꽃
            "dried": lambda: material("dried", noisy((0.16, 0.13, 0.05), (0.30, 0.26, 0.10), 12.0)),      # 말린 약초
            "bark": lambda: material("bark", noisy((0.06, 0.035, 0.02), (0.19, 0.11, 0.055), 14.0)),
            "cut": lambda: material("cut", flat((0.30, 0.19, 0.085, 1))),
            "dark": lambda: material("dark", flat((0.0, 0.0, 0.0, 1))),
            "lamp": lambda: material("lamp", flat((1.0, 0.62, 0.2, 1), 4.0)),
            "fire": lambda: material("fire", flat((1.0, 0.28, 0.03, 1), 1.5)),
            "iron": lambda: material("iron", noisy((0.012, 0.012, 0.016), (0.05, 0.05, 0.06), 5.0, spec=0.5, rough=0.5)),
            "rust": lambda: material("rust", noisy((0.10, 0.035, 0.015), (0.25, 0.10, 0.04), 12.0)),
            "steel": lambda: material("steel", flat((0.45, 0.47, 0.5, 1))),
            "water": lambda: material("water", flat((0.10, 0.30, 0.42, 1))),
            "fish": lambda: material("fish", noisy((0.30, 0.36, 0.40), (0.62, 0.68, 0.70), 20.0, spec=0.6, rough=0.4)),
            "pot": lambda: material("pot", noisy((0.05, 0.055, 0.07), (0.20, 0.21, 0.24), 6.0, spec=0.6, rough=0.4)),
            "stew": lambda: material("stew", flat((0.30, 0.12, 0.035, 1))),
            "ember": lambda: material("ember", flat((0.9, 0.22, 0.03, 1), 0.6)),
            "gold": lambda: material("gold", flat((0.70, 0.46, 0.08, 1), 0.08)),
            "copper": lambda: material("copper", flat((0.55, 0.22, 0.08, 1))),
        }[name]()
    return MATS[name]


# --- 모양 ---------------------------------------------------------------------

def rock(loc, scale, seed, sub=2, rough=0.42, mat="rock"):
    """울퉁불퉁하고 각진 바윗덩이."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub, radius=1.0, location=loc)
    o = bpy.context.object
    for v in o.data.vertices:
        k = noise.noise(v.co * 2.1 + Vector((seed * 3.1, seed * 1.7, seed * 2.3)))
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2])) * (1.0 + rough * k)
    o.data.materials.append(M(mat))
    return o


def box(loc, size, mat, rot_z=0.0, rot=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot or (0, 0, rot_z))
    o = bpy.context.object
    o.scale = size
    o.data.materials.append(M(mat))
    return o


def cyl(loc, r, depth, mat, rot=(0, 0, 0), verts=16, cap=None):
    """원기둥. cap 을 주면 양 끝 면만 그 재질로 칠한다 (통나무의 자른 단면)."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    o = bpy.context.object
    o.data.materials.append(M(mat))
    if cap:
        o.data.materials.append(M(cap))
        for p in o.data.polygons:
            if abs(p.normal.z) > 0.9:
                p.material_index = 1
    return o


def cut_away(objects, cutter):
    """objects 에서 cutter 와 겹치는 부분을 파낸다."""
    for o in objects:
        mod = o.modifiers.new("cut", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.object = cutter
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier="cut")
    cutter.hide_render = True


def cut_underground(objects):
    """땅(z=0) 아래로 내려간 부분을 잘라낸다."""
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, -5.0))
    under = bpy.context.object
    under.scale = (10, 10, 10)
    cut_away(objects, under)


def render(name, n=2, ortho=2.8284, look_z=None, sun=4.2, sky=0.22, res=512):
    """n x n 칸의 아래 꼭짓점이 그림 맨 아래 가운데에 오도록 찍는다."""
    scene = bpy.context.scene
    bpy.ops.object.light_add(type="SUN", location=(0, 0, 5))       # 빛: 화면 왼쪽 위에서
    s = bpy.context.object
    s.data.energy = sun
    s.data.angle = math.radians(1)
    s.rotation_euler = Vector((0.45, 1.0, -1.15)).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.62, 0.8, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = sky
    scene.world = world
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    if look_z is None:
        look_z = (32 - 8 * n) / (22.627 * (2.8284 / ortho) * math.cos(math.radians(30)))   # 크게 찍어도 꼭짓점은 제자리
    look = Vector((0, 0, look_z))
    cam.location = (look + Vector((1, -1, 0)).normalized() * 10 * math.cos(math.radians(30))
                    + Vector((0, 0, 10 * math.sin(math.radians(30)))))
    cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = False
    scene.render.film_transparent = True
    scene.render.resolution_x = res      # ortho 를 res / 512 배로 같이 키우면 같은 축척으로 더 넓게 찍힌다
    scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = os.path.join(OUT_DIR, name + "_render.png")
    bpy.ops.render.render(write_still=True)


# --- 소품 ---------------------------------------------------------------------

def cave(variant=0, veins=False):
    """동굴(2x2 칸): 각진 바윗덩이가 겹쳐 솟은 바위산에 굴을 파고 갱목과 등불을 넣는다.
    다른 소품보다 크게 찍는다(ortho 1.9). build_sprites 가 테두리에 맞춰 잘라 쓴다."""
    reset()
    ang = math.radians(36)                       # 굴이 뚫린 방향: 화면 왼쪽 아래 면에서 카메라 쪽으로 돌린 쪽
    d = Vector((math.sin(ang), -math.cos(ang), 0))
    side = Vector((math.cos(ang), math.sin(ang), 0))
    v = variant * 20                              # 모양마다 바위 생김새(씨앗)와 얹힌 덩이 자리를 바꾼다
    m = -1.0 if variant % 2 else 1.0
    rocks = [
        rock((0.0, 0.08, 0.40), (0.66, 0.62, 0.66), 1 + v, rough=0.30),       # 몸통
        rock((-0.10 * m, 0.30, 0.78), (0.40, 0.38, 0.36), 2 + v),             # 뒤 봉우리
        rock((0.38, 0.20, 0.46), (0.40, 0.38, 0.44), 3 + v),                  # 오른쪽 어깨
        rock((-0.52, 0.10, 0.30), (0.34, 0.32, 0.38), 4 + v),                 # 왼쪽 어깨
        rock((0.66, -0.16, 0.18), (0.22, 0.22, 0.26), 5 + v),                 # 입구 오른쪽
        rock((-0.30, -0.62, 0.13), (0.18, 0.18, 0.20), 6 + v),                # 입구 왼쪽
        rock((-0.30 * m, 0.00, 0.80 + 0.06 * variant), (0.26, 0.24, 0.24), 9 + v),   # 위에 얹힌 덩이
        rock((0.20 * m, 0.40, 0.86 - 0.10 * variant), (0.24, 0.24, 0.22), 10 + v),
        rock((-0.62, -0.38, 0.08), (0.12, 0.12, 0.11), 7 + v, sub=1),         # 굴러 나온 돌
        rock((0.62, -0.50, 0.07), (0.11, 0.11, 0.10), 8 + v, sub=1),
    ]
    # 굴: 둥근 천장의 통로를 바위에서 파낸다
    bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=1.0, depth=1.6, location=(0, 0, 0))
    tunnel = bpy.context.object
    tunnel.scale = (0.32, 0.58, 1.0)
    tunnel.rotation_euler = (math.radians(90), 0, 0)
    bpy.ops.object.transform_apply(scale=True, rotation=True)
    tunnel.rotation_euler = (0, 0, ang)          # 길이 방향을 d 에 맞춘다
    tunnel.location = d * 0.62 + Vector((0, 0, 0.08))
    bpy.ops.object.transform_apply(location=True, rotation=True)
    cut_away(rocks, tunnel)
    cut_underground(rocks)
    at = d * -0.05                               # 굴 안쪽을 막는 어둠
    box((at.x, at.y, 0.35), (0.7, 0.5, 0.7), "dark", rot_z=ang)
    for dist, post in ((0.46, 0.07), (0.30, 0.06)):   # 갱목: 굵은 기둥 둘과 들보
        c = d * dist
        for sgn in (-1, 1):
            p = c + side * sgn * 0.25
            box((p.x, p.y, 0.27), (post, post, 0.54), "wood", rot_z=ang)
        box((c.x, c.y, 0.56), (0.62, post, post), "wood", rot_z=ang)
    p = d * 0.64 - side * 0.42                   # 입구 옆 등불
    box((p.x, p.y, 0.36), (0.05, 0.05, 0.07), "lamp")
    bpy.ops.object.light_add(type="POINT", location=(p.x + d.x * 0.08, p.y + d.y * 0.08, 0.36))
    bpy.context.object.data.energy = 3.0
    bpy.context.object.data.color = (1.0, 0.6, 0.25)
    if veins:                                    # 깊은 동굴: 바위 겉에 드러난 광맥 (금빛·구릿빛 덩이)
        for i, (x, y, z) in enumerate(((0.58, -0.42, 0.40), (0.70, -0.20, 0.52), (-0.50, -0.50, 0.44), (-0.66, -0.26, 0.30),
                                       (0.30, -0.42, 0.78), (-0.16, -0.46, 0.86), (0.50, -0.10, 0.86), (-0.44, -0.30, 0.70),
                                       (0.78, -0.40, 0.20), (-0.20, -0.72, 0.26))):
            rock((x, y, z), (0.062, 0.062, 0.062), 80 + i, sub=1, rough=0.5, mat="gold" if i % 3 else "copper")
    render("cave_deep" if veins else ("cave" if variant == 0 else "cave_%d" % variant), ortho=1.9, look_z=0.40)


def boulder(variant):
    """바위(1x1 칸): 이끼 낀 자연석. 모양 세 가지 — 큰 덩이 하나, 기댄 두 덩이, 납작한 너럭바위."""
    reset()
    if variant == 0:
        parts = [rock((0.0, 0.02, 0.20), (0.36, 0.33, 0.34), 31, rough=0.36),
                 rock((0.30, -0.20, 0.08), (0.15, 0.14, 0.13), 32, sub=1),
                 rock((-0.32, -0.16, 0.05), (0.09, 0.09, 0.08), 33, sub=1)]
    elif variant == 1:
        parts = [rock((-0.14, 0.06, 0.20), (0.27, 0.26, 0.34), 41),
                 rock((0.20, -0.04, 0.14), (0.24, 0.23, 0.24), 42),
                 rock((0.02, -0.30, 0.06), (0.11, 0.11, 0.10), 43, sub=1),
                 rock((-0.36, -0.14, 0.04), (0.08, 0.08, 0.07), 44, sub=1)]
    else:
        parts = [rock((0.0, 0.0, 0.10), (0.44, 0.38, 0.18), 51, rough=0.30),
                 rock((-0.10, 0.08, 0.26), (0.20, 0.19, 0.13), 52),
                 rock((0.34, -0.24, 0.05), (0.10, 0.10, 0.09), 53, sub=1)]
    cut_underground(parts)
    render("rock_%d" % variant, n=1, ortho=2.15)   # 칸에 꽉 차게 조금 크게


def woodpile():
    """장작 패는 곳(2x2 칸): 말뚝 사이에 쌓은 통나무, 도끼 꽂힌 그루터기, 쪼갠 장작."""
    reset()
    r = 0.085
    lying = math.radians(90)
    for row in range(4):                                    # 통나무 더미: 길이 방향이 Y, 자른 단면이 화면 왼쪽 아래를 본다
        for col in range(5 - row % 2):
            x = -0.15 + (col - 2 + (row % 2) * 0.5) * r * 2.05
            z = r + row * r * 1.78
            cyl((x, 0.12 + ((row * 7 + col * 3) % 5 - 2) * 0.015, z), r, 0.92, "bark", rot=(lying, 0, 0), verts=10, cap="cut")
    for x in (-0.64, 0.34):                                 # 받침 말뚝
        for y in (-0.20, 0.44):
            box((x, y, 0.36), (0.06, 0.06, 0.72), "wood")
    cyl((0.62, -0.50, 0.12), 0.19, 0.24, "bark", cap="cut")                               # 그루터기
    box((0.72, -0.44, 0.48), (0.04, 0.04, 0.56), "wood", rot=(0.45, 0.25, 0.3))           # 도끼 자루
    box((0.62, -0.51, 0.29), (0.19, 0.04, 0.12), "steel", rot=(0.45, 0.25, 0.3))          # 도끼날
    for x, y, turn in ((0.10, -0.78, 1.3), (0.90, -0.12, 0.9)):
        cyl((x, y, 0.05), 0.05, 0.32, "cut", rot=(0, lying, turn), verts=5, cap="cut")     # 쪼갠 장작
    render("woodpile", ortho=2.36)


def stove(lit):
    """난로(2x2 칸의 가운데): 다리 셋 달린 드럼통, 쇠살 문, 뒤쪽 굴뚝, 옆에 쌓은 장작."""
    reset()
    R, H0, H1 = 0.46, 0.16, 0.90
    cyl((0, 0, (H0 + H1) / 2), R, H1 - H0, "iron", verts=24)
    cyl((0, 0, H1 + 0.02), R + 0.03, 0.05, "iron", verts=24)                              # 뚜껑
    cyl((0, 0, H1 + 0.06), R * 0.45, 0.04, "iron", verts=16)
    for z in (H0 + 0.10, H1 - 0.12):                                                      # 띠
        bpy.ops.mesh.primitive_torus_add(major_radius=R + 0.005, minor_radius=0.022, location=(0, 0, z))
        bpy.context.object.data.materials.append(M("rust"))
    for a in (20, 140, 260):                                                              # 다리
        x, y = math.cos(math.radians(a)) * R * 0.82, math.sin(math.radians(a)) * R * 0.82
        box((x, y, H0 / 2), (0.06, 0.06, H0 + 0.04), "iron")
    fa = math.radians(-62)                                                                # 문이 난 쪽 (화면 왼쪽 아래)
    f = Vector((math.cos(fa), math.sin(fa), 0))
    turn = fa + math.pi / 2
    box((f.x * R, f.y * R, 0.46), (0.44, 0.06, 0.40), "iron", rot_z=turn)                 # 문틀
    box((f.x * (R + 0.02), f.y * (R + 0.02), 0.46), (0.36, 0.05, 0.32), "fire" if lit else "dark", rot_z=turn)
    for k in (-1, 0, 1):                                                                  # 쇠살
        s = Vector((-f.y, f.x, 0)) * k * 0.105
        box((f.x * (R + 0.05) + s.x, f.y * (R + 0.05) + s.y, 0.46), (0.03, 0.03, 0.32), "dark", rot_z=turn)
    if lit:
        bpy.ops.object.light_add(type="POINT", location=(f.x * (R + 0.25), f.y * (R + 0.25), 0.4))
        bpy.context.object.data.energy = 2.5
        bpy.context.object.data.color = (1.0, 0.5, 0.15)
    cx, cy = 0.16, 0.22                                                                   # 굴뚝 (뒤 오른쪽)
    cyl((cx, cy, H1 + 0.62), 0.09, 1.24, "iron", verts=12)
    cyl((cx, cy, H1 + 1.26), 0.12, 0.07, "iron", verts=12)
    cyl((cx, cy, H1 + 0.55), 0.10, 0.04, "rust", verts=12)
    lying = math.radians(90)
    for y, z in ((-0.30, 0.06), (-0.18, 0.06), (-0.24, 0.165)):                           # 옆에 쌓은 장작
        cyl((0.82, y, z), 0.07, 0.50, "bark", rot=(0, lying, 0.25), verts=8, cap="cut")
    render("stove_on" if lit else "stove_off")
    # 굴뚝 끝이 줄인 그림에서 아래 꼭짓점 기준 어디인지 (게임에서 연기가 나오는 자리)
    print("CHIMNEY", round((cx + cy) * 16), round(-16 + (cx - cy) * 8 - (H1 + 1.29) * 19.6))


def carried(name):
    """사람이 들고 나르는 짐: 통나무(log), 광석(ore), 물 양동이(bucket). 6~8px 로 줄여 쓴다."""
    reset()
    if name == "log":
        cyl((0, 0, 0.08), 0.075, 0.34, "bark", rot=(math.radians(90), 0, math.radians(-45)), verts=8, cap="cut")
    elif name == "ore":
        rock((0.0, 0.0, 0.10), (0.13, 0.12, 0.11), 2, sub=1, mat="concrete")
        rock((0.10, -0.06, 0.07), (0.08, 0.08, 0.07), 4, sub=1, mat="copper")
        rock((-0.09, -0.05, 0.06), (0.07, 0.07, 0.06), 6, sub=1, mat="concrete")
    else:
        cyl((0, 0, 0.09), 0.10, 0.18, "steel", verts=10)
        cyl((0, 0, 0.182), 0.082, 0.01, "water", verts=10)
    render("carry_" + name, n=1)


def bridge(fixed):
    """강을 가로지르는 다리(화면에서 가로로 놓인다). 길이 4칸.
    fixed=False: 무너진 옛 다리 — 양쪽 끝만 남고 가운데는 물에 처박혔다.
    fixed=True: 고쳐서 건널 수 있는 다리 — 옛 널 사이에 새 널을 끼우고 난간 줄을 맸다.
    원점(강 한가운데의 물 높이)은 그림에서 (48, 54)에 온다."""
    reset()
    turn = math.radians(45)
    a, c = Vector((1, 1, 0)).normalized(), Vector((1, -1, 0)).normalized()

    def P(along, across, z):
        return tuple(a * along + c * across + Vector((0, 0, z)))

    deck = 0.24
    for end in (-1, 1):                                      # 양쪽 둑의 콘크리트 받침과 이끼 낀 돌
        box(P(end * 1.92, 0, 0.10), (0.34, 0.86, 0.22), "concrete", rot_z=turn)
        rock(P(end * 2.02, 0.44, 0.03), (0.13, 0.11, 0.09), 60 + end, sub=1)
        rock(P(end * 1.80, -0.47, 0.03), (0.10, 0.10, 0.08), 70 + end, sub=1)
    plank = 0.235
    count = 16
    for i in range(count):
        along = (i - (count - 1) / 2) * plank
        gone = not fixed and 4 <= i <= 11                    # 무너진 다리는 가운데 널이 없다
        if gone:
            continue
        new = fixed and i in (4, 6, 7, 9, 10, 11)            # 고친 자리는 밝은 새 널
        skew = ((i * 37) % 7 - 3) * 0.012
        sag = 0.0 if fixed else (-0.05 if i in (3, 12) else 0.0)
        box(P(along, skew, deck + sag), (plank * 0.9, 0.70 + ((i * 13) % 3) * 0.03, 0.045), "cut" if new else "oldwood",
            rot=(0, 0.16 * (1 if i == 3 else -1) if sag else 0, turn))
    for across in (-0.27, 0.27):                             # 널 밑의 들보
        if fixed:
            box(P(0, across, deck - 0.06), (3.7, 0.07, 0.08), "bark", rot_z=turn)
        else:
            for end in (-1, 1):
                box(P(end * 1.33, across, deck - 0.06), (1.05, 0.07, 0.08), "bark", rot_z=turn)
    posts = (-1.25, 0.0, 1.25) if fixed else (-1.25, 1.25)
    for along in posts:                                      # 물에 박은 말뚝 (난간 기둥을 겸한다)
        for across in (-0.39, 0.39):
            cyl(P(along, across, 0.29), 0.05, 0.58, "bark", verts=8, cap="cut")
    if fixed:
        for across in (-0.39, 0.39):                         # 난간 줄
            box(P(0, across, 0.50), (2.6, 0.025, 0.025), "rust", rot_z=turn)
        for along in (-1.9, 1.9):
            for across in (-0.39, 0.39):
                cyl(P(along, across, 0.36), 0.045, 0.50, "bark", verts=8, cap="cut")
                box(P(along * 0.83, across, 0.53), (0.68, 0.025, 0.025), "rust", rot=(0, 0.10 * (1 if along > 0 else -1), turn))
    else:
        wet = [box(P(-0.38, 0.05, 0.02), (0.95, 0.66, 0.05), "oldwood", rot=(0.10, -0.42, turn)),       # 물에 처박힌 상판
               box(P(0.48, -0.12, -0.02), (0.60, 0.20, 0.05), "oldwood", rot=(-0.2, 0.30, turn + 0.5)),
               box(P(0.20, 0.30, -0.01), (0.50, 0.16, 0.05), "bark", rot=(0.1, 0.18, turn - 0.7)),
               cyl(P(0.05, -0.36, 0.12), 0.05, 0.50, "bark", rot=(0.5, 0.35, 0), verts=8, cap="cut"),  # 기울어진 말뚝
               cyl(P(0.10, 0.40, 0.06), 0.05, 0.22, "bark", verts=8, cap="cut")]                       # 부러진 말뚝
        cut_underground(wet)
        box(P(-1.25, 0.39, 0.50), (0.9, 0.025, 0.025), "rust", rot=(0, 0.35, turn))                    # 끊어져 늘어진 난간 줄
    render("bridge_fixed" if fixed else "bridge_broken", ortho=2.8284 * 1.5, look_z=0.30, res=768)


def herb_garden():
    """약초밭(2x2 칸): 판자를 두른 두둑 세 줄에 약초가 포기포기 자라고, 뒤쪽 말림대에 약초 다발이 걸려 있다.
    가운데 줄은 잿빛 잎에 연보라 꽃이 피는 약초라 텃밭(곡식·채소)과 한눈에 구별된다."""
    reset()
    box((0, 0, 0.09), (1.70, 1.70, 0.18), "wood")                       # 판자 테두리
    box((0, 0, 0.11), (1.50, 1.50, 0.18), "soil")                       # 흙
    for row in range(3):
        y = 0.46 - row * 0.46
        box((0, y, 0.215), (1.40, 0.24, 0.04), "soil")                  # 두둑
        for col in range(4):
            x = -0.51 + col * 0.34 + ((row * 3 + col) % 3 - 1) * 0.02
            kind = "sage" if row == 1 else "herb"
            tall = 0.10 + ((row * 5 + col * 7) % 3) * 0.02
            for k, (dx, dy, size) in enumerate(((0, 0, 1.0), (0.07, 0.04, 0.7), (-0.07, -0.03, 0.75))):   # 잎 뭉치 셋이 한 포기
                rock((x + dx, y + dy, 0.22 + tall * size), (0.075 * size + 0.02, 0.075 * size + 0.02, tall * size),
                     row * 10 + col + k * 100, sub=2, rough=0.35, mat=kind)
            if kind == "sage":                                          # 연보라 꽃대
                box((x, y, 0.22 + tall * 2 + 0.09), (0.09, 0.09, 0.14), "bloom")
                box((x + 0.11, y - 0.07, 0.22 + tall * 2 + 0.03), (0.07, 0.07, 0.10), "bloom")
    for x in (-0.78, 0.78):                                             # 말림대 기둥
        box((x, 0.80, 0.47), (0.07, 0.07, 0.94), "bark")
    box((0, 0.80, 0.92), (1.70, 0.06, 0.06), "bark")                    # 가로대
    for i in range(5):                                                  # 거꾸로 매단 약초 다발
        x = -0.54 + i * 0.27
        long = 0.26 + (i * 3 % 4) * 0.03
        cyl((x, 0.80, 0.89 - long / 2), 0.065, long, "dried" if i % 2 else "herb", verts=7)
    render("herb_garden", ortho=2.36)


def nursery():
    """식림지(2x2 칸): 통나무를 두른 밭에 묘목이 줄지어 자라고 버팀대가 서 있다. 한쪽에 물뿌리개와 삽.
    다 자란 나무는 게임에서 이 위에 따로 세운다."""
    reset()
    for a, b in (((-0.85, 0), (0.09, 1.78)), ((0.85, 0), (0.09, 1.78)), ((0, -0.85), (1.78, 0.09)), ((0, 0.85), (1.78, 0.09))):
        box((a[0], a[1], 0.08), (b[0], b[1], 0.16), "bark")              # 통나무 테두리
    box((0, 0, 0.06), (1.62, 1.62, 0.12), "soil")                       # 흙
    for row in range(4):
        y = 0.60 - row * 0.40
        box((0, y, 0.135), (1.50, 0.20, 0.03), "soil")                  # 두둑
        for col in range(5):
            x = -0.60 + col * 0.30 + ((row + col) % 2) * 0.05
            tall = 0.14 + ((row * 3 + col * 5) % 4) * 0.05              # 키가 제각각인 묘목
            cyl((x, y, 0.15 + tall / 2), 0.016, tall, "bark", verts=5)
            rock((x, y, 0.17 + tall), (0.07, 0.07, 0.06 + tall * 0.25), row * 10 + col, sub=2, rough=0.35, mat="herb")
            if (row + col) % 3 == 0:                                    # 버팀대
                box((x + 0.06, y, 0.15 + tall * 0.6), (0.02, 0.02, tall * 1.3), "cut")
    cyl((0.70, -0.70, 0.24), 0.10, 0.20, "steel", verts=9, cap="water")  # 물뿌리개
    box((0.82, -0.62, 0.28), (0.16, 0.03, 0.03), "steel", rot=(0.0, -0.5, 0.6))
    box((-0.74, -0.70, 0.38), (0.03, 0.03, 0.62), "wood", rot=(0.22, 0.0, 0.0))   # 삽
    box((-0.74, -0.78, 0.10), (0.12, 0.03, 0.16), "steel", rot=(0.22, 0.0, 0.0))
    render("nursery", ortho=2.36)


def kitchen():
    """공동 부엌(2x2 칸): 돌 화덕 위 삼발이에 건 무쇠솥, 그릇을 올린 긴 상, 장작더미, 물통."""
    reset()
    for i in range(7):                                                  # 돌을 둘러 쌓은 화덕
        a = i * 6.2832 / 7
        rock((-0.28 + 0.40 * math.cos(a), 0.22 + 0.40 * math.sin(a), 0.11), (0.17, 0.15, 0.13), 120 + i, sub=1)
    cyl((-0.28, 0.22, 0.10), 0.22, 0.12, "ember", verts=10)             # 불
    for i in range(3):                                                  # 삼발이
        a = i * 2.0944 + 0.5
        box((-0.28 + 0.24 * math.cos(a), 0.22 + 0.24 * math.sin(a), 0.60), (0.06, 0.06, 1.22), "bark",
            rot=(0.38 * math.sin(a), -0.38 * math.cos(a), 0.0))
    cyl((-0.28, 0.22, 0.50), 0.33, 0.30, "pot", verts=12, cap="stew")   # 솥과 끓는 국
    cyl((-0.28, 0.22, 0.64), 0.37, 0.04, "pot", verts=12, cap="stew")   # 솥 전
    box((0.52, -0.10, 0.36), (0.52, 1.16, 0.07), "wood")                # 긴 상
    for x in (0.32, 0.72):
        for y in (-0.60, 0.40):
            box((x, y, 0.17), (0.07, 0.07, 0.34), "bark")
    for i in range(3):                                                  # 그릇
        cyl((0.52, -0.44 + i * 0.36, 0.44), 0.13, 0.08, "steel", verts=8, cap="stew")
    for i in range(5):                                                  # 장작더미
        cyl((-0.60 + (i % 3) * 0.15, -0.60, 0.08 + (i // 3) * 0.14), 0.075, 0.50, "bark", rot=(1.5708, 0, 0.3), verts=8, cap="cut")
    cyl((0.02, -0.64, 0.18), 0.15, 0.36, "oldwood", verts=10, cap="water")   # 물통
    render("kitchen", ortho=2.36)


def fishing_spot():
    """낚시터(2x2 칸): 말뚝 위에 깐 널마루, 생선을 널어 말리는 대, 기대 세운 낚싯대, 양동이와 통발."""
    reset()
    for i in range(7):                                                  # 널마루: 삭은 널과 덜 삭은 널이 섞인다
        y = -0.66 + i * 0.22
        box((0, y, 0.16), (1.50 + (i * 5 % 3) * 0.04, 0.20, 0.05), "wood" if i % 3 else "oldwood")
    for x in (-0.68, 0.68):
        for y in (-0.66, 0.66):
            cyl((x, y, 0.12), 0.06, 0.30, "bark", verts=8, cap="cut")   # 말뚝
    for x in (-0.62, 0.30):                                             # 말림대
        box((x, 0.58, 0.55), (0.055, 0.055, 0.78), "bark")
    box((-0.16, 0.58, 0.92), (1.04, 0.045, 0.045), "bark")
    for i in range(5):                                                  # 널어 말리는 생선
        x = -0.52 + i * 0.18
        rock((x, 0.58, 0.76 - (i % 2) * 0.03), (0.06, 0.035, 0.15), 90 + i, sub=1, rough=0.15, mat="fish")
    box((0.58, 0.30, 0.62), (0.03, 0.03, 1.30), "wood", rot=(0.0, 0.42, 0.5))   # 기대 세운 낚싯대
    cyl((0.42, -0.36, 0.30), 0.13, 0.22, "steel", verts=10, cap="water")        # 물 담긴 양동이
    cyl((-0.42, -0.30, 0.30), 0.16, 0.24, "dried", verts=9, cap="dark")         # 통발
    rock((-0.02, -0.46, 0.22), (0.10, 0.045, 0.03), 97, sub=1, rough=0.15, mat="fish")   # 갓 잡은 생선
    rock((0.06, -0.26, 0.22), (0.09, 0.04, 0.03), 98, sub=1, rough=0.15, mat="fish")
    render("fishing_spot", ortho=2.36)


JOBS = {"cave": cave, "fishing_spot": fishing_spot, "kitchen": kitchen, "nursery": nursery, "cave_deep": lambda: cave(2, veins=True), "herb_garden": herb_garden, "bridge_broken": lambda: bridge(False), "bridge_fixed": lambda: bridge(True), "cave_1": lambda: cave(1), "rock_0": lambda: boulder(0), "rock_1": lambda: boulder(1), "rock_2": lambda: boulder(2), "woodpile": woodpile, "stove_on": lambda: stove(True), "stove_off": lambda: stove(False),
        "carry_log": lambda: carried("log"), "carry_ore": lambda: carried("ore"), "carry_bucket": lambda: carried("bucket")}
only = sys.argv[sys.argv.index("--") + 2:]          # 이름을 주면 그것만 다시 찍는다
for job in (only or JOBS):
    JOBS[job]()
