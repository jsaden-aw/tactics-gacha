#!/usr/bin/env python3
"""Generates placeholder pixel-art sprites into assets/sprites/ from data/*.json.

Each unit gets a 32x40 sprite: silhouette by class (or enemy type), colored with the unit's
`color`, a dark outline and a small rarity gem. Replace any PNG with real art of the same name.
Usage: python3 tools/gen_placeholder_art.py   (needs Pillow)
"""
import json
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites")
W, H = 32, 40

ELEMENT_ACCENT = {
    "flame": (255, 120, 40), "tide": (60, 150, 255), "gale": (120, 230, 160),
    "stone": (190, 150, 90), "radiant": (255, 240, 150), "umbral": (170, 110, 255),
}
SKIN = (238, 200, 160)


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def shade(c, f):
    return tuple(max(0, min(255, int(v * f))) for v in c)


def humanoid(d, col, accent, cls):
    dark = shade(col, 0.6)
    # legs
    d.rectangle([12, 30, 14, 37], fill=dark)
    d.rectangle([17, 30, 19, 37], fill=dark)
    # body
    if cls == "vanguard":
        d.rectangle([9, 17, 22, 30], fill=col)
    elif cls in ("arcanist", "warden"):
        d.polygon([(11, 17), (20, 17), (23, 33), (8, 33)], fill=col)  # robe
    else:
        d.rectangle([11, 17, 20, 30], fill=col)
    d.rectangle([11, 26, 20, 27], fill=dark)  # belt
    # head
    d.ellipse([11, 6, 20, 16], fill=SKIN)
    d.rectangle([11, 5, 20, 9], fill=shade(col, 0.45))  # hair/hood
    d.point([(13, 12), (18, 12)], fill=(30, 30, 40))
    # gear by class
    if cls == "vanguard":
        d.rectangle([3, 16, 9, 29], fill=accent)
        d.rectangle([4, 17, 8, 28], fill=shade(accent, 0.8))
    elif cls == "striker":
        d.line([(23, 20), (28, 13)], fill=(220, 220, 230), width=2)
        d.point([(22, 21)], fill=accent)
    elif cls == "marksman":
        d.arc([20, 12, 30, 32], start=270, end=90, fill=shade(accent, 0.9), width=2)
        d.line([(25, 12), (25, 32)], fill=(240, 240, 240))
    elif cls == "arcanist":
        d.line([(25, 8), (25, 36)], fill=(120, 80, 50), width=2)
        d.ellipse([22, 4, 28, 10], fill=accent)
    elif cls == "warden":
        d.line([(25, 10), (25, 36)], fill=(200, 180, 120), width=2)
        d.ellipse([21, 4, 29, 12], outline=accent, width=2)


def hound(d, col, accent):
    dark = shade(col, 0.6)
    d.ellipse([5, 20, 26, 31], fill=col)
    d.ellipse([20, 14, 30, 24], fill=col)
    d.polygon([(22, 14), (24, 9), (26, 14)], fill=dark)
    for x in (7, 11, 19, 23):
        d.rectangle([x, 30, x + 2, 37], fill=dark)
    d.line([(5, 24), (1, 18)], fill=dark, width=2)
    d.point([(27, 18)], fill=accent)


def golem(d, col, accent):
    dark = shade(col, 0.6)
    d.rectangle([7, 12, 24, 31], fill=col)
    d.rectangle([11, 4, 20, 12], fill=col)
    d.rectangle([1, 13, 7, 27], fill=dark)
    d.rectangle([24, 13, 30, 27], fill=dark)
    d.rectangle([9, 31, 14, 38], fill=dark)
    d.rectangle([17, 31, 22, 38], fill=dark)
    d.rectangle([13, 7, 18, 8], fill=accent)
    d.polygon([(13, 16), (18, 16), (15, 24)], fill=accent)


def wisp(d, col, accent):
    d.polygon([(16, 2), (24, 16), (26, 28), (16, 36), (6, 28), (8, 16)], fill=col)
    d.polygon([(16, 12), (21, 22), (16, 32), (11, 22)], fill=accent)
    d.point([(13, 22), (19, 22)], fill=(40, 20, 10))


def hooded(d, col, accent, cls):
    dark = shade(col, 0.6)
    d.polygon([(16, 3), (24, 14), (25, 36), (7, 36), (8, 14)], fill=col)
    d.ellipse([11, 8, 21, 18], fill=(20, 18, 28))
    d.point([(14, 13), (18, 13)], fill=accent)
    d.rectangle([7, 33, 25, 36], fill=dark)
    if cls == "marksman":
        d.arc([20, 12, 30, 32], start=270, end=90, fill=(150, 130, 110), width=2)
    else:
        d.line([(26, 8), (26, 36)], fill=(90, 70, 50), width=2)
        d.ellipse([23, 4, 29, 10], fill=accent)


