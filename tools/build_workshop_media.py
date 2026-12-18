#!/usr/bin/env python3
"""Build the Workshop art, DST icon and private review sheet with Pillow."""
import argparse
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

import dxt5

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / "art_raw/workshop"
SERIF = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"
CJK = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
BRASS, GOLD, INK = "#BD8A36", "#E8C97E", "#0E1613"
WOOD = "#1D2723"
LANCZOS = Image.Resampling.LANCZOS
PANELS = (
    ("01_pets_tier1_evo_shiny", "27 种原生生物 · 44 分支进化"),
    ("03_buildings_camp_panoramic", "吃饱睡好 · 营地自己热闹运转"),
    ("20_action_plant_farm", "伐木耕地运货 · 远行回来满仓"),
    ("22_action_combat_skills", "单人走位友好 · 轮盘带队打 Boss"),
)


def label(draw, box, text, size, color="#FFF7E6"):
    """Center the actual ink bounds, including descenders, inside a safe area."""
    font = ImageFont.truetype(SERIF, size) if text.isascii() else ImageFont.truetype(CJK, size, index=2)
    left, top, right, bottom = font.getbbox(text)
    x1, y1, x2, y2 = box
    shadow = max(2, size // 22)
    if right - left + 4 > x2 - x1 or bottom - top + shadow + 2 > y2 - y1:
        raise ValueError(f"Text exceeds safe area {box}: {text}")
    x, y = (x1+x2-left-right)//2, (y1+y2-top-bottom)//2
    draw.text((x, y+shadow), text, font=font, fill=INK, stroke_width=2)
    draw.text((x, y), text, font=font, fill=color, stroke_width=1, stroke_fill=INK)


def diamond(draw, x, y, r):
    draw.polygon([(x-r, y), (x, y-r), (x+r, y), (x, y+r)], GOLD)
    draw.polygon([(x-r, y), (x, y+r), (x+r, y), (x, y+2)], BRASS)


def cover():
    with Image.open(MEDIA / "pet_together_cover_raw.png") as source:
        if source.size != (1024, 1024):
            raise ValueError(source.size)
        image = source.convert("RGB")
    vignette = Image.new("L", image.size, 225)
    ImageDraw.Draw(vignette).rounded_rectangle((42, 42, 981, 981), 112, fill=0)
    image.paste("#1F2A25", (0, 0, 1024, 1024), vignette.filter(ImageFilter.GaussianBlur(46)))
    draw = ImageDraw.Draw(image, "RGBA")
    for inset, width, color in [(0, 15, INK), (9, 5, BRASS), (14, 1, GOLD), (21, 2, BRASS)]:
        draw.rectangle((inset, inset, 1023-inset, 1023-inset), outline=color, width=width)
    for x, dx in [(22, 1), (1001, -1)]:
        for y, dy in [(22, 1), (1001, -1)]:
            draw.polygon([(x, y), (x+dx*93, y), (x+dx*29, y+dy*29), (x, y+dy*93)], INK)
            draw.line([(x+dx*93, y), (x+dx*29, y+dy*29), (x, y+dy*93)], BRASS, 3)
            diamond(draw, x+dx*13, y+dy*13, 9)

    # Folded ribbon ends, with a stepped brass bevel on the central board.
    for x, dx in [(17, 1), (1006, -1)]:
        tail = [(x+dx*u, v) for u, v in [(0, 840), (92, 853), (92, 983), (0, 968), (28, 906)]]
        draw.polygon(tail, "#3A3222", BRASS, 3)
        draw.line(tail[0:2], GOLD, 2)
    for inset, color in [(0, INK), (5, BRASS), (9, "#513D24"), (13, GOLD), (15, "#1F2A25")]:
        l, t, r, b = 57+inset, 798+inset, 966-inset, 997-inset
        cut = 33 - inset//2
        draw.polygon([(l+cut, t), (r-cut, t), (r, t+cut), (r, b-cut),
                      (r-cut, b), (l+cut, b), (l, b-cut), (l, t+cut)], color)
    rng = random.Random(63)
    for _ in range(175):
        x, y = rng.randrange(98, 840), rng.randrange(816, 979)
        length = rng.randrange(20, min(230, 926-x))
        draw.line([(x, y), (x+length//2, y+rng.randint(-3, 3)), (x+length, y)],
                  rng.choice([(232, 201, 126, 17), (0, 0, 0, 60)]), 1)
    for x, dx in [(106, 1), (917, -1)]:
        diamond(draw, x, 868, 13)
        draw.line((x, 890, x, 919, x+dx*30, 949, x+dx*85, 949), BRASS, 2)
        diamond(draw, x+dx*85, 949, 5)
    label(draw, (126, 814, 898, 925), "Pet Together", 104, "#FFE3A0")
    label(draw, (199, 923, 825, 975), "宠伴同行 · 捕捉进化与宠物营地", 42, "#F3E7CE")
    return image


def banner(source):
    image = Image.new("RGB", (1920, 1080), WOOD)
    draw = ImageDraw.Draw(image, "RGBA")
    for inset, color, width in [(5, BRASS, 3), (10, GOLD, 1)]:
        draw.rectangle((inset, inset, 1919-inset, 1079-inset), outline=color, width=width)
    for i, (name, caption) in enumerate(PANELS):
        row, col = divmod(i, 2)
        x, y = 21+946*col, 21+526*row
        with Image.open(source / (name + ".png")) as shot:
            if shot.size != (1280, 800):
                raise ValueError((name, shot.size))
            # Bias slightly downward to keep subjects above the caption.
            cell = ImageOps.fit(shot.convert("RGB"), (932, 512), LANCZOS, centering=(.5, .58))
        image.paste(cell, (x, y))
        draw.rectangle((x-3, y-3, x+934, y+514), outline=BRASS, width=2)
        draw.rectangle((x, y+434, x+931, y+511), (29, 39, 35, 224))
        draw.line((x, y+434, x+931, y+434), GOLD, 3)
        # Reserve the entire intersection on the upper two caption bars.
        left = x + (238 if i == 1 else 0)
        right = x + 932 - (238 if i == 0 else 0)
        label(draw, (left+20, y+440, right-20, y+508), caption, 42)
        for edge in (left+20, right-20):
            diamond(draw, edge, y+474, 7)
    for inset, color, width in [(0, "#D4A955", 4), (7, GOLD, 1)]:
        draw.rounded_rectangle((720+inset, 492+inset, 1199-inset, 587-inset), 47-inset,
                               fill="#1B2622", outline=color, width=width)
    for x in (766, 1153):
        diamond(draw, x, 540, 11)
    label(draw, (795, 501, 1125, 546), "Pet Together", 40, "#FFE3A0")
    label(draw, (850, 545, 1070, 580), "宠伴同行", 28)
    return image


def write_icon(image):
    data = dxt5.encode_ktex(image.resize((256, 256), LANCZOS))
    levels = dxt5.validate_ktex(data, "modicon.tex")
    (ROOT / "modicon.tex").write_bytes(data)
    (ROOT / "modicon.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<Atlas>
  <Texture filename="modicon.tex" />
  <Elements>
    <Element name="modicon.tex" u1="0" u2="1" v1="0" v2="1" />
  </Elements>
</Atlas>
""", encoding="utf-8")
    print(f"modicon.tex: {len(data)} bytes, DXT5, {len(levels)} levels", [w for w, _, _ in levels])


def review(square, wide):
    path = Path("/tmp/palcraft_workshop_art_qa.webp")
    sheet = Image.new("RGB", (1312, 704), WOOD)
    sheet.paste(square.resize((512, 512), Image.Resampling.BICUBIC), (8, 8))
    sheet.paste(square.resize((160, 160), LANCZOS), (184, 532))
    sheet.paste(wide.resize((768, 432), Image.Resampling.BICUBIC), (536, 8))
    sheet.save(path, quality=70, method=6)
    print(path, path.stat().st_size, "bytes")
    if path.stat().st_size >= 115000:
        raise ValueError("Review sheet exceeds 115 KB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path("/tmp/palcraft-final-shots-raw"))
    args = parser.parse_args()
    square, wide = cover(), banner(args.source)
    square.save(MEDIA / "pet_together_cover.png")
    wide.save(MEDIA / "workshop_banner_4grid.png")
    write_icon(square)
    review(square, wide)
