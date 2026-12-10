"""소품을 블렌더로 모델링해 렌더한다. build_sprites.py 가 이 렌더를 픽셀 그림으로 줄여 쓴다.

    blender --background --python tools/blender_props.py -- assets/source/own [이름 ...]

만드는 것: cave / cave_1(동굴), rock_0~2(바위), woodpile(장작 패는 곳), stove_on / stove_off(난로), plaza_1~10_day / _night / _off(마을 광장 본관).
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
            "paving": lambda: material("paving", noisy((0.10, 0.095, 0.085), (0.27, 0.25, 0.21), 11.0)),       # 광장에 깐 돌
            "paving2": lambda: material("paving2", noisy((0.07, 0.07, 0.07), (0.19, 0.185, 0.17), 11.0)),
            "tile": lambda: material("tile", noisy((0.20, 0.07, 0.03), (0.46, 0.19, 0.08), 18.0)),              # 기와 (쉼터 지붕과 같은 붉은 갈색)
            "ruinwall": lambda: material("ruinwall", noisy((0.07, 0.065, 0.055), (0.24, 0.22, 0.18), 7.0)),     # 그을리고 얼룩진 콘크리트
            "newwall": lambda: material("newwall", noisy((0.16, 0.15, 0.14), (0.30, 0.29, 0.27), 14.0)),       # 새로 쌓은 벽
            "cream": lambda: material("cream", noisy((0.33, 0.28, 0.19), (0.52, 0.46, 0.34), 5.0)),            # 칠한 벽
            "glass": lambda: material("glass", noisy((0.05, 0.11, 0.18), (0.14, 0.26, 0.36), 3.0, spec=0.6, rough=0.3)),
            "warm": lambda: material("warm", flat((1.0, 0.62, 0.22, 1), 0.7)),                     # 불 켜진 창
            "sign": lambda: material("sign", flat((0.06, 0.22, 0.48, 1))),
            "drum_blue": lambda: material("drum_blue", noisy((0.03, 0.09, 0.19), (0.07, 0.19, 0.34), 8.0, spec=0.3, rough=0.6)),
            "drum_olive": lambda: material("drum_olive", noisy((0.09, 0.10, 0.05), (0.21, 0.22, 0.12), 10.0)),
            "cloth": lambda: material("cloth", flat((0.50, 0.09, 0.05, 1))),                       # 깃발
            "paper": lambda: material("paper", flat((0.62, 0.58, 0.46, 1))),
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


def staged(name, stage):
    """단계가 있는 건물의 렌더 이름: 1단계는 이름 그대로, 그 뒤는 <이름>_2, <이름>_3."""
    return name if stage == 1 else "%s_%d" % (name, stage)


def woodpile(stage=1):
    """장작 패는 곳(2x2 칸): 말뚝 사이에 쌓은 통나무, 도끼 꽂힌 그루터기, 쪼갠 장작.
    2단계: 더미 위에 함석 지붕을 얹고 쪼갠 장작을 따로 쌓는다. 3단계: 널벽을 두른 장작 헛간, 더미가 높아지고 톱질 모탕이 생긴다."""
    reset()
    r = 0.085
    lying = math.radians(90)
    rows = 4 if stage < 3 else 5
    for row in range(rows):                                 # 통나무 더미: 길이 방향이 Y, 자른 단면이 화면 왼쪽 아래를 본다
        for col in range(5 - row % 2):
            x = -0.15 + (col - 2 + (row % 2) * 0.5) * r * 2.05
            z = r + row * r * 1.78
            cyl((x, 0.12 + ((row * 7 + col * 3) % 5 - 2) * 0.015, z), r, 0.92, "bark", rot=(lying, 0, 0), verts=10, cap="cut")
    post_h = 0.72 if stage == 1 else (0.98 if stage == 2 else 1.04)
    for x in (-0.64, 0.34):                                 # 받침 말뚝 (2단계부터는 지붕 기둥)
        for y in (-0.20, 0.44):
            box((x, y, post_h / 2), (0.06, 0.06, post_h), "wood")
    if stage >= 2:                                          # 함석 지붕: 앞(-y)으로 기운다
        roof = "rust" if stage == 2 else "tile"
        box((-0.15, 0.12, post_h + 0.03), (1.22, 1.06, 0.035), roof, rot=(0.16, 0, 0))
        for n in range(6):
            box((-0.70 + n * 0.22, 0.12, post_h + 0.055), (0.025, 1.06, 0.02), "iron" if stage == 2 else "rust", rot=(0.16, 0, 0))
        for n in range(4):                                  # 따로 쌓은 쪼갠 장작
            for k in range(3 - n % 2):
                cyl((0.62 + k * 0.11 + (n % 2) * 0.055, 0.50, 0.05 + n * 0.085), 0.05, 0.40, "cut", rot=(lying, 0, 0), verts=5, cap="cut")
    if stage >= 3:                                          # 널벽 (뒤 두 면)
        for n in range(8):
            box((-0.70, -0.24 + n * 0.10, 0.46), (0.03, 0.09, 0.92), "oldwood" if n % 3 else "wood")
        for n in range(10):
            box((-0.64 + n * 0.11, 0.50, 0.46), (0.10, 0.03, 0.92), "wood" if n % 3 else "oldwood")
        for x in (0.30, 0.74):                              # 톱질 모탕과 올려 둔 통나무
            box((x, -0.10, 0.17), (0.04, 0.30, 0.04), "wood", rot=(0.9, 0, 0))
            box((x, -0.10, 0.17), (0.04, 0.30, 0.04), "wood", rot=(-0.9, 0, 0))
        cyl((0.52, -0.10, 0.30), 0.07, 0.70, "bark", rot=(0, lying, 0), verts=9, cap="cut")
        box((0.20, 0.30, 0.62), (0.03, 0.03, 0.30), "iron")                                # 기둥에 건 등
        box((0.20, 0.24, 0.50), (0.07, 0.07, 0.10), "gold")
    cyl((0.62, -0.50, 0.12), 0.19, 0.24, "bark", cap="cut")                               # 그루터기
    box((0.72, -0.44, 0.48), (0.04, 0.04, 0.56), "wood", rot=(0.45, 0.25, 0.3))           # 도끼 자루
    box((0.62, -0.51, 0.29), (0.19, 0.04, 0.12), "steel", rot=(0.45, 0.25, 0.3))          # 도끼날
    for x, y, turn in ((0.10, -0.78, 1.3), (0.90, -0.12, 0.9)):
        cyl((x, y, 0.05), 0.05, 0.32, "cut", rot=(0, lying, turn), verts=5, cap="cut")     # 쪼갠 장작
    render(staged("woodpile", stage), ortho=2.36)


def stove(lit):
    """난로(2x2 칸의 가운데): 다리 셋 달린 드럼통, 쇠살 문, 뒤쪽 굴뚝, 옆에 쌓은 장작."""
    reset()
    stove_body(lit)
    render("stove_on" if lit else "stove_off")


def stove_body(lit):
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


def herb_garden(stage=1):
    """약초밭(2x2 칸): 판자를 두른 두둑 세 줄에 약초가 포기포기 자라고, 뒤쪽 말림대에 약초 다발이 걸려 있다.
    가운데 줄은 잿빛 잎에 연보라 꽃이 피는 약초라 텃밭(곡식·채소)과 한눈에 구별된다.
    2단계: 말림대에 지붕을 얹고 다발이 늘고, 앞줄에 화분이 놓인다. 3단계: 기와 지붕, 약병을 올린 작업대와 유리 온상."""
    reset()
    box((0, 0, 0.09), (1.70, 1.70, 0.18), "wood")                       # 판자 테두리
    box((0, 0, 0.11), (1.50, 1.50, 0.18), "soil")                       # 흙
    for row in range(3):
        y = 0.46 - row * 0.46
        box((0, y, 0.215), (1.40, 0.24, 0.04), "soil")                  # 두둑
        for col in range(4):
            if stage >= 3 and row == 2 and col == 0:
                continue                                                # 작업대 자리
            x = -0.51 + col * 0.34 + ((row * 3 + col) % 3 - 1) * 0.02
            kind = "sage" if row == 1 else "herb"
            tall = 0.10 + ((row * 5 + col * 7) % 3) * 0.02 + (stage - 1) * 0.015
            for k, (dx, dy, size) in enumerate(((0, 0, 1.0), (0.07, 0.04, 0.7), (-0.07, -0.03, 0.75))):   # 잎 뭉치 셋이 한 포기
                rock((x + dx, y + dy, 0.22 + tall * size), (0.075 * size + 0.02, 0.075 * size + 0.02, tall * size),
                     row * 10 + col + k * 100, sub=2, rough=0.35, mat=kind)
            if kind == "sage" or (stage >= 2 and row == 0 and col % 2 == 0):   # 연보라 꽃대 (2단계부터는 뒷줄에도 핀다)
                box((x, y, 0.22 + tall * 2 + 0.09), (0.09, 0.09, 0.14), "bloom" if kind == "sage" else "gold")
                box((x + 0.11, y - 0.07, 0.22 + tall * 2 + 0.03), (0.07, 0.07, 0.10), "bloom" if kind == "sage" else "gold")
    top = 0.94 if stage == 1 else 0.98
    for x in (-0.78, 0.78):                                             # 말림대 기둥
        box((x, 0.80, top / 2), (0.07, 0.07, top), "bark")
    box((0, 0.80, 0.92), (1.70, 0.06, 0.06), "bark")                    # 가로대
    for i in range(5 if stage == 1 else 8):                             # 거꾸로 매단 약초 다발
        x = (-0.54 + i * 0.27) if stage == 1 else (-0.63 + i * 0.18)
        long = 0.26 + (i * 3 % 4) * 0.03
        cyl((x, 0.80, 0.89 - long / 2), 0.065 if stage == 1 else 0.055, long, ("dried", "herb", "sage")[i % (2 if stage == 1 else 3)], verts=7)
    if stage >= 2:                                                      # 말림대 지붕
        box((0, 0.68, top + 0.03), (1.86, 0.42, 0.035), "oldwood" if stage == 2 else "tile", rot=(-0.22, 0, 0))   # 뒤로 기운다
        for n in range(5):
            box((-0.80 + n * 0.40, 0.68, top + 0.055), (0.03, 0.42, 0.02), "wood" if stage == 2 else "rust", rot=(-0.22, 0, 0))
        for n, x in enumerate((-0.74, 0.76)):                           # 화분
            cyl((x, -0.76, 0.26), 0.075, 0.14, "tile", verts=9, cap="soil")
            rock((x, -0.76, 0.38), (0.07, 0.07, 0.07), 300 + n, sub=2, rough=0.35, mat="sage" if n else "herb")
    if stage >= 3:
        box((-0.55, -0.50, 0.46), (0.44, 0.30, 0.04), "wood")           # 작업대
        for x in (-0.73, -0.37):
            for y in (-0.61, -0.39):
                box((x, y, 0.33), (0.04, 0.04, 0.24), "bark")
        for n, m in enumerate(("glass", "gold", "glass")):              # 약병
            cyl((-0.68 + n * 0.12, -0.52, 0.54), 0.035, 0.11, m, verts=8)
            cyl((-0.68 + n * 0.12, -0.52, 0.605), 0.02, 0.025, "cut", verts=6)
        cyl((-0.40, -0.46, 0.51), 0.06, 0.06, "pot", verts=9, cap="herb")   # 약절구
        box((0.52, 0.0, 0.30), (0.50, 0.30, 0.13), "glass")             # 유리 온상 (가운데 줄 오른쪽)
        box((0.52, 0.0, 0.37), (0.54, 0.34, 0.02), "wood")
        box((0.52, 0.0, 0.375), (0.44, 0.24, 0.02), "glass")
    render(staged("herb_garden", stage), ortho=2.36)


def nursery(stage=1):
    """식림지(2x2 칸): 통나무를 두른 밭에 묘목이 줄지어 자라고 버팀대가 서 있다. 한쪽에 물뿌리개와 삽.
    다 자란 나무는 게임에서 이 위에 따로 세운다.
    2단계: 묘목이 굵어지고 모두 버팀대를 대며, 울타리와 물통이 생긴다. 3단계: 뒤쪽에 볕가림 시렁, 모종 화분을 올린 선반."""
    reset()
    for a, b in (((-0.85, 0), (0.09, 1.78)), ((0.85, 0), (0.09, 1.78)), ((0, -0.85), (1.78, 0.09)), ((0, 0.85), (1.78, 0.09))):
        box((a[0], a[1], 0.08), (b[0], b[1], 0.16), "bark")              # 통나무 테두리
    box((0, 0, 0.06), (1.62, 1.62, 0.12), "soil")                       # 흙
    for row in range(4):
        y = 0.60 - row * 0.40
        box((0, y, 0.135), (1.50, 0.20, 0.03), "soil")                  # 두둑
        for col in range(5):
            x = -0.60 + col * 0.30 + ((row + col) % 2) * 0.05
            tall = 0.14 + ((row * 3 + col * 5) % 4) * 0.05 + (stage - 1) * 0.05   # 키가 제각각인 묘목
            cyl((x, y, 0.15 + tall / 2), 0.016 + (stage - 1) * 0.004, tall, "bark", verts=5)
            rock((x, y, 0.17 + tall), (0.07 + (stage - 1) * 0.012, 0.07 + (stage - 1) * 0.012, 0.06 + tall * 0.25), row * 10 + col, sub=2, rough=0.35, mat="herb")
            if (row + col) % 3 == 0 or (stage >= 2 and (row + col) % 2 == 0):   # 버팀대
                box((x + 0.06, y, 0.15 + tall * 0.6), (0.02, 0.02, tall * 1.3), "cut")
    if stage >= 2:
        for x, y in ((-0.85, -0.85), (0.85, -0.85), (0.85, 0.85), (-0.85, 0.85), (0.0, -0.85), (0.85, 0.0)):   # 울타리 말뚝
            box((x, y, 0.28), (0.06, 0.06, 0.56), "oldwood")
        for z in (0.30, 0.48):                                          # 가로대 (앞 두 면)
            box((0, -0.85, z), (1.70, 0.025, 0.03), "wood")
            box((0.85, 0, z), (0.025, 1.70, 0.03), "wood")
        cyl((0.66, -0.66, 0.34), 0.13, 0.40, "drum_blue", verts=12, cap="water")   # 물통
        cyl((0.66, -0.66, 0.44), 0.138, 0.03, "drum_blue", verts=12)
        cyl((0.40, -0.72, 0.24), 0.08, 0.16, "steel", verts=9, cap="water")        # 물뿌리개
        box((0.30, -0.72, 0.28), (0.14, 0.03, 0.03), "steel", rot=(0.0, 0.5, 0.0))
    else:
        cyl((0.70, -0.70, 0.24), 0.10, 0.20, "steel", verts=9, cap="water")  # 물뿌리개
        box((0.82, -0.62, 0.28), (0.16, 0.03, 0.03), "steel", rot=(0.0, -0.5, 0.6))
    if stage >= 3:
        for x in (-0.80, 0.0, 0.80):                                    # 볕가림 시렁 (뒤쪽 한 줄 위)
            for y in (0.30, 0.80):
                box((x, y, 0.40), (0.05, 0.05, 0.80), "bark")
        box((0, 0.30, 0.80), (1.70, 0.05, 0.05), "bark")
        box((0, 0.80, 0.80), (1.70, 0.05, 0.05), "bark")
        for n in range(9):                                              # 성기게 얹은 살
            box((-0.80 + n * 0.20, 0.55, 0.835), (0.07, 0.60, 0.02), "dried" if n % 2 else "oldwood")
        box((-0.60, -0.66, 0.40), (0.42, 0.24, 0.035), "wood")          # 모종 선반
        for x in (-0.78, -0.42):
            box((x, -0.66, 0.26), (0.04, 0.20, 0.26), "oldwood")
        for n in range(3):
            cyl((-0.73 + n * 0.13, -0.66, 0.46), 0.045, 0.08, "tile", verts=8, cap="soil")
            rock((-0.73 + n * 0.13, -0.66, 0.54), (0.04, 0.04, 0.05), 400 + n, sub=1, rough=0.35, mat="herb")
    box((-0.74, -0.70 + (0.0 if stage < 3 else 0.42), 0.38), (0.03, 0.03, 0.62), "wood", rot=(0.22, 0.0, 0.0))   # 삽
    box((-0.74, -0.78 + (0.0 if stage < 3 else 0.42), 0.10), (0.12, 0.03, 0.16), "steel", rot=(0.22, 0.0, 0.0))
    render(staged("nursery", stage), ortho=2.36)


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


def fishing_spot(stage=1):
    """낚시터(2x2 칸): 말뚝 위에 깐 널마루, 생선을 널어 말리는 대, 기대 세운 낚싯대, 양동이와 통발.
    2단계: 난간을 두르고 말림대가 길어지며 그물을 걸고 생선 상자를 둔다. 3단계: 연통 달린 훈제 오두막과 생선 통."""
    reset()
    for i in range(7):                                                  # 널마루: 삭은 널과 덜 삭은 널이 섞인다
        y = -0.66 + i * 0.22
        box((0, y, 0.16), (1.50 + (i * 5 % 3) * 0.04, 0.20, 0.05), "wood" if i % 3 else "oldwood")
    for x in (-0.68, 0.68):
        for y in (-0.66, 0.66):
            cyl((x, y, 0.12), 0.06, 0.30, "bark", verts=8, cap="cut")   # 말뚝
    x0, x1 = (-0.62, 0.30) if stage == 1 else ((-0.62, 0.62) if stage == 2 else (-0.06, 0.66))
    for x in (x0, x1):                                                  # 말림대
        box((x, 0.58, 0.55), (0.055, 0.055, 0.78), "bark")
    box(((x0 + x1) / 2, 0.58, 0.92), (x1 - x0 + 0.12, 0.045, 0.045), "bark")
    count = int((x1 - x0 - 0.16) / 0.18) + 1
    for i in range(count):                                              # 널어 말리는 생선
        x = x0 + 0.10 + i * 0.18
        rock((x, 0.58, 0.76 - (i % 2) * 0.03), (0.06, 0.035, 0.15), 90 + i, sub=1, rough=0.15, mat="fish")
    box((0.58, 0.30, 0.62), (0.03, 0.03, 1.30), "wood", rot=(0.0, 0.42, 0.5))   # 기대 세운 낚싯대
    cyl((0.42, -0.36, 0.30), 0.13, 0.22, "steel", verts=10, cap="water")        # 물 담긴 양동이
    cyl((-0.42, -0.30, 0.30), 0.16, 0.24, "dried", verts=9, cap="dark")         # 통발
    rock((-0.02, -0.46, 0.22), (0.10, 0.045, 0.03), 97, sub=1, rough=0.15, mat="fish")   # 갓 잡은 생선
    rock((0.06, -0.26, 0.22), (0.09, 0.04, 0.03), 98, sub=1, rough=0.15, mat="fish")
    if stage >= 2:
        for y in (-0.70, -0.24, 0.22, 0.70):                            # 난간 (왼쪽 뒤 면)
            box((-0.74, y, 0.40), (0.05, 0.05, 0.46), "bark")
        box((-0.74, 0.0, 0.62), (0.045, 1.46, 0.045), "oldwood")
        box((-0.76, -0.02, 0.44), (0.02, 0.86, 0.30), "dried")          # 난간에 건 그물
        for n in range(5):
            box((-0.775, -0.40 + n * 0.19, 0.44), (0.02, 0.02, 0.30), "bark")
        box((0.30, 0.16, 0.25), (0.30, 0.24, 0.14), "wood")             # 생선 상자
        for n in range(3):
            rock((0.22 + n * 0.08, 0.16, 0.33), (0.09, 0.04, 0.025), 200 + n, sub=1, rough=0.15, mat="fish")
    if stage >= 3:
        hx, hy = -0.40, 0.36                                            # 훈제 오두막
        box((hx, hy, 0.50), (0.58, 0.58, 0.64), "oldwood")
        for n in range(5):
            box((hx - 0.23 + n * 0.115, hy - 0.295, 0.50), (0.015, 0.012, 0.64), "bark")
            box((hx + 0.295, hy - 0.23 + n * 0.115, 0.50), (0.012, 0.015, 0.64), "bark")
        box((hx, hy - 0.30, 0.44), (0.20, 0.02, 0.44), "dark")          # 문
        box((hx - 0.06, hy - 0.31, 0.44), (0.08, 0.02, 0.42), "wood", rot_z=0.5)
        box((hx, hy - 0.17, 0.90), (0.72, 0.38, 0.035), "tile", rot=(0.50, 0, 0))    # 맞배지붕
        box((hx, hy + 0.17, 0.90), (0.72, 0.38, 0.035), "tile", rot=(-0.50, 0, 0))
        box((hx, hy, 0.985), (0.74, 0.05, 0.04), "rust")
        cyl((hx + 0.16, hy + 0.12, 1.08), 0.04, 0.30, "iron", verts=8)   # 연통
        cyl((0.58, -0.62, 0.34), 0.13, 0.32, "oldwood", verts=10, cap="fish")       # 생선 통
        cyl((0.58, -0.62, 0.40), 0.137, 0.03, "iron", verts=10)
    render(staged("fishing_spot", stage), ortho=2.36)


def garden_extra(stage):
    """텃밭(손으로 그린 2x2 칸 그림) 위에 덧붙이는 것. 텃밭 상자는 x -0.75~1.0, y -1.0~0.75 에 놓여 있다.
    2단계: 허수아비와 콩 섶. 3단계: 섶이 길어지고 열매가 달리며, 유리 온상과 퇴비 통, 물통이 생긴다."""
    reset()
    sx, sy = -0.60, 0.60                                                # 허수아비 (뒤 모서리)
    box((sx, sy, 0.50), (0.04, 0.04, 1.00), "bark")
    box((sx, sy, 0.74), (0.56, 0.04, 0.04), "bark", rot_z=math.radians(45))
    box((sx, sy, 0.62), (0.22, 0.10, 0.30), "cloth", rot_z=math.radians(45))
    box((sx, sy, 0.92), (0.15, 0.15, 0.16), "paper")
    cyl((sx, sy, 1.02), 0.16, 0.025, "dried", verts=10)
    cyl((sx, sy, 1.07), 0.08, 0.09, "dried", verts=8)
    n_poles = 4 if stage == 2 else 6                                    # 콩 섶 (오른쪽 뒤 면을 따라)
    for n in range(n_poles):
        x = (-0.10 if stage == 2 else -0.30) + n * 0.24
        box((x, 0.50, 0.42), (0.025, 0.025, 0.90), "cut", rot=(0.28, 0, 0))
        box((x, 0.72, 0.42), (0.025, 0.025, 0.90), "cut", rot=(-0.28, 0, 0))
        for k in range(3):
            rock((x, 0.61 + (k - 1) * 0.07, 0.30 + k * 0.20), (0.09, 0.07, 0.11), 500 + n * 7 + k, sub=2, rough=0.4, mat="herb")
        if stage >= 3:
            box((x + 0.03, 0.52, 0.34 + (n % 3) * 0.14), (0.045, 0.045, 0.045), "cloth")   # 익은 열매
    box(((-0.10 if stage == 2 else -0.30) + (n_poles - 1) * 0.12, 0.61, 0.82), (n_poles * 0.24, 0.025, 0.025), "cut")
    if stage >= 3:
        box((-0.44, -0.72, 0.30), (0.42, 0.40, 0.16), "glass")          # 유리 온상 (왼쪽 모서리)
        box((-0.44, -0.72, 0.385), (0.46, 0.44, 0.02), "wood")
        box((-0.44, -0.72, 0.39), (0.36, 0.34, 0.02), "glass")
        box((-0.44, -0.72, 0.395), (0.02, 0.44, 0.02), "wood")
        box((0.74, 0.44, 0.22), (0.34, 0.34, 0.30), "oldwood")          # 퇴비 통
        rock((0.74, 0.44, 0.38), (0.14, 0.14, 0.05), 520, sub=1, rough=0.4, mat="soil")
    render("garden_extra_%d" % stage)


def wall_piece(kind, stage=1):
    """벽(1칸)의 조각. 게임이 이웃한 벽·문 쪽으로 반 칸짜리 조각을 이어 붙인다.
    post: 가운데 기둥. xp/xn/yp/yn: 기둥에서 +x/-x/+y/-y 쪽 칸 끝까지 가는 반 칸짜리 울(함석과 널을 덧댄 것).
    2단계: 철판을 덧대고 쇠띠로 죈다. 3단계: 기둥을 높이고 위에 철조망을 두 줄 두른다."""
    reset()
    if kind == "post":
        tall = 0.80 if stage < 3 else 1.02
        box((0, 0, tall / 2), (0.13, 0.13, tall), "oldwood" if stage == 1 else "iron")
        box((0, 0, tall + 0.02), (0.17, 0.17, 0.05), "bark" if stage == 1 else "rust")
        if stage >= 2:
            for z in (0.20, 0.56):
                box((0, 0, z), (0.15, 0.15, 0.05), "rust")                  # 쇠띠
    else:
        along_x = kind[0] == "x"
        sign = 1 if kind[1] == "p" else -1
        def put(t, across, z, size_along, size_across, size_z, mat):       # t: 기둥에서 떨어진 거리
            loc = (sign * t, across, z) if along_x else (across, sign * t, z)
            size = (size_along, size_across, size_z) if along_x else (size_across, size_along, size_z)
            box(loc, size, mat)
        tin = kind in ("xp", "yn")                                          # 방향마다 재료를 달리해 이어 놓으면 누더기로 보인다
        put(0.25, 0, 0.36, 0.50, 0.05, 0.62, "rust" if tin else "oldwood")   # 판
        for n in range(4):                                                  # 함석 골 / 널 이음
            put(0.07 + n * 0.125, 0, 0.36, 0.03, 0.065, 0.62, "iron" if tin else "wood")
        put(0.25, 0, 0.66, 0.50, 0.08, 0.05, "wood" if stage == 1 else "iron")   # 위 가로대
        put(0.25, 0, 0.12, 0.50, 0.08, 0.05, "bark" if stage == 1 else "iron")   # 아래 가로대
        if stage == 1:
            put(0.36, 0, 0.72, 0.10, 0.06, 0.10, "steel" if tin else "rust")    # 덧댄 조각
        else:
            for t, z, w, h, m in ((0.15, 0.42, 0.24, 0.40, "pot"), (0.38, 0.34, 0.20, 0.46, "drum_olive" if tin else "pot")):
                put(t, 0, z, w, 0.085, h, m)                                # 덧댄 철판 (양쪽 면)
                for dz in (-h / 2 + 0.05, h / 2 - 0.05):                    # 리벳 줄
                    put(t, 0, z + dz, w - 0.04, 0.10, 0.025, "iron")
        if stage >= 3:
            for z in (0.80, 0.94):                                          # 철조망 두 줄과 가시
                put(0.25, 0, z, 0.50, 0.025, 0.025, "pot")
                for n in range(2):
                    put(0.13 + n * 0.25 + (0.08 if z > 0.9 else 0.0), 0, z, 0.025, 0.07, 0.05, "pot")
    render(("wall_" if stage == 1 else "wall_%d_" % stage) + kind, n=1)


def gate(axis, stage=1):
    """출입문(1칸): 높은 기둥 둘에 가로대를 걸고, 문짝은 안쪽으로 열어 두었다. axis: 울이 이어지는 방향 (x 또는 y).
    2단계: 쇠기둥에 철판을 덧댄 문짝. 3단계: 가로대 위에 철조망, 기둥에 등."""
    reset()
    def put(along, across, z, size_along, size_across, size_z, mat, **kw):
        loc = (along, across, z) if axis == "x" else (across, along, z)
        size = (size_along, size_across, size_z) if axis == "x" else (size_across, size_along, size_z)
        box(loc, size, mat, **kw)
    side = -0.24 if axis == "x" else 0.24
    for t in (-0.42, 0.42):
        put(t, 0, 0.55, 0.14, 0.14, 1.10, "oldwood" if stage == 1 else "iron")   # 기둥
        put(t, 0, 1.12, 0.18, 0.18, 0.05, "bark" if stage == 1 else "rust")
        put(t * 0.98, side, 0.36, 0.05, 0.44, 0.60, "wood" if stage == 1 else "pot")   # 열어 둔 문짝
        put(t * 0.98, side, 0.50, 0.065, 0.44, 0.05, "iron" if stage == 1 else "rust")
        put(t * 0.98, side, 0.20, 0.065, 0.44, 0.05, "iron" if stage == 1 else "rust")
        if stage >= 2:
            put(t * 0.98, side, 0.36, 0.075, 0.20, 0.30, "drum_olive")      # 덧댄 철판
            for z in (0.30, 0.80):
                put(t, 0, z, 0.16, 0.16, 0.05, "rust")                      # 기둥의 쇠띠
    put(0, 0, 1.00, 0.98, 0.09, 0.09, "bark" if stage == 1 else "iron")     # 가로대
    put(0, 0, 0.88, 0.40, 0.03, 0.14, "rust" if stage < 3 else "gold")      # 매단 팻말
    if stage >= 3:
        for z in (1.12, 1.24):                                              # 철조망
            put(0, 0, z, 0.98, 0.025, 0.025, "pot")
            for n in range(4):
                put(-0.33 + n * 0.22 + (0.08 if z > 1.2 else 0.0), 0, z, 0.025, 0.07, 0.05, "pot")
        for t in (-0.42, 0.42):
            put(t, 0, 1.22, 0.03, 0.03, 0.22, "iron")
    render(("gate_" if stage == 1 else "gate_%d_" % stage) + axis, n=1)


def rounded_block(z0, z1, half, r, mat, grow=0.0, verts=20):
    """앞 모서리(카메라 쪽, +x -y)가 둥근 네모 기둥. grow 만큼 사방으로 키운다 (창 띠를 벽 밖으로 살짝 내밀 때)."""
    h, zc, d = half + grow, (z0 + z1) / 2, z1 - z0
    rr = r + grow
    # 세 덩이의 윗면이 같은 높이에서 겹치면 렌더가 검게 얼룩진다: 겹치지 않게 나누고 원기둥은 아주 조금 낮춘다
    box((0, rr / 2, zc), (h * 2, h * 2 - rr, d), mat)              # 뒤쪽 (y: -h+rr ~ h)
    box((-rr / 2, -h + rr / 2, zc), (h * 2 - rr, rr, d), mat)      # 앞 왼쪽 (x: -h ~ h-rr, y: -h ~ -h+rr)
    cyl((h - rr, -h + rr, zc - 0.002), rr, d - 0.004, mat, verts=verts)   # 둥근 모서리


def plaza(level, mode):
    """마을 광장의 본관(3x3 칸): 무너진 5층 건물을 단계마다 조금씩 고쳐 간다. 모두 10단계.
     1 폐허: 꼭대기 층이 반쯤 무너지고 창은 뚫린 구멍, 잔해와 덩굴, 금 간 벽. 1층에 난로를 놓았다.
     2 잔해를 치우고 입구에 문틀과 천막, 물자 통.     3 마당에 돌을 깔고 2층 창을 널로 막음.
     4 2층에 유리, 3층은 널. 옆면에 비계.              5 무너진 꼭대기 층을 다시 쌓고 옥탑을 올림. 4층은 널.
     6 3층에 유리, 별채 지붕을 고침.                    7 아래 세 층을 칠하고 간판을 닮. 4층에 유리. 비계를 걷음.
     8 전부 칠하고 5층에 유리, 옥상 난간과 물탱크, 실외기.   9 옥상 텃밭·태양광·안테나, 마당에 등불과 의자, 게시판.
    10 깃발, 새 간판과 세로 간판, 줄무늬 차양, 진열창, 화단.
    연통(오른쪽 면을 타고 오름)과 1층 입구 자리는 모든 단계가 같다.
    mode: "day" 난로만 탄다(입구 불빛) / "night" 창과 등불까지 켜진다 / "off" 난로가 꺼졌다."""
    reset()
    fire = mode != "off"
    lit = mode == "night"
    HALF, R = 1.0, 0.40
    G, F, UP = 0.72, 0.58, 4                            # 1층 높이, 위층 높이, 위층 수
    TOP = G + F * UP
    SPAN = HALF * 2 - R                                 # 평평한 벽면의 길이
    def floor_z(k):
        return 0.0 if k == 0 else G + F * (k - 1)
    def on_x(t):                                        # 앞 오른쪽 면(+x) 위의 자리: t 는 0(둥근 모서리 쪽)~1(뒤)
        return -HALF + R + t * SPAN
    def on_y(t):                                        # 앞 왼쪽 면(-y) 위의 자리: t 는 0(둥근 모서리 쪽)~1(왼쪽 끝)
        return HALF - R - t * SPAN
    broken = level < 5
    painted = 0 if level < 7 else (3 if level == 7 else 5)
    table = {1: "hhbggggggg", 2: "hhhbgggggg", 3: "hhhhbbgggg", 4: "hhhhhbbggg"}
    windows = {k: table[k][level - 1] for k in table}

    # --- 마당 ---
    if level <= 2:
        box((0, 0, 0.01), (2.9, 2.9, 0.02), "soil")
        for n in range(7 if level == 1 else 3):         # 잡초
            a = n * 2.4 + 0.5
            rock((math.cos(a) * 1.28, math.sin(a) * 1.28 * (1 if n % 2 else -1) * 0.9 - 0.2, 0.05), (0.09, 0.09, 0.07), 110 + n, sub=1, rough=0.6, mat="herb")
    else:
        for i in range(8):
            for j in range(8):
                h = (i * 7 + j * 13 + i * j * 3) % 5
                box(((i - 3.5) * 0.366, (j - 3.5) * 0.366, 0.02 + h * 0.004), (0.34, 0.34, 0.04 + h * 0.008),
                    "paving" if (i + j * 2 + h) % 3 else "paving2", rot_z=(h - 2) * 0.012)

    # --- 별채 (왼쪽의 낮은 한 층) ---
    ax0, ax1, ay0, ay1, ah = -1.42, -HALF, -0.92, 0.30, 0.62
    awall = "cream" if painted == 5 else "ruinwall"
    box(((ax0 + ax1) / 2, (ay0 + ay1) / 2, ah / 2), (ax1 - ax0, ay1 - ay0, ah), awall)
    if level >= 6:
        box(((ax0 + ax1) / 2, (ay0 + ay1) / 2, ah + 0.03), (ax1 - ax0 + 0.08, ay1 - ay0 + 0.08, 0.05), "rust" if level < 9 else "tile")
        for n in range(4):
            box((ax0 + 0.05 + n * 0.11, (ay0 + ay1) / 2, ah + 0.06), (0.02, ay1 - ay0 + 0.08, 0.02), "iron")
    else:
        box(((ax0 + ax1) / 2, 0.0, ah + 0.02), (ax1 - ax0, 0.55, 0.04), "ruinwall")   # 반쯤 남은 지붕
        box(((ax0 + ax1) / 2, -0.55, ah - 0.02), (ax1 - ax0 - 0.06, 0.66, 0.02), "dark")
    box(((ax0 + ax1) / 2, ay0 - 0.008, 0.34), (0.22, 0.02, 0.26), "dark" if level < 6 else ("warm" if lit else "glass"))

    # --- 몸통: 층마다 벽 → 창 띠 → 층 사이 띠 ---
    for k in range(UP + 1):
        z0 = floor_z(k)
        z1 = z0 + (G if k == 0 else F)
        wall = "cream" if k < painted else ("newwall" if k == UP and not broken else "ruinwall")
        if k == UP and broken:                          # 무너진 꼭대기 층: 뒤 왼쪽만 남았다
            box((-0.38, 0.40, z0 + 0.24), (1.22, 1.18, 0.48), wall)
            box((-0.70, 0.60, z0 + 0.52), (0.56, 0.78, 0.14), wall)
            box((0.26, 0.74, z0 + 0.12), (0.50, 0.50, 0.24), wall)
            box((-0.38, 0.40, z0 + 0.30), (0.80, 1.20, 0.16), "dark")
            box((-0.38, 0.40, z0 + 0.30), (1.24, 0.70, 0.16), "dark")
            for x, y, hgt, lean in ((0.30, -0.42, 0.46, 0.25), (0.70, 0.14, 0.36, -0.3), (-0.14, -0.74, 0.32, 0.2), (0.72, -0.56, 0.24, 0.4), (0.10, 0.10, 0.30, -0.2), (-0.60, -0.50, 0.38, 0.3)):
                box((x, y, z0 + hgt / 2), (0.022, 0.022, hgt), "rust", rot=(lean, lean * 0.6, 0))
            for n, (x, y) in enumerate(((0.42, -0.14), (0.08, -0.56), (0.64, 0.36), (-0.50, -0.64), (0.30, 0.20), (-0.80, -0.20))):
                rock((x, y, z0 + 0.05), (0.15, 0.12, 0.08), 20 + n, sub=1, rough=0.35, mat="ruinwall")
            continue
        rounded_block(z0, z1, HALF, R, wall)
        if wall == "ruinwall":                          # 금 간 벽
            for n in range(3):
                t = 0.2 + ((n * 7 + k * 3) % 6) * 0.12
                box((HALF + 0.004, on_x(t), z0 + 0.10 + n * 0.02), (0.01, 0.015, 0.20), "dark", rot=(0.5 - n * 0.4, 0, 0))
                box((on_y(t * 0.9), -HALF - 0.004, z0 + 0.09 + n * 0.02), (0.015, 0.01, 0.18), "dark", rot=(0, 0.5 - n * 0.4, 0))
        if k == 0:
            continue
        kind = windows[k]
        wz0, wz1 = z0 + 0.15, z1 - 0.10
        wzc, wh = (wz0 + wz1) / 2, wz1 - wz0
        if kind == "h":
            rounded_block(wz0, wz1, HALF, R, "dark", grow=0.006)
            for n in range(7):                          # 깨진 벽 조각이 창 자리를 불규칙하게 가린다
                t = (n + 0.5) / 7
                hgt = 0.08 + ((n * 5 + k * 3) % 4) * 0.055
                box((HALF, on_x(t), wz0 + hgt / 2), (0.05, 0.12, hgt), wall)
                box((on_y(t) + 0.05, -HALF, wz1 - hgt / 2), (0.12, 0.05, hgt), wall)
        elif kind == "b":
            rounded_block(wz0, wz1, HALF, R, "dark", grow=0.006)
            for n in range(12):                         # 널로 막은 창 (틈이 보인다)
                t = (n + 0.5) / 12
                if (n + k) % 5 == 3:
                    continue
                box((HALF + 0.012, on_x(t), wzc), (0.02, 0.11, wh + 0.03), "oldwood" if n % 2 else "wood")
                box((on_y(t), -HALF - 0.012, wzc), (0.11, 0.02, wh + 0.03), "wood" if n % 2 else "oldwood")
        else:
            rounded_block(wz0, wz1, HALF, R, "glass", grow=0.006)
            for n in range(6):                          # 창살, 불 켜진 창
                t = (n + 0.5) / 6
                if lit and (n * 3 + k * 5 + level * 2) % 5 in (0, 3):
                    box((HALF + 0.008, on_x(t), wzc), (0.01, SPAN / 6 - 0.05, wh - 0.03), "warm")
                if lit and (n * 2 + k * 3 + level) % 5 in (1, 4):
                    box((on_y(t), -HALF - 0.008, wzc), (SPAN / 6 - 0.05, 0.01, wh - 0.03), "warm")
            for n in range(7):
                t = n / 6
                box((HALF + 0.012, on_x(t), wzc), (0.02, 0.03, wh), wall)
                box((on_y(t), -HALF - 0.012, wzc), (0.03, 0.02, wh), wall)
            box((HALF + 0.012, on_x(0.5), wzc + 0.03), (0.02, SPAN, 0.02), wall)     # 가로 창살
            box((on_y(0.5), -HALF - 0.012, wzc + 0.03), (SPAN, 0.02, 0.02), wall)
            if level >= 8 and k % 2 == 0:               # 실외기
                box((HALF + 0.07, on_x(0.86), z0 + 0.07), (0.10, 0.16, 0.11), "steel")
                box((HALF + 0.125, on_x(0.86), z0 + 0.07), (0.01, 0.10, 0.07), "iron")
        rounded_block(z0 - 0.03, z0 + 0.035, HALF, R, wall, grow=0.035)             # 층 사이 띠
    roof_z = TOP if not broken else G + F * (UP - 1)
    rounded_block(roof_z - 0.02, roof_z + 0.09, HALF, R, "cream" if painted == 5 else "ruinwall", grow=0.035)
    rounded_block(roof_z + 0.07, roof_z + 0.095, HALF - 0.08, R - 0.06, "paving2")

    # --- 1층: 입구(앞 왼쪽 면), 가게 창(앞 오른쪽 면) ---
    glow = "ember" if fire else "dark"
    dx = on_y(0.50)                                     # 입구 가운데
    if level == 1:
        box((dx, -HALF - 0.005, 0.28), (0.60, 0.03, 0.50), glow)      # 뚫린 벽 안의 난로 불빛
        box((dx - 0.05, -HALF - 0.012, 0.28), (0.05, 0.03, 0.50), "ruinwall")
        box((HALF + 0.005, on_x(0.45), 0.34), (0.03, 0.80, 0.38), "dark")
    else:
        box((dx, -HALF - 0.012, 0.29), (0.44, 0.03, 0.58), "oldwood")  # 문틀과 문
        box((dx, -HALF - 0.022, 0.28), (0.36, 0.02, 0.52), glow)
        box((dx, -HALF - 0.028, 0.28), (0.02, 0.02, 0.52), "oldwood")
        sy = on_x(0.45)
        if level >= 10:
            box((HALF + 0.012, sy, 0.34), (0.02, 0.92, 0.40), "glass")  # 진열창
            if lit:
                box((HALF + 0.018, sy, 0.34), (0.01, 0.84, 0.32), "warm")
            for n in range(4):
                box((HALF + 0.022, sy - 0.46 + n * 0.307, 0.34), (0.02, 0.03, 0.40), "cream")
            for n, m in enumerate(("cloth", "sign", "gold")):           # 진열한 물건
                box((HALF + 0.024, sy - 0.30 + n * 0.30, 0.24), (0.01, 0.12, 0.12), m)
        elif level >= 3:
            for n in range(7):                                          # 널로 막은 가게 창
                box((HALF + 0.012, sy - 0.40 + n * 0.135, 0.34), (0.02, 0.115, 0.40), "oldwood" if n % 2 else "wood")
            box((HALF + 0.022, sy, 0.34), (0.02, 0.95, 0.04), "oldwood", rot=(0.35, 0, 0))
        else:
            box((HALF + 0.005, sy, 0.34), (0.03, 0.80, 0.38), "dark")
        if level < 7:                                                   # 천막
            box((dx, -HALF - 0.14, 0.66), (0.72, 0.28, 0.02), "cloth", rot=(-0.35, 0, 0))
            for x in (dx - 0.33, dx + 0.33):
                box((x, -HALF - 0.26, 0.30), (0.03, 0.03, 0.60), "oldwood")
        else:                                                           # 간판과 차양
            sign = "sign" if level >= 10 else "rust"
            box((on_y(0.5), -HALF - 0.035, G - 0.05), (SPAN - 0.1, 0.04, 0.16), sign)
            box((HALF + 0.035, on_x(0.5), G - 0.05), (0.04, SPAN - 0.1, 0.16), sign)
            for n in range(5):                                          # 차양 (10단계는 줄무늬)
                stripe = "paper" if level >= 10 and n % 2 else "cloth"
                box((dx - 0.30 + n * 0.15, -HALF - 0.14, 0.62), (0.15, 0.26, 0.02), stripe, rot=(-0.4, 0, 0))
            if level >= 10:
                for n in range(5):
                    box((on_y(0.5) - 0.44 + n * 0.22, -HALF - 0.06, G - 0.05), (0.12, 0.01, 0.08), "paper")
                    box((HALF + 0.06, on_x(0.5) - 0.44 + n * 0.22, G - 0.05), (0.01, 0.12, 0.08), "paper")
                box((HALF + 0.10, on_x(0.03), G + F * 1.5), (0.16, 0.05, F * 2.2), "sign")        # 세로 간판
                for n in range(4):
                    box((HALF + 0.10, on_x(0.03) - 0.03, G + F * 0.7 + n * 0.30), (0.10, 0.01, 0.16), "paper")
    if level >= 2:                                                      # 물자 통과 상자
        for n, (x, y) in enumerate(((dx + 0.42, -HALF - 0.16), (dx + 0.56, -HALF - 0.30))[: 1 if level >= 9 else 2]):
            cyl((x, y, 0.15), 0.10, 0.30, "rust" if n else "steel", verts=10)
        box((dx - 0.50, -HALF - 0.16, 0.10), (0.20, 0.20, 0.20), "wood")
        box((dx - 0.48, -HALF - 0.17, 0.27), (0.15, 0.15, 0.14), "oldwood", rot_z=0.3)
    if level >= 9:                                                      # 자판기
        box((dx + 0.52, -HALF - 0.11, 0.26), (0.24, 0.18, 0.52), "sign")
        box((dx + 0.52, -HALF - 0.205, 0.32), (0.18, 0.01, 0.26), "warm" if lit else "glass")
    if fire:
        bpy.ops.object.light_add(type="POINT", location=(dx, -HALF - 0.4, 0.3))
        bpy.context.object.data.energy = 3.0
        bpy.context.object.data.color = (1.0, 0.5, 0.15)

    # --- 연통: 오른쪽 면 뒤편을 타고 옥상 위까지 ---
    px, py = HALF + 0.08, on_x(0.80)
    cyl((px, py, 0.30 + (TOP + 0.55 - 0.30) / 2), 0.05, TOP + 0.55 - 0.30, "iron", verts=10)
    cyl((px, py, TOP + 0.57), 0.075, 0.05, "iron", verts=10)
    cyl((px - 0.05, py, 0.30), 0.05, 0.16, "iron", rot=(0, math.radians(90), 0), verts=10)
    for z in (0.75, 1.40, 2.05, 2.70):
        cyl((px, py, z), 0.062, 0.03, "rust", verts=10)
    print("CHIMNEY", round((px + py) * 16), round(-24 + (px - py) * 8 - (TOP + 0.60) * 19.6))
    print("DOOR", round((dx - HALF) * 16), round(-24 + (dx + HALF) * 8 - 0.28 * 19.6))

    # --- 폐허의 흔적: 잔해, 덩굴 ---
    if level <= 2:
        spots = ((1.30, -0.90), (0.90, -1.32), (-0.60, -1.36), (1.34, 0.20), (0.30, -1.38), (1.30, 0.90), (1.10, -1.20), (-1.20, -1.30))
        for n, (x, y) in enumerate(spots[: 8 if level == 1 else 2]):
            rock((x, y, 0.06), (0.16, 0.13, 0.09), 30 + n, sub=1, rough=0.35, mat="ruinwall")
    if level <= 6:
        vines = ((HALF + 0.02, on_x(0.55), 1.0, 0.55), (HALF + 0.02, on_x(0.65), 1.7, 0.4), (on_y(0.85), -HALF - 0.02, 1.4, 0.55), (on_y(0.95), -HALF - 0.02, 0.8, 0.45),
                 (HALF + 0.02, on_x(0.25), 2.2, 0.35), (on_y(0.75), -HALF - 0.02, 2.1, 0.3), (ax0 + 0.2, ay0 - 0.02, 0.4, 0.35))
        for n, (x, y, z, size) in enumerate(vines[: 7 if level <= 4 else 3]):
            flat_x = abs(x - (HALF + 0.02)) < 0.001
            rock((x, y, z), (0.03, 0.28 * size, 0.60 * size) if flat_x else (0.28 * size, 0.03, 0.60 * size), 50 + n, sub=2, rough=0.6, mat="herb")
    if 4 <= level <= 6:                                                 # 비계 (앞 오른쪽 면)
        sx = HALF + 0.20
        for t in (0.05, 0.40, 0.72):
            box((sx, on_x(t), (roof_z + 0.2) / 2), (0.035, 0.035, roof_z + 0.2), "oldwood")
        for n in range(1, UP + 1 if level > 4 else UP - 1):
            box((sx - 0.07, on_x(0.38), floor_z(n) + 0.02), (0.22, SPAN * 0.72, 0.03), "wood")
        for n in range(2):
            box((sx, on_x(0.22 + n * 0.34), G * 0.6 + n * F * 2), (0.03, 0.03, 1.1), "oldwood", rot=(0.62 * (1 if n == 0 else -1), 0, 0))

    # --- 옥상 ---
    if level >= 5:                                                      # 옥탑 (계단실)
        box((-0.50, 0.52, TOP + 0.30), (0.56, 0.60, 0.42), "cream" if painted == 5 else "newwall")
        box((-0.50, 0.52, TOP + 0.53), (0.64, 0.68, 0.05), "paving2")
        box((-0.50, 0.21, TOP + 0.26), (0.20, 0.02, 0.32), "oldwood" if level < 8 else "iron")
    if level >= 8:
        for n in range(7):                                              # 난간
            t = n / 6
            box((on_y(t), -HALF + 0.03, TOP + 0.19), (0.02, 0.02, 0.20), "steel")
            box((HALF - 0.03, on_x(t), TOP + 0.19), (0.02, 0.02, 0.20), "steel")
        box((on_y(0.5), -HALF + 0.03, TOP + 0.29), (SPAN, 0.02, 0.02), "steel")
        box((HALF - 0.03, on_x(0.5), TOP + 0.29), (0.02, SPAN, 0.02), "steel")
        cyl((0.30, 0.56, TOP + 0.36), 0.22, 0.36, "steel", verts=14)   # 물탱크
        cyl((0.30, 0.56, TOP + 0.555), 0.23, 0.03, "rust", verts=14)
        cyl((0.30, 0.56, TOP + 0.44), 0.225, 0.025, "iron", verts=14)
        for a in (0, 120, 240):
            box((0.30 + math.cos(math.radians(a)) * 0.17, 0.56 + math.sin(math.radians(a)) * 0.17, TOP + 0.14), (0.03, 0.03, 0.10), "iron")
    if level >= 9:
        box((0.36, -0.46, TOP + 0.15), (0.62, 0.28, 0.10), "oldwood")   # 옥상 텃밭
        rock((0.36, -0.46, TOP + 0.22), (0.28, 0.11, 0.06), 85, sub=2, rough=0.5, mat="herb")
        for n in range(3):                                              # 태양광
            box((-0.56 + n * 0.25, -0.40, TOP + 0.20), (0.22, 0.34, 0.02), "glass", rot=(0.45, 0, 0))
            box((-0.56 + n * 0.25, -0.27, TOP + 0.15), (0.02, 0.02, 0.12), "iron")
        ax, ay = 0.66, 0.10                                             # 안테나
        box((ax, ay, TOP + 0.50), (0.02, 0.02, 0.84), "iron")
        for z, w in ((0.84, 0.34), (0.72, 0.26), (0.60, 0.18)):
            box((ax, ay, TOP + z), (w, 0.02, 0.02), "steel", rot_z=math.radians(45))
    if level >= 10:
        fx, fy = -0.86, -0.86                                           # 깃대와 깃발
        cyl((fx, fy, TOP + 0.55), 0.022, 0.92, "oldwood", verts=8)
        box((fx - 0.18, fy - 0.18, TOP + 0.80), (0.46, 0.02, 0.32), "cloth", rot_z=math.radians(45))
        box((fx - 0.18, fy - 0.18, TOP + 0.80), (0.47, 0.025, 0.06), "paper", rot_z=math.radians(45))

    # --- 마당의 살림: 게시판, 등불, 의자, 화단 ---
    if level >= 9:
        for y in (0.70, 1.26):                                          # 게시판 (오른쪽 가장자리)
            box((1.36, y, 0.40), (0.05, 0.05, 0.80), "oldwood")
        box((1.365, 0.98, 0.58), (0.04, 0.60, 0.36), "wood")
        box((1.36, 0.98, 0.80), (0.14, 0.70, 0.04), "oldwood")
        for y, z, w in ((0.82, 0.62, 0.15), (1.02, 0.56, 0.12), (1.14, 0.66, 0.09)):
            box((1.39, y, z), (0.01, w, 0.15), "paper")
        for lx, ly in ((-1.36, -1.36), (1.38, 1.38), (1.38, -1.38)):
            box((lx, ly, 0.52), (0.045, 0.045, 1.04), "iron")
            box((lx, ly, 1.09), (0.12, 0.12, 0.14), "lamp" if lit else "steel")
            box((lx, ly, 1.18), (0.17, 0.17, 0.04), "iron")
            box((lx, ly, 0.03), (0.11, 0.11, 0.06), "iron")
        for bx, by, along_x in ((1.36, -0.50, False), (-0.10, -1.38, True)):
            box((bx, by, 0.18), (0.50, 0.16, 0.05) if along_x else (0.16, 0.50, 0.05), "wood")
            for k in (-1, 1):
                box((bx + (k * 0.19 if along_x else 0), by + (0 if along_x else k * 0.19), 0.09), (0.05, 0.13, 0.16) if along_x else (0.13, 0.05, 0.16), "oldwood")
    if level >= 10:
        for px2, py2, seed in ((-0.90, -1.36, 1), (0.70, -1.36, 2), (1.36, 0.10, 3)):
            box((px2, py2, 0.09), (0.30, 0.18, 0.14), "oldwood")
            rock((px2, py2, 0.20), (0.14, 0.08, 0.07), 80 + seed, sub=2, rough=0.5, mat="herb")
            for bx in (-0.06, 0.05):
                rock((px2 + bx, py2 - 0.02, 0.27), (0.028, 0.028, 0.022), 90 + seed, sub=1, rough=0.1, mat="bloom")
    scale = 2.25                                         # 3x3 칸의 높은 그림: 144px 로 찍는다 (축척은 그대로)
    render("plaza_%d_%s" % (level, mode), n=3, ortho=2.8284 * scale, res=int(512 * scale),
           look_z=(32 * scale - 24) / (22.627 * math.cos(math.radians(30))))


def rain_barrels(stage=1):
    """빗물 수집기 앞에 늘어선 물통 셋: 파란 플라스틱 통(뚜껑 없이 물이 찼다), 널 뚜껑을 반쯤 덮은 녹슨 드럼통, 양동이를 얹은 풀빛 통.
    X 방향(화면 오른쪽 아래)으로 늘어선다. build_sprites 가 테두리에 맞춰 잘라 건물 그림 앞에 붙인다.
    2단계: 가운데가 쇠틀에 든 큰 물탱크로 바뀐다. 3단계: 왼쪽이 다리 달린 높은 물탱크로 바뀌고 관으로 잇는다."""
    reset()
    r, h = 0.185, 0.46
    for n, (mat, x) in enumerate((("drum_blue", -0.50), ("rust", 0.0), ("drum_olive", 0.50))):
        if n == 1 and stage >= 2:                                      # 쇠틀에 든 네모 물탱크
            box((x, 0, 0.04), (0.42, 0.40, 0.08), "wood")
            box((x, 0, 0.32), (0.36, 0.34, 0.46), "paper")
            box((x, 0, 0.24), (0.37, 0.35, 0.22), "water")
            for dx in (-0.19, 0.0, 0.19):
                for dy in (-0.18, 0.18):
                    box((x + dx, dy, 0.32), (0.02, 0.02, 0.50), "steel")
            for z in (0.14, 0.34, 0.56):
                box((x, -0.18, z), (0.40, 0.02, 0.02), "steel")
                box((x + 0.19, 0, z), (0.02, 0.38, 0.02), "steel")
            cyl((x, 0, 0.57), 0.07, 0.03, "drum_blue", verts=10)
            continue
        if n == 0 and stage >= 3:                                      # 다리 달린 높은 물탱크
            for dx in (-0.14, 0.14):
                for dy in (-0.14, 0.14):
                    box((x + dx, dy, 0.33), (0.035, 0.035, 0.66), "iron")
            box((x, -0.14, 0.34), (0.44, 0.02, 0.02), "rust", rot=(0, 0.9, 0))
            box((x + 0.14, 0, 0.34), (0.02, 0.44, 0.02), "rust", rot=(0.9, 0, 0))
            box((x, 0, 0.67), (0.38, 0.38, 0.03), "oldwood")
            cyl((x, 0, 0.90), 0.20, 0.44, "steel", verts=16)
            for z in (0.74, 0.90, 1.06):
                cyl((x, 0, z), 0.208, 0.03, "rust", verts=16)
            cyl((x, 0, 1.14), 0.17, 0.05, "rust", verts=16)
            cyl((x, 0, 1.18), 0.09, 0.04, "iron", verts=10)
            box((x + 0.22, 0, 0.62), (0.03, 0.03, 0.30), "steel")       # 내려오는 관
            box((x + 0.34, 0, 0.60), (0.24, 0.03, 0.03), "steel")
            continue
        cyl((x, 0, h / 2), r, h, mat, verts=16)
        for z in (0.10, 0.25, 0.40):                                   # 테
            cyl((x, 0, z), r + 0.012, 0.035, "iron" if n == 1 else mat, verts=16)
        cyl((x, 0, h + 0.004), r - 0.02, 0.01, "dark", verts=16)        # 통 안쪽 그늘
        if n == 0:
            cyl((x, 0, h + 0.006), r - 0.05, 0.012, "water", verts=14)  # 찰랑이는 물
            box((x - 0.04, 0.03, h + 0.014), (0.06, 0.02, 0.005), "steel")   # 물에 비친 하늘빛
        elif n == 1:
            for k in range(3):                                         # 반쯤 덮은 널 뚜껑
                box((x - 0.10 + k * 0.085, 0.04, h + 0.03), (0.075, 0.36, 0.025), "wood" if k % 2 else "oldwood", rot_z=0.12)
        else:
            cyl((x + 0.02, -0.02, h + 0.09), 0.085, 0.15, "steel", verts=10)   # 얹어 둔 양동이
            cyl((x + 0.02, -0.02, h + 0.165), 0.07, 0.01, "water", verts=10)
    render(staged("rain_barrels", stage))


JOBS = {"rain_barrels": rain_barrels, "cave": cave, "fishing_spot": fishing_spot, "kitchen": kitchen, "nursery": nursery, "cave_deep": lambda: cave(2, veins=True), "herb_garden": herb_garden, "bridge_broken": lambda: bridge(False), "bridge_fixed": lambda: bridge(True), "cave_1": lambda: cave(1), "rock_0": lambda: boulder(0), "rock_1": lambda: boulder(1), "rock_2": lambda: boulder(2), "woodpile": woodpile, "stove_on": lambda: stove(True), "stove_off": lambda: stove(False),
        "carry_log": lambda: carried("log"), "carry_ore": lambda: carried("ore"), "carry_bucket": lambda: carried("bucket")}
for _st in (1, 2, 3):
    for _k in ("post", "xp", "xn", "yp", "yn"):
        JOBS[("wall_" if _st == 1 else "wall_%d_" % _st) + _k] = lambda k=_k, st=_st: wall_piece(k, st)
    for _ax in ("x", "y"):
        JOBS[("gate_" if _st == 1 else "gate_%d_" % _st) + _ax] = lambda ax=_ax, st=_st: gate(ax, st)
for _st in (2, 3):
    for _fn in (woodpile, herb_garden, nursery, fishing_spot, rain_barrels):
        JOBS[staged(_fn.__name__, _st)] = lambda fn=_fn, st=_st: fn(st)
    JOBS["garden_extra_%d" % _st] = lambda st=_st: garden_extra(st)
for _lv in range(1, 11):
    for _mode in ("day", "night", "off"):
        JOBS["plaza_%d_%s" % (_lv, _mode)] = lambda lv=_lv, mode=_mode: plaza(lv, mode)
only = sys.argv[sys.argv.index("--") + 2:]          # 이름을 주면 그것만 다시 찍는다
for job in (only or JOBS):
    JOBS[job]()