def boss(d, col, accent):
    dark = shade(col, 0.6)
    d.polygon([(16, 1), (28, 10), (30, 38), (2, 38), (4, 10)], fill=col)
    d.rectangle([9, 6, 23, 16], fill=dark)
    d.point([(12, 11), (13, 11), (19, 11), (20, 11)], fill=accent)
    d.line([(28, 6), (28, 38)], fill=(170, 170, 190), width=2)
    d.polygon([(4, 10), (0, 4), (8, 8)], fill=dark)
    d.polygon([(28, 10), (31, 4), (24, 8)], fill=dark)


def outline(img):
    px = img.load()
    out = img.copy()
    opx = out.load()
    for y in range(H):
        for x in range(W):
            if px[x, y][3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < W and 0 <= ny < H and px[nx, ny][3] > 0:
                        opx[x, y] = (20, 16, 24, 255)
                        break
    return out


def make(uid, d, enemy):
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(img)
    col = hexrgb(d.get("color", "#cccccc"))
    accent = ELEMENT_ACCENT.get(d.get("element"), (255, 255, 255))
    cls = d.get("class", "striker")
    if not enemy:
        humanoid(dr, col, accent, cls)
    elif d.get("art") == "hound":
        hound(dr, col, accent)
    elif d.get("art") == "golem":
        golem(dr, col, accent)
    elif d.get("art") == "wisp":
        wisp(dr, col, accent)
    elif d.get("boss") or d.get("foe"):
        boss(dr, col, accent)
    else:
        hooded(dr, col, accent, cls)
    img = outline(img)
    if not enemy:  # rarity gem
        r = int(d.get("rarity", 3))
        gem = {3: (120, 180, 255), 4: (200, 120, 255), 5: (255, 210, 60)}[r]
        ImageDraw.Draw(img).rectangle([1, 1, 3, 3], fill=gem, outline=(20, 16, 24))
    img.save(os.path.join(OUT, uid + ".png"))


def portrait_sheet(all_units):
    sheet = Image.new("RGBA", (W * len(all_units), H), (40, 44, 60, 255))
    for i, uid in enumerate(all_units):
        sheet.alpha_composite(Image.open(os.path.join(OUT, uid + ".png")), (i * W, 0))
    sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save(os.path.join(ROOT, "docs", "sprites_preview.png"))


def icon():
    img = Image.new("RGBA", (64, 64), (30, 34, 52, 255))
    d = ImageDraw.Draw(img)
    d.polygon([(32, 6), (52, 30), (32, 58), (12, 30)], fill=(255, 210, 90), outline=(255, 245, 200))
    d.polygon([(32, 16), (44, 30), (32, 48), (20, 30)], fill=(255, 150, 60))
    img.resize((256, 256), Image.NEAREST).save(os.path.join(ROOT, "assets", "icon.png"))


def textures():
    """Labyrinth wall / floor / ceiling tiles (32x32, tile seamlessly)."""
    import random
    out = os.path.join(ROOT, "assets", "textures")
    os.makedirs(out, exist_ok=True)
    rnd = random.Random(7)

    def noise(img, base, amount):
        px = img.load()
        for y in range(32):
            for x in range(32):
                f = 1.0 + rnd.uniform(-amount, amount)
                px[x, y] = tuple(max(0, min(255, int(c * f))) for c in base) + (255,)

    # wall: stone bricks
    wall = Image.new("RGBA", (32, 32))
    noise(wall, (92, 98, 112), 0.08)
    d = ImageDraw.Draw(wall)
    mortar = (46, 48, 58)
    for y in (0, 8, 16, 24):
        d.line([(0, y), (31, y)], fill=mortar)
        off = 0 if (y // 8) % 2 == 0 else 8
        for x in range(off, 32 + off, 16):
            d.line([(x % 32, y), (x % 32, y + 7)], fill=mortar)
    for _ in range(6):  # moss
        x, y = rnd.randrange(32), rnd.randrange(32)
        d.point([(x, y), ((x + 1) % 32, y)], fill=(70, 110, 90))
    wall.save(os.path.join(out, "lab_wall.png"))
    # floor: flagstones
    floor = Image.new("RGBA", (32, 32))
    noise(floor, (70, 74, 84), 0.07)
    d = ImageDraw.Draw(floor)
    for v in (0, 16):
        d.line([(0, v), (31, v)], fill=(40, 42, 50))
        d.line([(v, 0), (v, 31)], fill=(40, 42, 50))
    floor.save(os.path.join(out, "lab_floor.png"))
    # ceiling: dark rough rock
    ceil = Image.new("RGBA", (32, 32))
    noise(ceil, (38, 40, 52), 0.12)
    ceil.save(os.path.join(out, "lab_ceiling.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    chars = json.load(open(os.path.join(ROOT, "data", "characters.json")))["characters"]
    enemies = json.load(open(os.path.join(ROOT, "data", "enemies.json")))["enemies"]
    for uid, d in chars.items():
        make(uid, d, False)
    for uid, d in enemies.items():
        make(uid, d, True)
    portrait_sheet(list(chars) + list(enemies))
    icon()
    textures()
    print("wrote", len(chars) + len(enemies), "sprites to", OUT)


if __name__ == "__main__":
    main()
