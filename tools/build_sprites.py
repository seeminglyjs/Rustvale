"""assets/source 의 원본 에셋을 게임용 스프라이트(assets/sprites)로 가공한다.

    python -I tools/build_sprites.py

- 원본(64x32 타일 기준)을 절반 크기(32x16 타일)로 줄인다.
- 색을 바랜 톤으로 바꿔 '아늑한 아포칼립스' 분위기에 맞춘다.
- 원본에 없는 건물(모닥불, 텃밭, 빗물 수집기, 장작 패는 곳)과 생존자는 임시 도트로 직접 그린다.
- 물체 스프라이트는 모두 "이미지 아래쪽 가운데 = 차지하는 칸들의 맨 아래 꼭짓점"이 되게 맞춘다.

그림을 바꾸고 싶으면 assets/sprites 의 PNG를 같은 이름·같은 기준점으로 갈아 끼우면 된다.
"""
import colorsys
import math
import os
import random
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "source", "isometric-village-builder", "free-art-isometric")
OUT = os.path.join(ROOT, "assets", "sprites")

TW, TH = 32, 16  # 게임 속 타일 한 칸 (화면 픽셀)
OUTLINE = (38, 28, 24, 255)


# --- 공통 도구 -------------------------------------------------------------

def load(rel):
    return Image.open(os.path.join(SRC, rel)).convert("RGBA")


def save(im, name):
    im.save(os.path.join(OUT, name + ".png"))
    print("%-18s %s" % (name, im.size))


