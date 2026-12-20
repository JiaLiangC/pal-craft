"""Build only the standalone Myth UI atlas and its compact visual proof sheet."""
from pathlib import Path
from xml.etree import ElementTree as XML

from PIL import Image, ImageDraw

from dxt5 import decode_ktex, encode_ktex, validate_ktex

ROOT = Path(__file__).resolve().parents[1]
KEYS = ("crest_fire", "crest_ice", "crest_bolt", "crest_shadow", "crest_lunar",
        "crest_heal", "crest_earth", "scroll_corner")
SIDE, TILE, GUTTER = 512, 128, 4
PREVIEW = Path("/tmp/wave6b-ui-crests.webp")


def build():
    sheet = Image.new("RGBA", (SIDE, SIDE))
    atlas = XML.Element("Atlas")
    XML.SubElement(atlas, "Texture", filename="pc_myth_ui.tex")
    elements = XML.SubElement(atlas, "Elements")
    regions = []
    for i, key in enumerate(KEYS):
        path = ROOT / "art_raw" / "ui_myth" / (key + ".png")
        with Image.open(path) as raw:
            if raw.mode != "RGBA" or raw.size != (256, 256):
                raise ValueError(f"{path}: expected 256x256 RGBA")
            alpha = raw.getchannel("A")
            if alpha.getextrema() != (0, 255) or not alpha.getbbox():
                raise ValueError(f"{path}: expected transparent background and opaque ink")
            # Filter associated alpha so invisible RGB cannot leave pale fringes.
            tile = raw.convert("RGBa").resize((TILE, TILE), Image.Resampling.LANCZOS).convert("RGBA")
        x = GUTTER + i % 3 * (TILE + 2 * GUTTER)
        y = GUTTER + i // 3 * (TILE + 2 * GUTTER)
        sheet.paste(tile, (x, y))
        regions.append((x, y, x + TILE, y + TILE))
        XML.SubElement(elements, "Element", name="pc_" + key + ".tex",
                       u1=str((x + .5) / SIDE), u2=str((x + TILE - .5) / SIDE),
                       v1=str(1 - (y + TILE - .5) / SIDE), v2=str(1 - (y + .5) / SIDE))

    data = encode_ktex(sheet)
    levels = validate_ktex(data, "pc_myth_ui.tex")
    output = ROOT / "images" / "ui"
    output.mkdir(parents=True, exist_ok=True)
    (output / "pc_myth_ui.tex").write_bytes(data)
    XML.indent(atlas, space="  ")
    XML.ElementTree(atlas).write(output / "pc_myth_ui.xml", encoding="utf-8", xml_declaration=True)

    # Inspect the actual compressed atlas, including its small in-game crest size.
    decoded = decode_ktex(data).convert("RGBA")
    proof = Image.new("RGB", (672, 360), "#e9d8b8")
    draw = ImageDraw.Draw(proof)
    for i, (key, region) in enumerate(zip(KEYS, regions)):
        left, top = i % 4 * 168, i // 4 * 180
        for yy in range(top + 4, top + 136, 8):
            for xx in range(left + 18, left + 150, 8):
                if ((xx - left - 18) // 8 + (yy - top - 4) // 8) % 2:
                    draw.rectangle((xx, yy, xx + 7, yy + 7), fill="#d9c6a6")
        icon = decoded.crop(region)
        proof.paste(icon, (left + 20, top + 6), icon)
        small = icon.resize((24, 24), Image.Resampling.LANCZOS)
        proof.paste(small, (left + 70, top + 142), small)
        draw.text((left + 12, top + 167), key, fill="#302b23")
    proof.save(PREVIEW, quality=70, method=6)
    print(f"pc_myth_ui: {SIDE}x{SIDE}, {len(KEYS)} elements at {TILE}x{TILE}, "
          f"DXT5, {len(levels)} validated mips, {len(data)} bytes")
    print(f"Preview: {PREVIEW} ({PREVIEW.stat().st_size} bytes)")


if __name__ == "__main__":
    build()
