"""Build inventory portraits for both tiers of linked capture spheres."""
from pathlib import Path
from struct import pack
import sys
from xml.etree import ElementTree as XML

from PIL import Image, ImageDraw, ImageEnhance
from pet_art import KINDS, render

OUT = Path(__file__).resolve().parents[1] / "images"
INK, IRON, BRASS, LIGHT = "#160f10", "#293338", "#ca8041", "#ffefc0"
WIDTH, HEIGHT, STRIDE = 1024, 512, 64


def portrait(key):
    art = render(key, size=384)
    art = art.crop(art.getchannel("A").point(lambda a: 255 if a > 90 else 0).getbbox())
    # Crop the feet behind the front of the shell. Keep the ears and horns.
    ratio = min(180 / art.width, 170 / art.height)
    return art.resize((round(art.width * ratio), round(art.height * ratio)), Image.Resampling.LANCZOS)


def icon(face, relic, inside):
    metal, accent = ("#854523", "#ffd06c") if relic else ("#155d64", "#88f4d2")
    image = Image.new("RGBA", (192, 192))
    pen = ImageDraw.Draw(image)
    pen.ellipse((6, 8, 186, 188), IRON, INK, 10)
    pen.ellipse((19, 19, 173, 174), metal if inside else INK, accent, 6)
    if relic:
        for side in (0, 1):
            pen.polygon([(abs(side * 192 - x), y) for x, y in
                         [(3, 9), (49, 33), (18, 76)]], accent, INK, 6)
    if not inside:
        face = ImageEnhance.Color(face).enhance(.35)
    image.alpha_composite(face, ((192 - face.width) // 2, 4))
    pen.polygon([(5, 104), (89, 129), (187, 101), (169, 151), (126, 179),
                 (69, 178), (23, 148)], metal, INK, 8)
    pen.line([(19, 118), (91, 140), (174, 115)], BRASS, 10)
    pen.line([(25, 115), (68, 128)], LIGHT, 4)
    pen.ellipse((62, 117, 130, 185), INK, BRASS, 7)
    if inside:
        pen.polygon([(96, 127), (115, 151), (96, 176), (77, 151)], accent)
        pen.polygon([(96, 127), (96, 151), (77, 151)], LIGHT)
        pen.polygon([(96, 151), (115, 151), (96, 176)], metal)
    else:
        pen.polygon([(96, 125), (120, 151), (105, 151), (105, 171),
                     (87, 171), (87, 151), (72, 151)], LIGHT)
    return image.resize((60, 60), Image.Resampling.LANCZOS)


def build():
    sheet = Image.new("RGBA", (WIDTH, HEIGHT))
    atlas = XML.Element("Atlas")
    XML.SubElement(atlas, "Texture", filename="pc_spheres.tex")
    elements = XML.SubElement(atlas, "Elements")
    for key in KINDS:
        face = portrait(key)
        for tier in ("bound", "relic"):
            for state in ("in", "out"):
                row, col = divmod(len(elements), WIDTH // STRIDE)
                x, y = col * STRIDE + 2, row * STRIDE + 2
                assert y + STRIDE - 2 <= HEIGHT
                tile = icon(face, tier == "relic", state == "in")
                sheet.paste(tile, (x, y))
                XML.SubElement(elements, "Element", name=f"pc_{tier}_{key}_{state}.tex",
                               u1=str((x + .5) / WIDTH), u2=str((x + tile.width - .5) / WIDTH),
                               v1=str(1 - (y + tile.height - .5) / HEIGHT), v2=str(1 - (y + .5) / HEIGHT))
    XML.indent(atlas)
    XML.ElementTree(atlas).write(OUT / "pc_spheres.xml", encoding="utf-8")
    pixels = sheet.transpose(Image.Transpose.FLIP_TOP_BOTTOM).convert("RGBa").tobytes()
    header = 0xfffc0000 | (1 << 13) | (1 << 9) | (4 << 4)
    (OUT / "pc_spheres.tex").write_bytes(
        pack("<4sIHHHI", b"KTEX", header, WIDTH, HEIGHT, WIDTH * 4, len(pixels)) + pixels)
    if len(sys.argv) > 1:
        background = Image.new("RGBA", sheet.size, "#4a4034")
        background.alpha_composite(sheet)
        background.save(sys.argv[1])


if __name__ == "__main__":
    build()