def half(im):
    """절반으로 줄이고 반투명 가장자리를 정리한다."""
    w, h = im.size
    small = im.resize((max(w // 2, 1), max(h // 2, 1)), Image.BOX)
    px = small.load()
    for y in range(small.height):
        for x in range(small.width):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 255) if a >= 110 else (0, 0, 0, 0)
    return small


def tone(im, sat=0.78, val=0.97, dry=0.75, tint=None, tint_amount=0.0):
    """바랜 톤: 채도를 낮추고, 풀색은 마른 올리브색으로 돌린다. tint 는 전체에 덧입히는 색."""
    out = im.copy()
    px = out.load()
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if r + g + b < 24:  # 원본의 새까만 그림자는 반투명하게
                px[x, y] = (20, 14, 10, 90)
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
            if 0.17 < h < 0.47:  # 초록 계열 → 누런 풀색
                h = h + (0.15 - h) * dry
                s *= 0.8
                v *= 0.92
            s *= sat
            v *= val
            r2, g2, b2 = colorsys.hsv_to_rgb(h, min(s, 1.0), min(v, 1.0))
            if tint is not None:
                lum = 0.3 * r2 + 0.59 * g2 + 0.11 * b2
                r2 += (tint[0] / 255.0 * lum * 1.6 - r2) * tint_amount
                g2 += (tint[1] / 255.0 * lum * 1.6 - g2) * tint_amount
                b2 += (tint[2] / 255.0 * lum * 1.6 - b2) * tint_amount
            px[x, y] = (int(max(0, min(1, r2)) * 255), int(max(0, min(1, g2)) * 255),
                        int(max(0, min(1, b2)) * 255), a)
    return out


def anchored(im, ax, ay):
    """(ax, ay) 가 결과 이미지의 아래쪽 가운데가 되도록 캔버스를 다시 잡는다."""
    half_w = max(ax, im.width - ax)
    canvas = Image.new("RGBA", (half_w * 2, ay), (0, 0, 0, 0))
    canvas.alpha_composite(im.crop((0, 0, im.width, ay)), (half_w - ax, 0))
    bbox = canvas.getbbox()
    top = bbox[1] if bbox else 0
    return canvas.crop((0, top, canvas.width, canvas.height))


def diamond_mask():
    m = Image.new("L", (TW, TH), 0)
    px = m.load()
    for r in range(TH):
        hw = 2 * (r + 1) if r < TH // 2 else 2 * (TH - r)
        for x in range(TW // 2 - hw, TW // 2 + hw):
            px[x, r] = 255
    return m


def canvas(w, h):
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def shade(c, k):
    return tuple(int(max(0, min(255, v * k))) for v in c[:3]) + (255,)


# --- 땅 타일 ---------------------------------------------------------------

def build_tiles():
    sheet = load("til-isom/tille1.png")
    mask = diamond_mask()
    # 첫 줄: 풀, 모래, 물, 어두운 돌, 갈색 자갈, 회색 자갈
    for name, col, kw in [
        ("tile_path", 5, dict(sat=0.5, val=0.78)),
        ("tile_plaza", 4, dict(sat=0.5, val=0.72)),
    ]:
        src = sheet.crop((col * 64, 0, col * 64 + 64, 32))
        small = tone(half(src), **kw)
        # 가장자리 틈이 생기지 않게 평균색 마름모를 깔고 그 위에 얹는다
        pixels = [p for p in small.get_flattened_data() if p[3] > 0]
        avg = tuple(sum(p[i] for p in pixels) // len(pixels) for i in range(3)) + (255,)
        tile = Image.new("RGBA", (TW, TH), avg)
        tile.alpha_composite(small)
        tile.putalpha(mask)
        save(tile, name)


GRASS = [(52, 76, 42, 255), (62, 88, 46, 255), (74, 100, 50, 255), (88, 114, 56, 255), (104, 130, 62, 255)]
DIRT = [(78, 62, 46, 255), (96, 78, 56, 255), (112, 92, 64, 255), (128, 106, 74, 255)]


def blob_noise(w, h, cell, rng):
    """굵은 얼룩 무늬 (0~1). cell 픽셀마다 값을 뽑아 부드럽게 잇는다."""
    gw, gh = w // cell + 2, h // cell + 2
    grid = [[rng.random() for _ in range(gw)] for _ in range(gh)]
    out = [[0.0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            fx, fy = x / cell, y / cell
            x0, y0 = int(fx), int(fy)
            tx, ty = fx - x0, fy - y0
            a = grid[y0][x0] * (1 - tx) + grid[y0][x0 + 1] * tx
            b = grid[y0 + 1][x0] * (1 - tx) + grid[y0 + 1][x0 + 1] * tx
            out[y][x] = a * (1 - ty) + b * ty
    return out


def build_ground():
    """풀 타일 변형과, 타일 위에 흩뿌리는 덧그림(짙은 풀 자리, 흙 자리, 풀 뭉치·돌멩이·나뭇조각)."""
    mask = diamond_mask()
    for i in range(4):
        rng = random.Random(100 + i)
        n = blob_noise(TW, TH, 5, rng)
        tile = Image.new("RGBA", (TW, TH), GRASS[1])
        px = tile.load()
        for y in range(TH):
            for x in range(TW):
                v = n[y][x]
                c = GRASS[1] if v < 0.42 else (GRASS[2] if v < 0.72 else GRASS[1])
                if v < 0.2:
                    c = GRASS[0]
                px[x, y] = c
        for _ in range(26):  # 풀잎: 밝은 점 아래에 어두운 점
            x, y = rng.randint(1, TW - 2), rng.randint(1, TH - 2)
            px[x, y] = GRASS[3] if rng.random() < 0.8 else GRASS[4]
            px[x, y + 1] = GRASS[0]
        tile.putalpha(mask)
        save(tile, "tile_grass_%d" % i)

    def blob(name, w, h, palette, seed, speck=None):
        rng = random.Random(seed)
        n = blob_noise(w, h, 4, rng)
        im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        px = im.load()
        for y in range(h):
            for x in range(w):
                e = ((x - w / 2 + 0.5) / (w / 2)) ** 2 + ((y - h / 2 + 0.5) / (h / 2)) ** 2
                e += (n[y][x] - 0.5) * 0.7
                if e > 1.0:
                    continue
                if e > 0.72 and (x + y) % 2:  # 가장자리는 한 칸 걸러 찍어 풀과 섞이게
                    continue
                v = n[y][x] + rng.uniform(-0.12, 0.12)
                px[x, y] = palette[0] if v < 0.36 else (palette[1] if v < 0.62 else palette[2])
        if speck:
            for _ in range(w // 6):
                x, y = rng.randint(4, w - 5), rng.randint(3, h - 4)
                if px[x, y][3]:
                    px[x, y] = speck
                    px[x, y + 1] = palette[0]
        save(im, name)

    for i in range(3):
        blob("decal_dirt_%d" % i, 46 - i * 6, 22 - i * 3, DIRT, 200 + i, speck=DIRT[3])
        blob("decal_shade_%d" % i, 50 - i * 8, 24 - i * 4, [GRASS[0], (46, 68, 40, 255), GRASS[1]], 220 + i)
    blob("decal_light_0", 40, 18, [GRASS[2], GRASS[3], GRASS[3]], 240, speck=GRASS[4])

    # 작은 덧그림: 풀 뭉치 4, 꽃 1, 돌멩이 2, 나뭇조각 1
    for i in range(4):
        rng = random.Random(300 + i)
        im, d = canvas(9, 8)
        for x in range(1, 8, rng.choice((1, 2))):
            h = rng.randint(2, 5)
            d.line((x, 7, x + rng.choice((-1, 0, 0, 1)), 7 - h), fill=GRASS[rng.choice((0, 2, 3))])
            d.point((x, 7 - h), fill=GRASS[4])
        save(im, "decal_tuft_%d" % i)
    im, d = canvas(9, 8)
    for x, y, c in ((2, 5, (226, 206, 96, 255)), (6, 3, (232, 226, 210, 255)), (4, 6, (226, 206, 96, 255))):
        d.line((x, y + 1, x, y + 2), fill=GRASS[3])
        d.point((x, y), fill=c)
    save(im, "decal_tuft_4")
    for i, (w, c) in enumerate(((5, (124, 120, 112, 255)), (3, (104, 100, 96, 255)))):
        im, d = canvas(9, 8)
        d.ellipse((2, 4, 2 + w, 7), fill=c, outline=(50, 46, 44, 255))
        d.point((3, 5), fill=shade(c, 1.3))
        save(im, "decal_tuft_%d" % (5 + i))
    im, d = canvas(9, 8)
    d.line((1, 6, 7, 3), fill=(108, 78, 50, 255))
    d.line((1, 7, 7, 4), fill=(64, 46, 34, 255))
    save(im, "decal_tuft_7")


WATER = [(18, 44, 50, 255), (24, 58, 62, 255), (32, 72, 74, 255), (58, 104, 100, 255)]
ALGAE = [(52, 92, 60, 255), (78, 120, 62, 255), (112, 150, 70, 255)]
REED = [(64, 96, 44, 255), (150, 170, 60, 255), (206, 210, 96, 255)]


def build_water():
    """연못: 짙은 청록 물, 물가의 물풀 낀 얕은 물, 물 위 덧그림(연잎·부들·물풀·타이어·쓰레기 봉지·그루터기·통나무)."""
    mask = diamond_mask()
    for i in range(3):
        rng = random.Random(500 + i)
        n = blob_noise(TW, TH, 6, rng)
        deep = Image.new("RGBA", (TW, TH), WATER[1])
        shal = Image.new("RGBA", (TW, TH), WATER[2])
        dp, sp = deep.load(), shal.load()
        for y in range(TH):
            for x in range(TW):
                v = n[y][x]
                dp[x, y] = WATER[0] if v < 0.4 else WATER[1]
                # 얕은 물: 물풀 얼룩을 한 칸 걸러 찍어 물과 섞는다
                if v > 0.62:
                    sp[x, y] = ALGAE[1] if (x + y) % 2 else ALGAE[0]
                elif v > 0.45:
                    sp[x, y] = ALGAE[0] if (x + y) % 2 else WATER[2]
                else:
                    sp[x, y] = WATER[2] if v > 0.25 else WATER[1]
        for _ in range(5):  # 잔물결 반짝임
            x, y = rng.randint(2, TW - 4), rng.randint(1, TH - 2)
            dp[x, y] = WATER[2]
            dp[x + 1, y] = WATER[3] if rng.random() < 0.3 else WATER[2]
        for _ in range(4):
            x, y = rng.randint(2, TW - 4), rng.randint(1, TH - 2)
            sp[x, y] = ALGAE[2]
        for t, name in ((deep, "tile_water_%d"), (shal, "tile_shallow_%d")):
            t.putalpha(mask)
            save(t, name % i)

    def ripple(d, cx, y, w):  # 물에 잠긴 밑동 둘레의 물결
        d.arc((cx - w, y - 2, cx + w, y + 2), 0, 180, fill=WATER[3])

    # 0, 1: 연잎
    for i in range(2):
        rng = random.Random(520 + i)
        im, d = canvas(20, 12)
        for _ in range(2 + i):
            x, y, r = rng.randint(4, 15), rng.randint(4, 8), rng.choice((2, 3))
            d.ellipse((x - r, y - r // 2 - 1, x + r, y + r // 2), fill=ALGAE[1], outline=ALGAE[0])
            d.line((x, y - 1, x + r, y - 1), fill=ALGAE[0])
            d.point((x - 1, y - 1), fill=ALGAE[2])
        save(im, "decal_water_%d" % i)
    # 2: 부들
    im, d = canvas(20, 26)
    for x, h in ((6, 20), (10, 16), (14, 22)):
        d.line((x, 23, x + (x - 10) // 3, 23 - h), fill=REED[0])
        tx = x + (x - 10) // 3
        d.line((tx, 23 - h, tx, 23 - h + 4), fill=(86, 54, 36, 255), width=2)
    d.line((8, 23, 4, 14), fill=REED[1]); d.line((12, 23, 16, 13), fill=REED[1])
    ripple(d, 10, 23, 7)
    save(im, "decal_water_2")
    # 3, 4: 누런 물풀
    for i in range(2):
        rng = random.Random(540 + i)
        im, d = canvas(20, 20)
        for k in range(4 + i):
            x = 6 + k * 2
            lean = rng.randint(-4, 4)
            h = rng.randint(8, 14)
            d.line((x, 17, x + lean // 2, 17 - h // 2, x + lean, 17 - h), fill=REED[1] if k % 2 else REED[0])
            d.point((x + lean, 17 - h), fill=REED[2])
        ripple(d, 10, 17, 6)
        save(im, "decal_water_%d" % (3 + i))
    # 5: 반쯤 잠긴 타이어
    im, d = canvas(20, 16)
    d.ellipse((4, 3, 16, 15), fill=(26, 28, 32, 255))
    d.ellipse((7, 6, 13, 12), fill=WATER[0])
    d.arc((4, 3, 16, 15), 200, 300, fill=(70, 72, 78, 255))
    d.rectangle((3, 11, 17, 15), fill=(0, 0, 0, 0))
    ripple(d, 10, 11, 8)
    save(im, "decal_water_5")
    # 6: 묶은 쓰레기 봉지
    im, d = canvas(20, 16)
    d.polygon([(5, 12), (7, 6), (10, 4), (13, 6), (15, 12)], fill=(40, 44, 48, 255))
    d.line((10, 4, 9, 1), fill=(40, 44, 48, 255)); d.line((10, 4, 12, 2), fill=(40, 44, 48, 255))
    d.line((8, 7, 9, 10), fill=(86, 92, 98, 255)); d.point((12, 7), fill=(86, 92, 98, 255))
    ripple(d, 10, 12, 6)
    save(im, "decal_water_6")
    # 7: 이끼 낀 그루터기
    im, d = canvas(20, 24)
    bark = [(52, 50, 38, 255), (78, 76, 54, 255), (104, 104, 70, 255)]
    d.polygon([(5, 20), (7, 6), (9, 8), (11, 4), (13, 7), (15, 20)], fill=bark[1])
    d.polygon([(11, 20), (11, 5), (13, 7), (15, 20)], fill=bark[0])
    d.line((8, 9, 7, 19), fill=bark[2]); d.line((10, 9, 10, 18), fill=bark[0])
    d.line((7, 6, 9, 8, 11, 4, 13, 7), fill=ALGAE[1])
    d.point((8, 12), fill=ALGAE[2]); d.point((12, 15), fill=ALGAE[1])
    ripple(d, 10, 20, 7)
    save(im, "decal_water_7")


# --- 원본 건물·소품 --------------------------------------------------------

def build_from_source():
    # 집 3종 → 쉼터 단계 (기준점은 원본에서 건물 바닥의 맨 아래 꼭짓점)
    # 고쳐 쓰는 집이라 이끼와 녹이 조금 남아 있다. 단계가 오를수록 말끔해진다.
    save(weather(tone(half(anchored(load("houses/1.png"), 95, 207))), 11, moss=0.55, rust=0.4), "shelter_1")
    save(weather(tone(half(anchored(load("houses/7.png"), 88, 212))), 12, moss=0.35, rust=0.25), "shelter_2")
    save(weather(tone(half(anchored(load("houses/2.1.png"), 124, 214))), 13, moss=0.2, rust=0.1), "shelter_3")

    # 고철 작업장: 집을 녹슨 철판 색으로 바꾸고 상자를 쌓아 둔다
    shop = tone(half(anchored(load("houses/7.png"), 88, 212)), sat=0.35, val=0.9,
                tint=(150, 110, 85), tint_amount=0.45)
    crate = tone(half(load("exterior-props/crate.png")), sat=0.6)
    w, h = shop.size
    out, _ = canvas(w + 28, h)
    out.alpha_composite(shop, (14, 0))
    out.alpha_composite(crate, (2, h - 34))
    out.alpha_composite(crate, (12, h - 26))
    out.alpha_composite(crate, (8, h - 44))
    save(weather(out, 21, moss=0.3, rust=1.0), "scrapyard")

    # 폐건물: 집을 바래고 어둡게 한 뒤 지붕과 벽을 뜯어내고 덩굴을 올린다 (아직 개척하지 않은 땅에 서 있다)
    for name, src, ax, ay, seed in [("ruin_1", "houses/1.png", 95, 207, 3), ("ruin_2", "houses/7.png", 88, 212, 8)]:
        ruin = tone(half(anchored(load(src), ax, ay)), sat=0.35, val=0.8, tint=(150, 150, 130), tint_amount=0.35)
        save(weather(ruined(ruin, seed), seed, moss=1.0, rust=0.7), name)

    tree = half(anchored(load("tree/tree1.png"), 37, 94))
    def grounded(t):  # 밑동에 짙은 그림자를 깔아 땅에 붙어 보이게 한다
        out, d = canvas(t.width, t.height + 3)
        cx = t.width // 2
        d.ellipse((cx - 15, t.height - 9, cx + 19, t.height + 2), fill=(18, 24, 16, 105))
        out.alpha_composite(t, (0, 0))
        return out.crop((0, 0, t.width, t.height))
    save(grounded(tone(tree, sat=0.85, val=0.66, dry=0.35)), "tree")
    save(grounded(tone(tree, sat=0.55, val=0.62, dry=0.9)), "tree_dry")

    for i in range(3):                              # 바위 세 가지 (블렌더 렌더). rock 은 건설 메뉴 등에서 쓰는 대표 그림
        save(prop_sprite("rock_%d" % i, colors=10, contrast=1.3), "rock_%d" % i)
    save(prop_sprite("rock_0", colors=10, contrast=1.3), "rock")
    lamp = tone(half(anchored(load("exterior-props/StreetLamp2.png"), 20, 94)), sat=0.6)
    save(lamp, "lamp")
    # 가로등의 밤 불빛(lamp_lights): 등갓 유리(위쪽의 밝은 점들)만 환하게. 둘레의 빛무리와 땅에 비친 빛은 게임이 그린다
    lights, _ = canvas(lamp.width, lamp.height)
    lp, sp = lights.load(), lamp.load()
    for y in range(3, 15):
        for x in range(lamp.width):
            if sp[x, y][3] == 255 and sum(sp[x, y][:3]) > 450:
                lp[x, y] = (255, 226, 156, 255) if y < 12 else (246, 190, 104, 255)
    save(lights, "lamp_lights")
    save(tone(half(anchored(load("exterior-props/crate.png"), 24, 47)), sat=0.6), "crate")


MOSS = [(92, 128, 50, 255), (122, 158, 58, 255), (150, 184, 70, 255), (70, 100, 46, 255)]
RUST = [(150, 82, 44, 255), (176, 100, 50, 255), (120, 64, 40, 255)]


def grain(im, amount, seed):
    """밋밋한 면에 원본 에셋 같은 자잘한 얼룩을 넣는다."""
    rng = random.Random(seed)
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a > 200 and rng.random() < 0.45:
                k = 1.0 + rng.uniform(-amount, amount)
                px[x, y] = (min(255, int(r * k)), min(255, int(g * k)), min(255, int(b * k)), a)
    return im


def weather(im, seed, moss=0.3, rust=0.2):
    """낡은 느낌: 위를 향한 가장자리에 이끼가 덮이고, 벽을 따라 녹물이 흘러내린다.

    moss, rust 는 0~1 정도의 세기.
    """
    rng = random.Random(seed)
    out = im.copy()
    src, px = im.load(), out.load()
    w, h = im.size
    solid = lambda x, y: 0 <= x < w and 0 <= y < h and src[x, y][3] > 200
    tops = [(x, y) for x in range(w) for y in range(h) if solid(x, y) and not solid(x, y - 1)]
    # 이끼: 윗가장자리 몇 군데에서 덩어리로 자라 아래로 조금 늘어진다
    for x, y in tops:
        if rng.random() < moss * 0.16:
            width = rng.randint(3, 9)
            for i in range(-width, width + 1):
                depth = max(1, int((1 - abs(i) / (width + 1)) * rng.randint(2, 5)))
                tx = x + i
                ty = next((yy for yy in range(max(y - 6, 0), min(y + 7, h)) if solid(tx, yy)), None)
                if ty is None:
                    continue
                for d in range(depth + (rng.random() < 0.25) * rng.randint(2, 6)):
                    if solid(tx, ty + d):
                        px[tx, ty + d] = MOSS[min(d, 1) if d < 2 else rng.choice((0, 3))] if d else MOSS[2]
    # 이끼 덩어리: 지붕(그림 위쪽 절반)에 군데군데 눌러앉는다
    box = im.getbbox()
    for _ in range(int(moss * 7)):
        bx = rng.randint(box[0] + 4, box[2] - 4)
        by = rng.randint(box[1] + 3, box[1] + (box[3] - box[1]) // 2)
        rx, ry = rng.randint(4, 9), rng.randint(2, 4)
        for yy in range(by - ry, by + ry + 1):
            for xx in range(bx - rx, bx + rx + 1):
                e = ((xx - bx) / rx) ** 2 + ((yy - by) / ry) ** 2
                if solid(xx, yy) and e <= 1.0 and rng.random() > e * 0.55:
                    px[xx, yy] = MOSS[2] if yy <= by - ry + 1 else (MOSS[1] if rng.random() < 0.6 else MOSS[0])
    # 녹물: 가장자리 아래 어딘가에서 시작해 세로로 흐른다
    for x, y in tops:
        if rng.random() < rust * 0.1:
            sy = y + rng.randint(3, 16)
            for d in range(rng.randint(4, 14)):
                if not solid(x, sy + d):
                    break
                r, g, b, a = px[x, sy + d]
                if g > r + 12:  # 이끼 위에는 흐르지 않는다
                    continue
                c = rng.choice(RUST)
                t = 0.75 - d * 0.04
                px[x, sy + d] = (int(r + (c[0] - r) * t), int(g + (c[1] - g) * t), int(b + (c[2] - b) * t), a)
    return out


def ruined(im, seed):
    """무너진 모습: 위쪽을 들쭉날쭉하게 뜯어내고, 구멍을 내고, 덩굴을 올린다."""
    rng = random.Random(seed)
    out = im.copy()
    px = out.load()
    w, h = out.size
    bbox = out.getbbox()
    top = bbox[1]
    # 지붕 한쪽이 내려앉은 선: x 에 따라 들쭉날쭉한 높이까지 지운다
    cut = top + rng.randint(18, 26)
    for x in range(w):
        if x % 3 == 0:
            cut += rng.randint(-3, 3)
        edge = cut - int((x / w) * 22) if seed % 2 else cut - int((1 - x / w) * 22)
        for y in range(0, max(edge, top)):
            if px[x, y][3] > 200:
                px[x, y] = (0, 0, 0, 0)
    for _ in range(5):  # 벽에 뚫린 구멍
        cx, cy, r = rng.randint(bbox[0] + 8, bbox[2] - 8), rng.randint(top + 30, h - 24), rng.randint(3, 5)
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                if 0 <= x < w and 0 <= y < h and px[x, y][3] > 200 and (x - cx) ** 2 + (y - cy) ** 2 <= r * r + rng.randint(-3, 3):
                    px[x, y] = (26, 22, 22, 255)
    vine = [(74, 96, 52, 255), (96, 118, 60, 255), (58, 78, 46, 255)]
    for _ in range(9):  # 덩굴: 아래에서 위로 기어오른다
        x, y = rng.randint(bbox[0] + 4, bbox[2] - 4), h - rng.randint(2, 14)
        for _ in range(rng.randint(10, 34)):
            if 0 <= x < w and 0 <= y < h and px[x, y][3] > 200:
                px[x, y] = rng.choice(vine)
                if rng.random() < 0.4 and x + 1 < w and px[x + 1, y][3] > 200:
                    px[x + 1, y] = rng.choice(vine)
            y -= 1
            x += rng.choice((-1, 0, 0, 1))
    return out


# --- 직접 그린 임시 도트 ----------------------------------------------------

def iso_diamond(d, cx, cy, hw, fill, outline=None):
    """가운데 (cx, cy), 반폭 hw 인 2:1 마름모."""
    pts = [(cx, cy - hw // 2), (cx + hw, cy), (cx, cy + hw // 2), (cx - hw, cy)]
    d.polygon(pts, fill=fill, outline=outline)


def build_campfire():
    """난로는 직접 그린다. 아래의 불 시트는 지금 쓰지 않지만 남겨 둔다 (열린 모닥불용). 타는 불은 pixelfx(MIT)의 campfire 효과 시트에서 잘라 쓴다.

    시트 다시 만들기: pixelfx 저장소에서
        node tools/render.mjs fire/campfire --sheet --no-actor --bg none
    결과(records/fire/campfire/campfire.png, .json)를 assets/source/pixelfx 에 넣는다.
    """
    # 드럼통으로 만든 무쇠 난로: 다리 셋, 앞쪽 쇠살 문(불빛), 둥근 뚜껑, 뒤쪽 굴뚝. 2x2 칸의 가운데에 선다.
    # campfire_base: 불 땔 때, campfire_off: 꺼졌을 때. 블렌더 렌더(stove_on / stove_off). 굴뚝 끝은 아래 꼭짓점에서 (+6, -59).
    # 마을 광장 본관(3x3 칸): 단계(1~10)마다 낮(plaza_N: 난로만 탄다), 난로가 꺼졌을 때(plaza_N_off),
    # 밤에 켜지는 불빛만 따로(plaza_N_lights: 밤 렌더에서 낮보다 환해진 점들. 게임이 밤의 어둠 위에 덧그린다).
    # 블렌더에서 144px 로 찍은 것을 가운데 104px 만 남기고, 모든 단계를 같은 높이(128px)로 자른다. 연통 끝은 아래 꼭짓점에서 (+28, -92).
    for level in range(1, 11):
        made = {}
        for name, src in (("plaza_%d" % level, "plaza_%d_day" % level), ("plaza_%d_night" % level, "plaza_%d_night" % level), ("plaza_%d_off" % level, "plaza_%d_off" % level)):
            cut = from_render(src, colors=48, contrast=1.3, sharpen=80)
            made[name] = outline_alpha(cut.crop((20, 16, 124, 144)))
            if not name.endswith("_night"):
                save(made[name], name)
        day, night = made["plaza_%d" % level], made["plaza_%d_night" % level]
        lights, _ = canvas(day.width, day.height)
        dp, np_, lp = day.load(), night.load(), lights.load()
        for y in range(day.height):
            for x in range(day.width):
                a, b = dp[x, y], np_[x, y]
                if b[3] == 255 and sum(b[:3]) - sum(a[:3]) > 110 and b[0] > 170:
                    lp[x, y] = b
        save(lights, "plaza_%d_lights" % level)

    # 불: 128x128, 30fps 90프레임 → 3프레임마다 하나씩 30장(10fps, 3초 반복)을 가로 한 줄로.
    # 원본 기준점(64, 112)이 불의 밑동이고, 여기서 16px 아래가 2x2 칸의 맨 아래 꼭짓점이다.
    sheet = Image.open(os.path.join(ROOT, "assets", "source", "pixelfx", "campfire.png")).convert("RGBA")
    fw, fh, step = 80, 112, 3
    strip = Image.new("RGBA", (fw * 30, fh), (0, 0, 0, 0))
    for i in range(30):
        f = i * step
        fx, fy = (f % 10) * 128, (f // 10) * 128
        strip.alpha_composite(sheet.crop((fx + 24, fy + 16, fx + 24 + fw, fy + 16 + fh)), (i * fw, 0))
    px = strip.load()  # 시트에 옅게 깔린 사각형 빛은 걷어 낸다 (게임에서 둥근 빛을 따로 그린다)
    for y in range(strip.height):
        for x in range(strip.width):
            if px[x, y][3] < 40:
                px[x, y] = (0, 0, 0, 0)
    save(strip, "campfire_fire")


def build_garden():
    """텃밭: 판자 테두리를 두른 두둑에 작물이 줄지어 빽빽하게 자란다 (2x2 칸).

    뒤쪽 줄부터 그려 앞줄이 뒷줄을 가린다. 줄마다 작물이 다르다 (누렇게 익은 곡식, 잎채소, 열매 달린 것).
    """
    rng = random.Random(77)
    L = W = 28
    im, d = canvas(72, 56)
    ox, oy = im.width // 2, im.height - 2 - L
    def P(x, y, z=0.0):
        return iso(ox, oy, x, y, z)
    soil = [(58, 42, 32, 255), (74, 54, 38, 255), (92, 68, 46, 255)]
    plank, plank_d = (122, 90, 58, 255), (84, 60, 42, 255)

    # 판자 테두리와 흙
    d.polygon([P(0, W), P(L, W), P(L, W, 3), P(0, W, 3)], fill=plank)
    d.polygon([P(L, 0), P(L, W), P(L, W, 3), P(L, 0, 3)], fill=plank_d)
    d.polygon([P(0, 0, 3), P(L, 0, 3), P(L, W, 3), P(0, W, 3)], fill=shade(plank, 1.15))
    d.polygon([P(1.5, 1.5, 3), P(L - 1.5, 1.5, 3), P(L - 1.5, W - 1.5, 3), P(1.5, W - 1.5, 3)], fill=soil[1])
    for x in range(4, L, 7):  # 판자 이음
        d.line([P(x, W, 0), P(x, W, 3)], fill=plank_d)
    for y in range(4, W, 7):
        d.line([P(L, y, 0), P(L, y, 3)], fill=shade(plank_d, 0.8))
    for _ in range(60):  # 흙 알갱이
        x, y = rng.uniform(2, L - 2), rng.uniform(2, W - 2)
        d.point(P(x, y, 3), fill=rng.choice(soil))
    rows = [4.5, 9.5, 14.5, 19.5, 24]
    for y in rows:  # 두둑 사이 고랑
        d.line([P(2, y + 2.2, 3), P(L - 2, y + 2.2, 3)], fill=soil[0])

    grain_c = [(120, 104, 40, 255), (176, 148, 46, 255), (214, 184, 62, 255), (240, 216, 110, 255)]
    leaf_c = [(40, 70, 38, 255), (62, 104, 48, 255), (92, 140, 58, 255), (132, 176, 74, 255)]
    kinds = ["grain", "grain", "leaf", "fruit", "grain"]
    for y, kind in zip(rows, kinds):
        x = 2.5
        while x < L - 2:
            bx, by = P(x, y, 3)
            bx, by = int(round(bx)), int(round(by))
            if kind == "grain":  # 가는 줄기 여럿에 누런 이삭
                h = rng.randint(6, 9)
                d.point((bx, by), fill=(48, 40, 26, 255))
                d.line((bx, by - 1, bx, by - h + 2), fill=grain_c[0])
                d.line((bx + 1, by - 2, bx + 1, by - h + 1), fill=grain_c[1])
                d.line((bx, by - h + 2, bx, by - h), fill=grain_c[2])
                d.point((bx + 1, by - h), fill=grain_c[3])
                d.point((bx - 1, by - h + 2), fill=grain_c[2])
                x += rng.choice((1.6, 2.0, 2.2))
            else:  # 둥근 잎 뭉치
                h = rng.randint(3, 5)
                d.ellipse((bx - 2, by - h, bx + 2, by), fill=leaf_c[1])
                d.point((bx - 1, by), fill=leaf_c[0])
                d.point((bx + 1, by), fill=leaf_c[0])
                d.point((bx - 1, by - h + 1), fill=leaf_c[3])
                d.point((bx, by - h), fill=leaf_c[2])
                d.point((bx + 1, by - h + 2), fill=leaf_c[2])
                if kind == "fruit" and rng.random() < 0.7:
                    d.point((bx + rng.choice((-1, 1)), by - 2), fill=(206, 78, 50, 255))
                x += rng.choice((3.6, 4.0, 4.4))
    # 모서리 말뚝과 기대 놓은 삽
    for px_, py_ in ((0, 0), (L, 0), (0, W), (L, W)):
        d.line([P(px_, py_, 0), P(px_, py_, 9)], fill=plank_d, width=2)
        d.point(P(px_, py_, 9), fill=shade(plank, 1.2))
    sx, sy = P(L + 2, W - 6)
    d.line((sx, sy, sx + 3, sy - 13), fill=(134, 98, 62, 255))
    d.polygon([(sx - 2, sy - 1), (sx + 2, sy - 2), (sx + 1, sy + 3), (sx - 2, sy + 3)], fill=(150, 154, 158, 255))

    im = outline_alpha(grain(im, 0.05, 78))
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([P(L, -1), P(L + 6, 2), P(L + 6, W + 3), P(L, W + 1), P(0, W + 2), P(0, W)], fill=(16, 18, 14, 110))
    sh.alpha_composite(im)
    save(sh, "garden")
    # 2·3단계: 블렌더로 만든 허수아비·콩 섶·온상을 덧붙인다 (아래 꼭짓점을 맞춰서)
    for stage in (2, 3):
        extra = outline_alpha(from_render("garden_extra_%d" % stage, colors=20, contrast=1.2, sharpen=80))
        out, _ = canvas(sh.width, sh.height + 16)
        out.alpha_composite(sh, (0, 16))
        bx, by = P(L, W)
        out.alpha_composite(extra, (int(bx) - 32, int(by) + 16 - 64 + 1))
        save(out, "garden_%d" % stage)


def iso(cx, cy, x, y, z=0.0):
    """물체 안의 좌표 (x: 오른쪽 아래로, y: 왼쪽 아래로, z: 위로) → 화면 좌표."""
    return (cx + (x - y), cy + (x + y) * 0.5 - z)


def outline_alpha(im, color=OUTLINE):
    """불투명한 부분 둘레에 1px 외곽선을 두른다."""
    out = im.copy()
    src, dst = im.load(), out.load()
    for y in range(im.height):
        for x in range(im.width):
            if src[x, y][3] != 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < im.width and 0 <= ny < im.height and src[nx, ny][3] > 200:
                    dst[x, y] = color
                    break
    return out


def build_woodpile():
    """장작 패는 곳(2x2 칸): 블렌더 렌더 아래에 다져진 흙바닥을 깐다."""
    for name in STAGED("woodpile"):
        top = prop_sprite(name, colors=14 if name == "woodpile" else 20)
        im, d = canvas(max(64, top.width), top.height)
        cx = im.width // 2
        iso_diamond(d, cx, im.height - 17, 28, (98, 80, 58, 255))
        im.alpha_composite(top, (cx - top.width // 2, 0))
        save(im, name)


def STAGED(name):
    """단계가 있는 건물의 그림 이름 셋: 1단계는 이름 그대로, 그 뒤는 <이름>_2, <이름>_3 (레벨 3, 6 에서 바뀐다)."""
    return (name, name + "_2", name + "_3")


def from_render(name, colors=12, contrast=1.25, sharpen=140):
    """블렌더 렌더(tools/blender_props.py → assets/source/own/<name>_render.png, 512px)를 8분의 1로 줄이고
    색 수를 줄여 다른 그림과 같은 픽셀 그림으로 만든다. 64x64, 맨 아래 가운데가 바닥의 아래 꼭짓점."""
    from PIL import ImageEnhance, ImageFilter
    src = Image.open(os.path.join(ROOT, "assets", "source", "own", name + "_render.png")).convert("RGBA")
    small = src.convert("RGBa").resize((src.width // 8, src.height // 8), Image.BOX).convert("RGBA")
    alpha = small.getchannel("A").point(lambda a: 255 if a >= 120 else 0)
    rgb = small.convert("RGB").filter(ImageFilter.UnsharpMask(radius=1, percent=sharpen, threshold=0))   # 줄이며 뭉개진 면의 경계를 살린다
    rgb = ImageEnhance.Contrast(rgb).enhance(contrast)
    rgb = rgb.quantize(colors, method=Image.MEDIANCUT, dither=Image.NONE).convert("RGB")
    return Image.merge("RGBA", (*rgb.split(), alpha))


def prop_sprite(name, colors=12, contrast=1.25, shadow=True):
    """from_render 결과를 가운데와 바닥은 그대로 둔 채 잘라내고, 땅 그림자와 외곽선을 더한다."""
    cut = from_render(name, colors, contrast, sharpen=80)
    l, t, r, b = cut.getbbox()
    half_w = max(32 - l, r - 32) + 2
    top = max(0, t - 2)
    im, d = canvas(half_w * 2, 64 - top)
    if shadow:
        d.ellipse((half_w - (32 - l) + 1, b - top - 7, half_w + (r - 32) + 3, min(63 - top, b - top + 2)), fill=(14, 18, 14, 115))
    im.alpha_composite(cut.crop((32 - half_w, top, 32 + half_w, 64)))
    return outline_alpha(im)


def build_herb_garden():
    """약초밭(2x2 칸): 블렌더 렌더. 둘레의 텃밭·나무와 어울리게 채도를 조금 낮춘다."""
    from PIL import ImageEnhance
    for name in STAGED("herb_garden"):
        top = prop_sprite(name, colors=28 if name == "herb_garden" else 36, contrast=1.2)   # 색을 넉넉히 둬야 보라 꽃이 나무 색에 묻히지 않는다
        alpha = top.getchannel("A")
        rgb = ImageEnhance.Color(top.convert("RGB")).enhance(0.9)
        save(Image.merge("RGBA", (*rgb.split(), alpha)), name)


def build_nursery():
    """식림지(2x2 칸): 블렌더 렌더."""
    from PIL import ImageEnhance
    for name in STAGED("nursery"):
        top = prop_sprite(name, colors=20 if name == "nursery" else 26, contrast=1.2)
        alpha = top.getchannel("A")
        rgb = ImageEnhance.Color(top.convert("RGB")).enhance(0.9)
        save(Image.merge("RGBA", (*rgb.split(), alpha)), name)


def build_kitchen():
    """공동 부엌(2x2 칸): 블렌더 렌더."""
    from PIL import ImageEnhance
    top = prop_sprite("kitchen", colors=16, contrast=1.2)
    alpha = top.getchannel("A")
    rgb = ImageEnhance.Brightness(ImageEnhance.Color(top.convert("RGB")).enhance(0.8)).enhance(0.95)
    save(Image.merge("RGBA", (*rgb.split(), alpha)), "kitchen")


def build_fishing_spot():
    """낚시터(2x2 칸): 블렌더 렌더. 둘레와 어울리게 채도를 낮춘다."""
    from PIL import ImageEnhance
    for name in STAGED("fishing_spot"):
        top = prop_sprite(name, colors=16 if name == "fishing_spot" else 24, contrast=1.2)
        alpha = top.getchannel("A")
        rgb = ImageEnhance.Brightness(ImageEnhance.Color(top.convert("RGB")).enhance(0.8)).enhance(0.95)
        save(Image.merge("RGBA", (*rgb.split(), alpha)), name)


def build_wall():
    """벽 조각과 출입문(1칸): 블렌더 렌더. 모두 같은 틀(48x56, 아래 가운데가 칸의 아래 꼭짓점)로 잘라 게임이 겹쳐 그린다."""
    for stage in (1, 2, 3):                                        # 1 널과 함석, 2 철판 덧댐, 3 철조망
        wall = "wall" if stage == 1 else "wall_%d" % stage
        gate = "gate" if stage == 1 else "gate_%d" % stage
        for name in [wall + "_" + k for k in ("post", "xp", "xn", "yp", "yn")] + [gate + "_x", gate + "_y"]:
            cut = from_render(name, colors=12 if stage == 1 else 16, contrast=1.25, sharpen=80)
            save(outline_alpha(cut.crop((8, 8, 56, 64))), name)
        icon, _ = canvas(48, 56)                                   # 건설 메뉴·선택 틀용: 양쪽으로 이어진 벽 한 칸
        for k in ("xn", "post", "xp"):
            icon.alpha_composite(Image.open(os.path.join(OUT, wall + "_" + k + ".png")).convert("RGBA"))
        save(icon, wall)


def build_bridge():
    """강 위의 다리 두 가지(무너진 것, 고친 것). 768px 렌더라 96px 폭으로 줄어든다.
    강 한가운데(렌더의 (48, 54))가 그림 맨 아래에서 8px 위에 오도록 자른다 — 다리가 놓인 칸의 가운데."""
    for name in ("bridge_broken", "bridge_fixed"):
        from PIL import ImageEnhance
        cut = from_render(name, colors=14, contrast=1.12, sharpen=110)
        # 둘레의 나무 줄기·바위보다 쨍하지 않게 채도와 밝기를 낮춘다
        alpha = cut.getchannel("A")
        rgb = ImageEnhance.Brightness(ImageEnhance.Color(cut.convert("RGB")).enhance(0.62)).enhance(0.78)
        cut = Image.merge("RGBA", (*rgb.split(), alpha))
        im, _ = canvas(98, 32)
        im.alpha_composite(cut.crop((0, 31, 96, 62)), (1, 1))
        save(outline_alpha(im), name)


def build_cave():
    """동굴 입구(2x2 칸). 다른 소품보다 크게 찍은 렌더라서 테두리에 맞춰 잘라 바닥에 놓는다."""
    for name in ("cave", "cave_1", "cave_deep"):
        cut = from_render(name)
        cut = cut.crop(cut.getbbox())
        W, H = 64, cut.height + 6
        im, d = canvas(W, H)
        x0 = (W - cut.width) // 2
        d.ellipse((x0 + 2, H - 15, x0 + cut.width + 5, H - 1), fill=(14, 18, 14, 120))   # 땅에 떨어진 그림자
        im.alpha_composite(cut, (x0, H - cut.height - 3))
        save(outline_alpha(im), name)


# --- 현대식 건물 (아포칼립스 이전의 콘크리트 건물, 함석 판잣집) -----------------

def box_building(L, W, H, wall, seed, floors=1, corrugated=False, roof="flat", roof_color=None, door=True, broken=0.3,
                 props=(), windows=True, pad_top=0):
    """상자 모양 건물을 그린다. 단위는 화면 픽셀(한 칸 변 = 16). 아래쪽 가운데가 바닥의 맨 아래 꼭짓점.

    보이는 면은 왼쪽 아래 면(y = W, 밝음)과 오른쪽 아래 면(x = L, 어두움), 그리고 지붕이다.
    roof: "flat"(난간 두른 평지붕) 또는 "shed"(x 방향 용마루의 함석 맞배지붕).
    """
    rng = random.Random(seed)
    ridge = 9 if roof == "shed" else 0
    width = L + W + 8 + int(H * 0.6) * 2
    height = int((L + W) * 0.5 + H + ridge + 12) + pad_top   # pad_top: 지붕보다 높은 것(물탱크)을 붙일 자리
    im, d = canvas(width + (width % 2), height)
    ox, oy = im.width // 2 - (L - W), height - 1 - int((L + W) * 0.5)
    def P(x, y, z=0.0):
        return iso(ox, oy, x, y, z)
    wall = shade(wall, 0.9)
    lit, dark = wall, shade(wall, 0.6)
    glass, frame = (28, 32, 38, 255), shade(wall, 0.5)

    # 벽
    d.polygon([P(0, W), P(L, W), P(L, W, H), P(0, W, H)], fill=lit)
    d.polygon([P(L, 0), P(L, W), P(L, W, H), P(L, 0, H)], fill=dark)
    if corrugated:  # 함석 골
        for x in range(0, L, 2):
            d.line([P(x, W, 0), P(x, W, H)], fill=shade(lit, 0.86))
        for y in range(0, W, 2):
            d.line([P(L, y, 0), P(L, y, H)], fill=shade(dark, 0.84))
    else:  # 콘크리트: 거푸집 줄눈, 층 사이 띠, 아래쪽 물때, 금
        for z in range(6, H, 7):
            d.line([P(0, W, z), P(L, W, z)], fill=shade(lit, 0.93))
            d.line([P(L, 0, z), P(L, W, z)], fill=shade(dark, 0.92))
        for x in range(9, L, 10):
            d.line([P(x, W, 0), P(x, W, H)], fill=shade(lit, 0.94))
        for y in range(9, W, 10):
            d.line([P(L, y, 0), P(L, y, H)], fill=shade(dark, 0.93))
        for _ in range(5):  # 얼룩: 페인트가 벗겨져 드러난 자리
            x, z = rng.randint(2, L - 8), rng.randint(6, H - 5)
            d.polygon([P(x, W, z), P(x + rng.randint(3, 7), W, z), P(x + 4, W, z + rng.randint(2, 5)), P(x, W, z + 3)],
                      fill=shade(lit, rng.choice((0.84, 0.88, 1.08))))
        for f in range(1, floors):
            z = H * f / floors
            d.line([P(0, W, z), P(L, W, z)], fill=shade(lit, 0.8))
            d.line([P(L, 0, z), P(L, W, z)], fill=shade(dark, 0.8))
        for z in range(0, 5):
            d.line([P(0, W, z), P(L, W, z)], fill=shade((120, 138, 118, 255), 1.0 - z * 0.03))
            d.line([P(L, 0, z), P(L, W, z)], fill=shade((92, 108, 92, 255), 1.0 - z * 0.03))
        for _ in range(3):
            x, z = rng.randint(4, L - 4), rng.randint(8, H - 2)
            pts = [P(x, W, z)]
            for _ in range(rng.randint(3, 6)):
                x += rng.choice((-1, 1, 1)); z -= rng.randint(1, 3)
                pts.append(P(x, W, max(z, 0)))
            d.line(pts, fill=shade(lit, 0.6))

    # 처마 밑 그늘
    for z in (H - 1, H - 2):
        d.line([P(0, W, z), P(L, W, z)], fill=shade(lit, 0.74))
        d.line([P(L, 0, z), P(L, W, z)], fill=shade(dark, 0.78))

    # 창과 문
    fh = H / floors
    def window(face, a0, a1, z0, z1):
        q = (lambda a, z: P(a, W, z)) if face == "left" else (lambda a, z: P(L, a, z))
        d.polygon([q(a0, z0), q(a1, z0), q(a1, z1), q(a0, z1)], fill=glass, outline=frame)
        mid = (a0 + a1) / 2
        d.line([q(mid, z0), q(mid, z1)], fill=frame)
        if rng.random() < broken:  # 깨진 유리 조각
            d.line([q(a0 + 1, z1 - 1), q(mid - 1, z0 + 2)], fill=(120, 140, 150, 255))
        elif rng.random() < 0.5:   # 판자로 막은 창
            d.line([q(a0, z0 + 1), q(a1, z1 - 1)], fill=(134, 96, 60, 255), width=2)
    for f in range(floors if windows else 0):
        z0 = f * fh + fh * 0.38
        z1 = f * fh + fh * 0.8
        nx = max(1, L // 13)
        for i in range(nx):
            a0 = 4 + i * (L - 8) / nx + 1
            if door and f == 0 and i == nx // 2:
                continue
            window("left", a0, a0 + (L - 8) / nx - 3, z0, z1)
        ny = max(1, W // 13)
        for i in range(ny):
            a0 = 4 + i * (W - 8) / ny + 1
            window("right", a0, a0 + (W - 8) / ny - 3, z0, z1)
    if door:
        nx = max(1, L // 13)
        a0 = 4 + (nx // 2) * (L - 8) / nx + 2
        d.polygon([P(a0, W, 0), P(a0 + 7, W, 0), P(a0 + 7, W, fh * 0.72), P(a0, W, fh * 0.72)],
                  fill=(26, 24, 26, 255), outline=frame)

    # 지붕
    rc = roof_color or shade(wall, 0.9)
    if roof == "flat":
        d.polygon([P(-1, -1, H), P(L + 1, -1, H), P(L + 1, W + 1, H), P(-1, W + 1, H)], fill=shade(wall, 1.12))  # 난간
        d.polygon([P(2, 2, H), P(L - 2, 2, H), P(L - 2, W - 2, H), P(2, W - 2, H)], fill=rc)
        for _ in range(4):  # 고인 물 자국과 얼룩
            x, y = rng.randint(5, L - 8), rng.randint(5, W - 8)
            d.polygon([P(x, y, H), P(x + rng.randint(3, 8), y, H), P(x + 5, y + rng.randint(3, 7), H), P(x, y + 4, H)],
                      fill=shade(rc, rng.choice((0.8, 0.88, 1.1))))
        # 옥탑(계단실)과 실외기
        bx, by, bs, bh = 4, 4, 11, 9
        d.polygon([P(bx, by + bs, H), P(bx + bs, by + bs, H), P(bx + bs, by + bs, H + bh), P(bx, by + bs, H + bh)], fill=lit)
        d.polygon([P(bx + bs, by, H), P(bx + bs, by + bs, H), P(bx + bs, by + bs, H + bh), P(bx + bs, by, H + bh)], fill=dark)
        d.polygon([P(bx, by, H + bh), P(bx + bs, by, H + bh), P(bx + bs, by + bs, H + bh), P(bx, by + bs, H + bh)],
                  fill=shade(wall, 1.05))
        ax, ay = L - 12, W - 14
        d.polygon([P(ax, ay + 5, H), P(ax + 6, ay + 5, H), P(ax + 6, ay + 5, H + 4), P(ax, ay + 5, H + 4)], fill=(150, 154, 156, 255))
        d.polygon([P(ax + 6, ay, H), P(ax + 6, ay + 5, H), P(ax + 6, ay + 5, H + 4), P(ax + 6, ay, H + 4)], fill=(110, 114, 118, 255))
        d.polygon([P(ax, ay, H + 4), P(ax + 6, ay, H + 4), P(ax + 6, ay + 5, H + 4), P(ax, ay + 5, H + 4)], fill=(176, 180, 180, 255))
    else:
        o = 2  # 처마
        back = [P(-o, -o, H), P(L + o, -o, H), P(L + o, W / 2, H + ridge), P(-o, W / 2, H + ridge)]
        front = [P(-o, W + o, H - 1), P(L + o, W + o, H - 1), P(L + o, W / 2, H + ridge), P(-o, W / 2, H + ridge)]
        d.polygon([P(L, 0, H), P(L, W, H), P(L, W / 2, H + ridge)], fill=dark)  # 박공
        d.polygon(back, fill=shade(rc, 0.78))
        d.polygon(front, fill=rc)
        for x in range(-o, L + o, 2):
            d.line([P(x, W + o, H - 1), P(x, W / 2, H + ridge)], fill=shade(rc, 0.84))
        for _ in range(3):  # 덧댄 함석판
            x = rng.randint(0, L - 10)
            y = rng.uniform(W * 0.55, W)
            t = (W + o - y) / (W / 2 + o)
            z = H - 1 + (ridge + 1) * t
            c = shade(rng.choice(((160, 110, 70, 255), (170, 176, 178, 255), (120, 126, 130, 255))), 1.0)
            d.polygon([P(x, y, z), P(x + 9, y, z), P(x + 9, y - 5, z + 3), P(x, y - 5, z + 3)], fill=c)
        d.line([P(-o, W / 2, H + ridge), P(L + o, W / 2, H + ridge)], fill=shade(rc, 1.2))
        cx_, cy_ = L * 0.7, W * 0.3  # 연통
        d.line([P(cx_, cy_, H + 5), P(cx_, cy_, H + ridge + 9)], fill=(96, 70, 56, 255), width=2)

    # 둘레 소품: 드럼통, 기대 놓은 판자, 타이어
    for kind in props:
        if kind == "drum":
            x, y = P(rng.randint(3, L // 3), W + 4)
            c = rng.choice(((150, 84, 50, 255), (70, 96, 110, 255), (120, 120, 96, 255)))
            d.rectangle((x - 3, y - 9, x + 3, y - 1), fill=c)
            d.rectangle((x - 3, y - 9, x - 2, y - 1), fill=shade(c, 1.25))
            d.rectangle((x + 2, y - 9, x + 3, y - 1), fill=shade(c, 0.7))
            d.line((x - 3, y - 6, x + 3, y - 6), fill=shade(c, 0.65))
            d.line((x - 3, y - 3, x + 3, y - 3), fill=shade(c, 0.65))
            d.ellipse((x - 3, y - 11, x + 3, y - 8), fill=shade(c, 0.8))
            d.ellipse((x - 3, y - 2, x + 3, y), fill=shade(c, 0.6))
        elif kind == "planks":
            x, y = P(L - rng.randint(8, 14), W + 2)
            for k in range(3):
                d.line((x + k * 2, y, x + k * 2 + 3, y - 12 - k), fill=(126, 92, 58, 255) if k % 2 else (98, 70, 46, 255), width=2)
        elif kind == "tire":
            x, y = P(L + 4, rng.randint(W // 2, W - 4))
            d.ellipse((x - 4, y - 5, x + 4, y), fill=(34, 34, 38, 255))
            d.ellipse((x - 2, y - 4, x + 2, y - 1), fill=(70, 66, 60, 255))
        elif kind.startswith("rain"):  # rain, rain_2, rain_3 (단계마다 물통이 달라진다)
            # 처마 물받이, 홈통, 빗물을 받는 뚜껑 없는 드럼통들
            steel, water = (92, 98, 104, 255), (74, 124, 168, 255)
            d.line([P(-2, W + 3, H - 2), P(L + 2, W + 3, H - 2)], fill=steel, width=2)
            gx, gy = P(2, W + 3, H - 2)
            # 물통 셋은 블렌더 렌더(rain_barrels)를 줄여 붙인다 (전에는 손으로 그려서 물이 찬 윗면이 눈알처럼 보였다)
            x, y = P(2, W + 6)
            d.line((gx, gy, gx, y - 10), fill=steel, width=2)
            d.line((gx + 1, gy + 2, gx + 1, y - 10), fill=(140, 180, 206, 255))
            barrels = from_render("rain_barrels" + kind[4:], colors=20, contrast=1.25, sharpen=80)
            bl, bt, br, bb = barrels.getbbox()
            barrels = barrels.crop((bl, bt, br, bb))
            mx, my = P(11, W + 6)
            pos = (int(mx) - barrels.width // 2, int(my) + 2 - barrels.height)
            im.paste(barrels, pos, barrels)
        elif kind == "rubble":
            for _ in range(7):
                x, y = P(rng.randint(-2, L), W + rng.randint(2, 6))
                c = shade(wall, rng.choice((0.6, 0.75, 0.9)))
                d.rectangle((x, y - 2, x + rng.randint(1, 3), y), fill=c)

    im = outline_alpha(grain(im, 0.07, seed))
    # 그림자: 오른쪽 바닥에 길고 짙게 드리운다
    reach = H * 0.6 + 4
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([P(L, -1), P(L + reach, 3), P(L + reach, W + 3), P(L, W + 1), P(0, W + 2), P(0, W)],
                               fill=(16, 18, 14, 120))
    sh.alpha_composite(im)
    return sh


def build_modern():
    concrete, tin, tin_roof = (186, 180, 160, 255), (150, 156, 158, 255), (158, 108, 74, 255)
    # 폐건물 1: 이층 콘크리트 건물 (3x3 칸)
    save(weather(box_building(40, 40, 38, concrete, 41, floors=2, broken=0.6, props=("rubble", "tire")), 41, moss=1.3, rust=1.0), "ruin_1")
    # 폐건물 2: 단층 콘크리트 상가
    save(weather(box_building(42, 38, 22, (176, 172, 158, 255), 42, floors=1, broken=0.6, props=("rubble", "drum")), 42, moss=1.5, rust=1.0), "ruin_2")
    # 쉼터 1단계: 함석 판잣집
    save(weather(box_building(38, 34, 15, tin, 43, corrugated=True, roof="shed", roof_color=tin_roof, broken=0.0,
                              props=("drum", "planks")),
                 43, moss=0.5, rust=1.2), "shelter_1")
    # 쉼터 2단계: 고쳐 쓰는 콘크리트 집
    save(weather(box_building(40, 38, 22, (198, 190, 166, 255), 44, floors=1, broken=0.0, props=("drum", "drum", "planks")), 44, moss=0.5, rust=0.4), "shelter_2")
    # 쉼터 3단계: 이층 콘크리트 집
    save(weather(box_building(40, 40, 38, (204, 196, 172, 255), 45, floors=2, broken=0.0, props=("planks", "drum")), 45, moss=0.3, rust=0.3), "shelter_3")
    # 빗물 수집기: 함석 지붕의 빗물을 물받이로 모아 드럼통에 받는다 (2x2 칸)
    save(weather(box_building(24, 22, 11, tin, 47, corrugated=True, roof="shed", roof_color=(132, 140, 144, 255),
                              door=False, windows=False, props=("rain",)), 47, moss=0.5, rust=0.8), "water_collector")
    # 2단계: 지붕이 넓어지고 큰 물탱크. 3단계: 새 함석 지붕에 다리 달린 높은 물탱크
    save(weather(box_building(26, 22, 13, tin, 47, corrugated=True, roof="shed", roof_color=(140, 148, 152, 255),
                              door=False, windows=False, props=("rain_2",)), 47, moss=0.3, rust=0.5), "water_collector_2")
    save(weather(box_building(28, 22, 14, (166, 172, 174, 255), 47, corrugated=True, roof="shed", roof_color=(104, 128, 146, 255),
                              door=False, windows=False, props=("rain_3",), pad_top=8), 47, moss=0.1, rust=0.2), "water_collector_3")
    # 고철 작업장: 함석 창고와 쌓아 둔 상자
    shop = weather(box_building(40, 36, 20, (132, 138, 142, 255), 46, corrugated=True, roof="shed",
                                roof_color=(120, 126, 130, 255), broken=0.0, props=("tire", "drum", "planks")), 46, moss=0.3, rust=1.6)
    crate = tone(half(load("exterior-props/crate.png")), sat=0.6)
    for pos in ((6, shop.height - 30), (16, shop.height - 24), (11, shop.height - 40)):
        shop.alpha_composite(crate, pos)
    save(shop, "scrapyard")
    # 2단계: 창고가 높아지고 상자와 드럼통이 는다. 3단계: 덜 녹슨 큰 창고에 새 지붕, 상자가 높이 쌓인다.
    # (기중기와 고철 더미를 붙여 봤지만 무엇인지 알아보기 어렵고 건물과 어울리지 않아 뺐다)
    for stage, (H, wall, rust) in ((2, (24, (138, 144, 148, 255), 1.1)), (3, (28, (150, 156, 160, 255), 0.6))):
        shop = weather(box_building(40, 36, H, wall, 46, corrugated=True, roof="shed", roof_color=(120, 126, 130, 255) if stage == 2 else (96, 116, 132, 255),
                                    broken=0.0, props=("tire", "drum", "planks") + (("drum",) if stage == 2 else ("drum", "drum", "tire"))),
                       46, moss=0.3 if stage == 2 else 0.15, rust=rust)
        h = shop.height
        for pos in ((6, h - 30), (22, h - 34), (16, h - 24), (11, h - 40)) + (((17, h - 50),) if stage == 3 else ()):
            shop.alpha_composite(crate, pos)
        save(shop, "scrapyard_%d" % stage)


# --- 생존자: cuddle bug 의 "Apocalypse Asset Pack" 캐릭터를 직업·사람별로 다시 칠한다 ---------------------
# 원본: assets/source/cuddle-bug-apocalypse (Idle/Walk/Stab.png, 32x32 칸, 줄은 앞·뒤·오른쪽·왼쪽 순서, 마지막 칸은 글자).
# 라이선스: 상업적 사용·수정 가능, 재배포 금지 → 원본과 만든 시트는 저장소에 올리지 않는다 (.gitignore).
PERSON_W, PERSON_H = 32, 32
PERSON_SRC = os.path.join(ROOT, "assets", "source", "cuddle-bug-apocalypse")
P_BROWN = {(99, 74, 69), (85, 61, 57), (76, 52, 47), (58, 43, 40), (76, 64, 61), (54, 38, 35), (41, 26, 24), (52, 37, 35), (65, 52, 49)}
P_GREEN = {(110, 125, 97), (143, 157, 132), (101, 115, 88), (95, 112, 80), (135, 148, 124)}
P_JEANS = {(66, 80, 89), (87, 99, 107)}
P_SHIRT = {(219, 203, 188), (192, 172, 152)}
P_BLADE = {(176, 176, 176), (212, 212, 212), (227, 227, 227), (127, 111, 113)}
P_INK = (12, 10, 7)
P_SKIN = {(210, 163, 148), (228, 181, 165), (181, 106, 104)}
HAIR = [(99, 74, 69), (46, 42, 46), (150, 104, 62), (172, 170, 172)]
OUTFITS = {
    # 겉옷, 등판, 바지, 속옷, 비니 색(안 쓰면 None)
    "worker": ((132, 120, 88), (150, 138, 104), (66, 80, 89), (219, 203, 188), None),
    "lumberjack": ((140, 58, 46), (158, 74, 58), (84, 68, 52), (206, 190, 170), None),
    "miner": ((98, 100, 104), (116, 118, 120), (60, 60, 66), (200, 186, 160), (206, 164, 56)),   # 노란 비니
    "scout": ((84, 100, 60), (104, 120, 76), (92, 80, 60), (196, 184, 160), (72, 88, 116)),    # 파란 비니
}
# 사람마다 다른 것: 머리색, 머리 모양, 가방, 나이, 옷 밝기, 바지 색. 시트 이름 끝의 번호(0~3)가 이 표의 줄이다.
# cut: 남자 머리를 깎는 정도(0 덥수룩, 1 짧게. 2 는 머리통이 눌려 보여서 쓰지 않는다). style: 여자 머리(long 긴 머리, bob 단발).
LOOKS = {
    "m": [
        {"hair": 0, "cut": 0, "bag": False, "shade": 1.0, "pants": None},
        {"hair": 1, "cut": 1, "bag": True, "shade": 0.88, "pants": (96, 84, 62)},
        {"hair": 2, "cut": 1, "bag": False, "shade": 1.1, "pants": (70, 66, 74)},   # 두 겹을 깎으면 머리통이 눌려 보인다
        {"hair": 3, "cut": 1, "bag": False, "shade": 0.95, "pants": (84, 78, 70), "old": True},
    ],
    "f": [
        {"hair": 0, "style": "long", "bag": False, "shade": 1.0, "pants": None},
        {"hair": 1, "style": "bob", "bag": True, "shade": 1.1, "pants": (96, 84, 62)},
        {"hair": 2, "style": "long", "bag": True, "shade": 0.9, "pants": (70, 66, 74)},
        {"hair": 3, "style": "bob", "bag": False, "shade": 0.95, "pants": (84, 78, 70), "old": True},
    ],
}
BAG, BAG_D = (118, 88, 58), (80, 58, 40)


def _lum(c):
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def _tint(c, ref, target, k=1.0):
    """원래 색 c 의 밝기 단계를 살려 target 계열로 바꾼다 (ref: 그 계열의 기준 색)."""
    k *= _lum(c) / max(1.0, _lum(ref))
    return tuple(max(0, min(255, int(v * k))) for v in target)


def build_person():
    """생존자 시트: 한 장에 10칸 x 4줄(앞·뒤·오른쪽·왼쪽). 칸은 서기 2, 걷기 4, 작업 4 순서."""
    src = {}
    for n in ("Idle", "Walk", "Stab"):
        path = os.path.join(PERSON_SRC, n + ".png")
        if not os.path.exists(path):
            print("  (생존자 원본이 없어 건너뜀: %s)" % path)
            return
        src[n] = Image.open(path).convert("RGBA")
    cells = [("Idle", 0), ("Idle", 1), ("Walk", 0), ("Walk", 1), ("Walk", 2), ("Walk", 3),
             ("Stab", 0), ("Stab", 1), ("Stab", 2), ("Stab", 3)]
    INK = P_INK + (255,)
    CLEAR = (0, 0, 0, 0)

    def recolor(cell, role, female, look, row, swing):
        coat, back, pants, shirt, cap = OUTFITS[role]
        hair = HAIR[look["hair"]]
        shade = look["shade"]
        pants = look["pants"] or pants
        px = cell.copy().load()
        top = cell.getbbox()[1]
        neck = top + 12                      # 머리(머리카락+얼굴)는 맨 위 12줄
        # 1) 칸마다 무엇인지 나눈다
        kind = {}
        for y in range(32):
            for x in range(32):
                r, g, b, a = px[x, y]
                if a < 255:
                    continue
                c = (r, g, b)
                if c in P_BLADE:
                    k = "blade"
                elif c == P_INK:
                    k = "ink"
                elif c in P_BROWN:
                    k = "hair" if y < neck else "coat"
                elif c in P_GREEN:
                    k = "back"
                elif c in P_JEANS:
                    k = "pants"
                elif c in P_SHIRT:
                    k = "shirt"
                elif c in P_SKIN:
                    k = "skin"
                elif c == (0, 0, 0):
                    k = "eye"
                elif g > r + 6 and g > b + 6:
                    k = "back"                   # 표에 없는 풀색 단계(작업 장면에만 나온다)
                else:
                    k = "other"
                kind[(x, y)] = (k, c)
        solid = lambda x, y: (x, y) in kind
        xs = [x for (x, y) in kind if y < neck]
        hx0, hx1 = min(xs), max(xs)
        cx = (hx0 + hx1) // 2
        N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))

        def put(x, y, k, c=(0, 0, 0)):
            if 0 <= x < 32 and 0 <= y < 32:
                kind[(x, y)] = (k, c)

        # 2) 원본의 칼은 지운다. 나무꾼은 그 자리에 도끼를, 광부는 곡괭이를 쥔다 (아래 8번에서 그린다).
        if True:
            blade = [q for q, v in kind.items() if v[0] == "blade"]
            grip, edge_ = set(), set(blade)        # 칼자루(풀색)도 같이 지운다: 칼날에 이어진 풀색 몇 칸
            for _ in range(6):
                nxt = set()
                for q in edge_:
                    for dx in (-1, 0, 1):
                        for dy in (-1, 0, 1):
                            n = (q[0] + dx, q[1] + dy)
                            if n not in grip and kind.get(n, ("",))[0] == "back":
                                nxt.add(n)
                grip |= nxt
                edge_ = nxt
            gone = set(blade) | (grip if len(grip) <= 20 else set())
            for q in gone:
                del kind[q]
            for (x, y) in gone:                   # 몸 앞을 가로지르던 칼 자리는 구멍이 되지 않게 옷으로 메운다
                body = lambda q: kind.get(q, ("ink",))[0] != "ink"
                if any(body((x - i, y)) for i in range(1, 5)) and any(body((x + i, y)) for i in range(1, 5)):
                    kind[(x, y)] = ("coat", (76, 64, 61))
            for q in [q for q, v in kind.items() if v[0] == "ink"]:
                if not any(kind.get((q[0] + dx, q[1] + dy), ("ink",))[0] != "ink" for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                    del kind[q]
        if swing >= 0:                           # 작업 장면: 몸통에 남은 작은 구멍 메우기
            for y in range(neck + 1, neck + 8):
                for x in range(cx - 5, cx + 6):
                    if (x, y) not in kind and all(any((x + dx * i, y + dy * i) in kind for i in (1, 2)) for dx, dy in N4):
                        kind[(x, y)] = ("coat", (76, 64, 61))
        # 3) 남자 머리 깎기: 머리 윗부분의 바깥 한 겹을 벗긴다
        for _ in range(0 if (female or cap) else look.get("cut", 0)):
            edge = [q for q, v in kind.items() if v[0] == "ink" and q[1] < top + 8
                    and any((q[0] + dx, q[1] + dy) not in kind for dx, dy in N4)
                    and any(kind.get((q[0] + dx, q[1] + dy), ("",))[0] == "hair" for dx, dy in N4)]
            grow = set()
            for q in edge:
                for dx, dy in N4:
                    n = (q[0] + dx, q[1] + dy)
                    if kind.get(n, ("",))[0] == "hair":
                        grow.add(n)
                del kind[q]
            for n in grow:
                kind[n] = ("ink", P_INK)
            top += 1
        # 3-2) 비니, 또는 여자 생머리의 정수리: 삐죽한 윗머리를 지우고 둥근 통을 그린다
        if cap or female:
            half = min(7, (hx1 - hx0) // 2 - 1)
            widths = [half - 3, half - 1, half, half, half]
            for y in range(top - 1, top + 6):
                for x in range(hx0 - 2, hx1 + 3):
                    if kind.get((x, y), ("",))[0] in ("hair", "ink"):
                        del kind[(x, y)]
            for r, w in enumerate(widths):
                y = top + 1 + r
                for x in range(cx - w, cx + w + 1):
                    if kind.get((x, y), ("",))[0] not in ("skin", "eye"):
                        if cap:
                            put(x, y, "cap", (r, 0, 0))
                        else:  # 가르마 옆으로 윤기 한 줄
                            put(x, y, "hair", (118, 90, 84) if (r == 1 and abs(x - cx) in (2, 3)) else (99, 74, 69))
                put(cx - w - 1, y, "ink", P_INK)
                put(cx + w + 1, y, "ink", P_INK)
                if r > 0 and widths[r - 1] < w:      # 어깨 부분의 윗선
                    for x in list(range(cx - w, cx - widths[r - 1])) + list(range(cx + widths[r - 1] + 1, cx + w + 1)):
                        put(x, y - 1, "ink", P_INK)
            for x in range(cx - widths[0], cx + widths[0] + 1):
                put(x, top, "ink", P_INK)
        # 4) 여자 생머리: 곧게 떨어진다. 긴 머리는 등 가운데까지, 단발은 턱선에서 일자로 끊긴다.
        if female:
            half = min(7, (hx1 - hx0) // 2 - 1)
            l, r_ = cx - half, cx + half
            end = neck + (7 if look.get("style") == "long" else 1)
            if row == 0:
                cols = [l, l + 1, r_ - 1, r_]
            elif row == 1:
                cols = list(range(l, r_ + 1))
            elif row == 2:
                cols = list(range(l, l + 5))          # 오른쪽을 볼 때는 뒤통수 쪽(왼쪽)
            else:
                cols = list(range(r_ - 4, r_ + 1))
            for y in range(top + 6, end):
                for x in range(hx0 - 1, hx1 + 2):       # 원래의 삐죽한 옆머리는 지운다
                    if y < neck and (x < l - 1 or x > r_ + 1) and (x, y) in kind:
                        del kind[(x, y)]
                for x in cols:
                    if kind.get((x, y), ("",))[0] not in ("skin", "eye") or y >= neck:
                        put(x, y, "hair", (85, 61, 57) if x % 3 == 0 else (99, 74, 69))
                for x in cols:                          # 가닥 바깥쪽 선
                    for nx in (x - 1, x + 1):
                        if nx not in cols and kind.get((nx, y), ("",))[0] not in ("skin", "eye", "hair"):
                            if nx < l or nx > r_ or y >= neck:
                                put(nx, y, "ink", P_INK)
            for x in cols:                              # 일자로 끊긴 끝
                put(x, end, "ink", P_INK)
            # 가슴: 옆모습은 앞으로 두 칸 내밀고, 앞모습은 양쪽에 밝은 볼록함과 그 아래 그늘 선
            if row in (2, 3):
                d = 1 if row == 2 else -1
                for y, off in ((neck + 1, 1), (neck + 2, 2), (neck + 3, 3), (neck + 4, 2)):   # 둥근 윤곽 (네모나면 팔처럼 보인다)
                    line = [x for x in range(cx - 6, cx + 7) if solid(x, y) and kind[(x, y)][0] != "hair"]
                    if not line:
                        continue
                    front = max(line) if d > 0 else min(line)
                    inner = kind.get((front - d, y), ("coat", (76, 64, 61)))
                    if inner[0] not in ("coat", "shirt", "back"):
                        inner = ("coat", (76, 64, 61))
                    for i in range(off):
                        put(front + d * i, y, inner[0], inner[1])
                    put(front + d * off, y, "ink", P_INK)
                for y in (neck + 2, neck + 3, neck + 4):   # 볼록한 면: 위는 밝게, 아래는 그늘
                    line = [x for x in range(cx - 9, cx + 10) if kind.get((x, y), ("",))[0] in ("coat", "shirt", "back")]
                    if not line:
                        continue
                    tip = max(line) if d > 0 else min(line)
                    for i in range(3):
                        q = (tip - d * i, y)
                        if kind.get(q, ("",))[0] in ("coat", "shirt", "back"):
                            k_ = 1.3 if y == neck + 2 else (1.1 if y == neck + 3 else 0.62)
                            kind[q] = (kind[q][0], tuple(min(255, int(v * k_)) for v in kind[q][1]))
            elif row == 0:
                for x0 in (cx - 4, cx + 1):
                    for x in range(x0, x0 + 4):
                        for y, k_ in ((neck + 2, 1.3), (neck + 3, 1.18), (neck + 4, 1.0), (neck + 5, 0.45)):
                            if y == neck + 5 and x in (x0, x0 + 3):
                                continue   # 아래 선의 양 끝은 한 줄 위로 올려 둥글게
                            if y == neck + 4 and x in (x0, x0 + 3):
                                k_ = 0.45
                            if kind.get((x, y), ("",))[0] in ("shirt", "coat", "back"):
                                k0 = kind[(x, y)]
                                kind[(x, y)] = (k0[0], tuple(min(255, int(v * k_)) for v in k0[1]))
        # 5) 가방
        if look["bag"] or role == "scout":
            y0, y1 = neck + 1, neck + 8
            if row == 1:
                for y in range(y0, y1 + 1):
                    for x in range(cx - 3, cx + 5):
                        if solid(x, y):
                            rim = y in (y0, y1) or x in (cx - 3, cx + 4)
                            put(x, y, "ink" if rim else "bag", BAG_D if (y == y0 + 3) else BAG)
            elif row == 0:
                for x in (cx - 3, cx + 4):
                    for y in range(neck, neck + 5):
                        if kind.get((x, y), ("",))[0] in ("coat", "shirt", "back"):
                            put(x, y, "bag", BAG_D)
            else:
                d = -1 if row == 2 else 1       # 등 쪽
                for y in range(y0, y1):
                    line = [x for x in range(hx0 - 1, hx1 + 2) if solid(x, y)]
                    if not line:
                        continue
                    edge = min(line) if d < 0 else max(line)
                    rim = y in (y0, y1 - 1)
                    put(edge, y, "ink" if rim else "bag", BAG)
                    put(edge + d, y, "ink" if rim else "bag", BAG_D)
                    put(edge + 2 * d, y, "ink", P_INK)
        # 6) 나이: 눈 밑 주름
        if look.get("old"):
            for q in [q for q, v in kind.items() if v[0] == "eye"]:
                below = (q[0], q[1] + 1)
                if kind.get(below, ("",))[0] == "skin":
                    kind[below] = ("line", (0, 0, 0))
        # 8) 도구: 손에서 자루를 뻗고 끝에 날을 단다. 방향은 동작 장마다 정해 둔다 (들기 → 내리찍기 → 박힌 채 → 거두기).
        tool = {"lumberjack": "axe", "miner": "pickaxe", "worker": "hammer"}.get(role) if swing >= 0 else None
        if tool:
            side = -1 if row in (1, 3) else 1                       # 왼쪽을 보거나 뒷모습이면 반대로
            ux, uy = ((0.35, -0.94), (0.95, 0.3), (0.85, 0.53), (0.6, -0.8))[swing]
            ux *= side
            hand = (cx + 5 * side, neck + 4)
            if row in (2, 3):
                # 옆모습: 늘어뜨린 앞쪽 팔을 지우고, 어깨에서 도구 손잡이까지 팔을 장마다 다시 그린다
                d = side
                line = [x for x in range(32) if (x, neck + 1) in kind]
                F = (max(line) if d > 0 else min(line)) - (d if female else 0)     # 몸통 앞선
                for y in range(neck + 3, neck + 8):
                    for x in range(32):
                        if (x - F) * d > 0 and (x, y) in kind:
                            del kind[(x, y)]
                    if (F, y) in kind:
                        kind[(F, y)] = ("ink", P_INK)
                if female:                                                          # 팔에 가려 있던 가슴 윤곽
                    for y in (neck + 2, neck + 3, neck + 4):
                        put(F, y, "coat", (99, 74, 69))
                        put(F + d, y, "coat", (99, 74, 69) if y < neck + 4 else (58, 43, 40))
                        put(F + 2 * d, y, "ink", P_INK)
                    put(F + d, neck + 1, "ink", P_INK)
                    put(F + d, neck + 5, "ink", P_INK)
                sh = (F - 2 * d, neck + 2)                                          # 어깨
                hx_, hy_ = ((2, -1), (3, 3), (2, 4), (3, 0))[swing]
                hand = (F + hx_ * d, neck + 1 + hy_)
                arm = {}
                n_ = max(abs(hand[0] - sh[0]), abs(hand[1] - sh[1]))
                for i in range(n_ + 1):
                    x = round(sh[0] + (hand[0] - sh[0]) * i / n_)
                    y = round(sh[1] + (hand[1] - sh[1]) * i / n_)
                    arm[(x, y)] = ("coat", (76, 64, 61))
                    arm[(x, y + 1)] = ("coat", (58, 43, 40))
                arm[hand] = ("skin", (210, 163, 148))
                arm[(hand[0], hand[1] + 1)] = ("skin", (181, 106, 104))
                for q, v in arm.items():
                    kind[q] = v
                for q in arm:
                    for dx, dy in N4:
                        nq = (q[0] + dx, q[1] + dy)
                        if nq not in kind or ((nq[0] - F) * d < 0 and nq not in arm and kind[nq][0] in ("coat", "back", "shirt") and dy != 0):
                            kind[nq] = ("ink", P_INK)
            vx, vy = -uy, ux                                        # 자루에 수직
            if vy < 0:
                vx, vy = -vx, -vy                                   # 날은 아래쪽으로
            wood, wood_d = (132, 92, 54), (96, 64, 38)
            steel, steel_l, steel_d = (176, 180, 190), (226, 230, 236), (120, 124, 136)
            drawn = {}
            for t in range(-1, 10):
                drawn[(round(hand[0] + ux * t), round(hand[1] + uy * t))] = wood if t % 3 else wood_d
            if tool == "hammer":
                drawn = {q: c for q, c in drawn.items() if abs(q[0] - hand[0]) + abs(q[1] - hand[1]) <= 9}
                for t in (5, 6, 7):
                    for w in (-2, -1, 0, 1, 2):
                        drawn[(round(hand[0] + ux * t + vx * w), round(hand[1] + uy * t + vy * w))] = steel if w < 2 else steel_d
            elif tool == "axe":
                for t in (7, 8, 9, 10):
                    for w in (1, 2, 3, 4):
                        if w == 4 and t in (7, 10):
                            continue
                        q = (round(hand[0] + ux * t + vx * w), round(hand[1] + uy * t + vy * w))
                        drawn[q] = steel_l if w >= 3 else (steel if w == 2 else steel_d)
                for t in (8, 9):
                    drawn[(round(hand[0] + ux * t - vx), round(hand[1] + uy * t - vy))] = steel_d
            else:
                for w10 in range(-50, 51, 5):
                    w = w10 / 10.0
                    t = 9.5 - (w * w) / 9.0
                    q = (round(hand[0] + ux * t + vx * w), round(hand[1] + uy * t + vy * w))
                    drawn[q] = steel_l if abs(w) >= 4 else steel
                    if abs(w) <= 3:
                        drawn.setdefault((round(hand[0] + ux * (t - 1) + vx * w), round(hand[1] + uy * (t - 1) + vy * w)), steel_d)
            for q, c in drawn.items():
                if 0 <= q[0] < 32 and 0 <= q[1] < 32 and kind.get(q, ("",))[0] not in ("skin", "eye"):
                    kind[q] = ("tool", c)
            for q in drawn:
                for dx, dy in N4:
                    nq = (q[0] + dx, q[1] + dy)
                    if nq not in kind and 0 <= nq[0] < 32 and 0 <= nq[1] < 32:
                        kind[nq] = ("ink", P_INK)
        # 7) 색 입히기
        out = Image.new("RGBA", (32, 32), CLEAR)
        op = out.load()
        for y in range(32):          # 그림자는 그대로
            for x in range(32):
                if 0 < px[x, y][3] < 255:
                    op[x, y] = px[x, y]
        for (x, y), (k, c) in kind.items():
            if k == "ink":
                v = P_INK
            elif k == "hair":
                v = _tint(c, (99, 74, 69), hair)
            elif k == "cap":
                v = tuple(min(255, int(u * (1.14, 1.05, 1.0, 0.92, 0.66)[c[0]])) for u in cap)
            elif k == "coat":
                v = _tint(c, (76, 64, 61), coat, shade)
            elif k == "back":
                v = _tint(c, (110, 125, 97), back, shade)
            elif k == "pants":
                v = _tint(c, (66, 80, 89), pants)
            elif k == "shirt":
                v = _tint(c, (219, 203, 188), shirt)
            elif k in ("bag", "tool"):
                v = c
            elif k == "line":
                v = (168, 118, 108)
            else:
                v = c
            op[x, y] = v + (255,)
        return out

    for role in OUTFITS:
        for g in ("m", "f"):
            for li, look in enumerate(LOOKS[g]):
                sheet = Image.new("RGBA", (PERSON_W * len(cells), PERSON_H * 4), (0, 0, 0, 0))
                for row in range(4):
                    for ci, (name, k) in enumerate(cells):
                        # 작업 장면의 몸은 원본 '찌르기'를 쓰지 않는다 (팔이 뒤로 뻗고 칼 자리에 구멍이 남는다).
                        # 서 있는 두 장을 번갈아 쓰고 도구만 휘두른다.
                        work = name == "Stab"
                        sn, sk = ("Idle", (0, 1, 1, 0)[k]) if work else (name, k)
                        cell = src[sn].crop((sk * 32, row * 32, sk * 32 + 32, row * 32 + 32))
                        swing = k if work else -1   # 작업 동작의 몇째 장인지
                        sheet.alpha_composite(recolor(cell, role, g == "f", look, row, swing), (ci * PERSON_W, row * PERSON_H))
                save(sheet, "person_%s_%s_%d" % (role, g, li))


def build_fx():
    """작업 임펙트: pixelfx(MIT) 효과 시트를 절반 크기로 줄여 가로 한 줄로 만든다.

    시트 다시 만들기: pixelfx 저장소에서
        node tools/render.mjs impacts/hit-spark impacts/blunt-hit spawn/poof --sheet --no-actor --bg none
    """
    import json
    for src, name, step in (("hit-spark", "fx_spark", 2), ("blunt-hit", "fx_thud", 2), ("poof", "fx_poof", 3)):
        base = os.path.join(ROOT, "assets", "source", "pixelfx", src)
        meta = json.load(open(base + ".json", encoding="utf-8"))["meta"]["pixelfx"]
        sheet = Image.open(base + ".png").convert("RGBA")
        fw, fh = meta["frameSize"]
        picks = list(range(9 if name == "fx_poof" else 0, meta["frames"], step))  # 펑 하는 흰 섬광은 뺀다
        w, h = fw // 2, fh // 2
        strip = Image.new("RGBA", (w * len(picks), h), (0, 0, 0, 0))
        for k, f in enumerate(picks):
            x, y = (f % meta["columns"]) * fw, (f // meta["columns"]) * fh
            frame = sheet.crop((x, y, x + fw, y + fh)).resize((w, h), Image.NEAREST)
            strip.alpha_composite(frame, (k * w, 0))
        px = strip.load()  # 옅게 깔린 빛은 걷어 낸다
        for y in range(strip.height):
            for x in range(strip.width):
                if px[x, y][3] < 90:
                    px[x, y] = (0, 0, 0, 0)
                else:
                    px[x, y] = px[x, y][:3] + (255,)
        save(strip, name)
        print("  %s: %d frames of %dx%d, pivot %s" % (name, len(picks), w, h, [meta["pivot"][0] // 2, meta["pivot"][1] // 2]))


def main():
    if not os.path.isdir(SRC):
        sys.exit("원본 에셋이 없습니다: " + SRC)
    os.makedirs(OUT, exist_ok=True)
    build_tiles()
    build_ground()
    build_water()
    build_from_source()
    build_campfire()
    build_garden()
    build_woodpile()
    build_cave()
    build_bridge()
    build_wall()
    build_herb_garden()
    build_fishing_spot()
    build_kitchen()
    build_nursery()
    for item in ("log", "ore", "bucket"):          # 사람이 들고 나르는 짐
        cut = from_render("carry_" + item, colors=6, sharpen=60)
        cut = cut.crop(cut.getbbox())
        im, _ = canvas(cut.width + 2, cut.height + 2)
        im.alpha_composite(cut, (1, 1))
        save(outline_alpha(im), "carry_" + item)
    build_person()
    build_fx()
    build_modern()  # 원본 집으로 만든 쉼터·작업장·폐건물을 현대식 건물로 덮어쓴다
    build_night_windows()


NIGHT_LIT = ("shelter_1", "shelter_2", "shelter_3", "scrapyard", "scrapyard_2", "scrapyard_3")


def build_night_windows():
    """우리 건물의 밤 불빛(<이름>_lights): 어두운 유리창 가운데 일부에 켜진 불만 따로 그린다. 폐건물은 만들지 않는다 (밤에도 캄캄하다).
    창 유리는 (28, 32, 38) 언저리의 푸른빛 도는 어두운 색이다. 붙어 있는 창 한 칸씩을 덩이로 보고 세 칸 중 두 칸쯤 켠다."""
    for name in NIGHT_LIT:
        im = Image.open(os.path.join(OUT, name + ".png")).convert("RGBA")
        px = im.load()
        lights, _ = canvas(im.width, im.height)
        lp = lights.load()
        glass = lambda p: p[3] == 255 and abs(p[0] - 28) <= 3 and abs(p[1] - 32) <= 3 and abs(p[2] - 38) <= 3
        seen, panes = set(), []
        for y in range(im.height):
            for x in range(im.width):
                if (x, y) in seen or not glass(px[x, y]):
                    continue
                stack, pane = [(x, y)], []
                seen.add((x, y))
                while stack:
                    cx, cy = stack.pop()
                    pane.append((cx, cy))
                    for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                        if 0 <= nx < im.width and 0 <= ny < im.height and (nx, ny) not in seen and glass(px[nx, ny]):
                            seen.add((nx, ny))
                            stack.append((nx, ny))
                panes.append(pane)
        for k, pane in enumerate(sorted(p for p in panes if len(p) >= 4)):
            if k % 3 == 1:
                continue                                     # 불 꺼진 방
            top = min(y for _, y in pane)
            for x, y in pane:
                lp[x, y] = (255, 222, 150, 255) if y == top else (244, 186, 98, 255)
        save(lights, name + "_lights")


if __name__ == "__main__":
    main()
