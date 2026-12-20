"""DST DXT5 KTEX, atlas and BILD v6 / ANIM v4 writers.

Binary layout follows the shipped build_world/build_pets encoders. Importing
this module never opens artwork or writes assets.
"""
from math import ceil, cos, radians, sin, tau
from hashlib import sha256
from pathlib import Path
from shutil import copyfile
from struct import pack
import sys
from xml.etree import ElementTree as XML
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

if __package__:
    from . import dxt5
else:
    import dxt5

ROOT = Path(__file__).resolve().parents[1]
BUILDINGS = {
    "pc_dark_terminal": "bldg_terminal_lv1",
    "pc_pal_bed": "bldg_bed_basic",
    "pc_pal_bed_upgraded": "bldg_bed_upgraded",
    "pc_shadow_spa": "bldg_spa",
    "pc_pal_feeder": "bldg_feeder",
    "pc_flesh_nursery": "bldg_nursery",
    "pc_pal_furnace": "bldg_furnace",
    "pc_archive": "bldg_archive",
    "pc_pal_workpost": "bldg_worksign",
    "pc_pal_vein": "bldg_vein",
    "pc_pal_supply_crate": "prop_pigking_crate",
}
HANDDRAWN_PACKS = {
    name: "build_camp_anims.py"
    for name in (*BUILDINGS, *(f"pc_dark_terminal_lv{level}" for level in range(1, 6)))
}


def power_of_two(value):
    return isinstance(value, int) and value > 0 and value & (value - 1) == 0


def next_power(value):
    return 1 << (max(1, value) - 1).bit_length()


def ktex(image):
    return dxt5.encode_ktex(image)


def atlas(images, output, side=2048):
    """Shelf pack with two-pixel edge extrusion and half-texel UV insets."""
    if not images or not power_of_two(side):
        raise ValueError("Atlas needs elements and a power-of-two width")
    placements, x, y, row = [], 0, 0, 0
    for name, image in sorted(images.items(), key=lambda pair: (-pair[1].height, pair[0])):
        width, height = image.size
        if width + 4 > side:
            raise ValueError(f"Atlas element too wide: {name}")
        if x + width + 4 > side:
            x, y, row = 0, y + row, 0
        placements.append((name, image.convert("RGBA"), x + 2, y + 2))
        x += width + 4
        row = max(row, height + 4)
    height = next_power(y + row)
    if height > 8192:
        raise ValueError(f"Atlas too tall: {output}")
    sheet = Image.new("RGBA", (side, height))
    root = XML.Element("Atlas")
    XML.SubElement(root, "Texture", filename=output.with_suffix(".tex").name)
    elements = XML.SubElement(root, "Elements")
    for name, image, x, y in placements:
        w, h = image.size
        sheet.paste(image, (x, y))
        for offset in (1, 2):
            sheet.paste(image.crop((0, 0, 1, h)), (x - offset, y))
            sheet.paste(image.crop((w - 1, 0, w, h)), (x + w - 1 + offset, y))
            sheet.paste(image.crop((0, 0, w, 1)), (x, y - offset))
            sheet.paste(image.crop((0, h - 1, w, h)), (x, y + h - 1 + offset))
        XML.SubElement(elements, "Element", name=name + ".tex",
                       u1=str((x + .5) / side), u2=str((x + w - .5) / side),
                       v1=str(1 - (y + h - .5) / height), v2=str(1 - (y + .5) / height))
    output.parent.mkdir(parents=True, exist_ok=True)
    output.with_suffix(".tex").write_bytes(ktex(sheet))
    XML.indent(root)
    XML.ElementTree(root).write(output.with_suffix(".xml"), encoding="utf-8", xml_declaration=True)


def ident(value):
    result = 0
    for byte in value.lower().encode("utf-8"):
        result = (result * 65599 + byte) & 0xffffffff
    return result


def string(value):
    data = value.encode("utf-8")
    return pack("<I", len(data)) + data


def symbols(names):
    return pack("<I", len(names)) + b"".join(pack("<I", ident(n)) + string(n) for n in names)


def animation(name, frames, output, pivot=(.5, .88), world_width=231, symbol="body", clips=None):
    """Encode state frames with their ground/attachment pivot, never baked offsets."""
    if not frames or not all(0 <= p <= 1 for p in pivot):
        raise ValueError(f"Invalid frames or pivot: {name}")
    size = next_power(max(max(im.size) for im in frames.values()))
    unique, indices, hashes = [], {}, {}
    for state, image in frames.items():
        digest = sha256(image.tobytes()).digest()
        if digest not in hashes:
            hashes[digest] = len(unique)
            unique.append(image)
        indices[state] = hashes[digest]
    columns = min(4, next_power(ceil(len(unique) ** .5)))
    rows = next_power(ceil(len(unique) / columns))
    sheet = Image.new("RGBA", (size * columns, size * rows))
    entries, vertices = bytearray(), bytearray()
    for index, image in enumerate(unique):
        if image.size != (size, size):
            raise ValueError(f"Animation frame needs a square power-of-two canvas: {name}")
        x, y = index % columns * size, index // columns * size
        sheet.paste(image, (x, y))
        entries += pack("<IIffffII", index, 1, 0, 0, size, size, index * 6, 6)
        for u, v in ((0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1)):
            vertices += pack("<6f", (u - .5) * size, (v - .5) * size, 0,
                             (x + u * size) / sheet.width, 1 - (y + v * size) / sheet.height, 0)
    bild = (pack("<4sIII", b"BILD", 6, 1, len(unique)) + string(name) + pack("<I", 1)
            + string("atlas-0.tex") + pack("<II", ident(symbol), len(unique)) + entries
            + pack("<I", len(vertices) // 24) + vertices + symbols([symbol]))
    if clips is None:
        clips = {}
        for state in frames:
            count = 8 if state in ("idle", "working") else 1
            clips[state] = (12, [(state, 1, 1 + (.015 if state == "working" else .004)
                                  * sin(tau * i / count), 0, 0, 0) for i in range(count)])
        facing = 255
    else:
        facing = 5  # DST horizontal facings, matching native hound side tracks.
    count = sum(len(track) for _, track in clips.values())
    anim = bytearray(pack("<4sIIIII", b"ANIM", 4, count, count, 0, len(clips)))
    scale = world_width / size
    for state, (fps, track) in clips.items():
        anim += string(state) + pack("<BIfI", facing, ident(name), fps, len(track))
        for pose, sx, sy, angle, dx, lift in track:
            ca, sa = cos(radians(angle)), sin(radians(angle))
            a, b, c, d = sx * ca, sx * sa, -sy * sa if sa else 0, sy * ca
            px, py = .5 - pivot[0], .5 - pivot[1]
            x = (a * px + c * py + dx) * world_width
            y = (b * px + d * py - lift) * world_width
            width, height = (abs(a) + abs(c)) * world_width, (abs(b) + abs(d)) * world_width
            anim += pack("<4fII", x, y, width, height, 0, 1)
            anim += pack("<III7f", ident(symbol), indices[pose], ident(symbol),
                         a * scale, b * scale, c * scale, d * scale, x, y, 0)
    anim += symbols([name, symbol])
    output.parent.mkdir(parents=True, exist_ok=True)
    # Staging starts empty. A second writer for the same bank is a build error.
    with ZipFile(output, "x") as archive:
        for filename, data in (("anim.bin", anim), ("build.bin", bild), ("atlas-0.tex", ktex(sheet))):
            archive.writestr(ZipInfo(filename), data, compress_type=ZIP_DEFLATED)


def structure_states(image):
    idle = image.copy()
    working = image.copy()
    glow = Image.new("RGBA", image.size)
    pen = ImageDraw.Draw(glow)
    w, h = image.size
    pen.ellipse((w * .31, h * .44, w * .69, h * .79), fill=(185, 148, 90, 37))
    glow = glow.filter(ImageFilter.GaussianBlur(12))
    glow.putalpha(ImageChops.multiply(glow.getchannel("A"), image.getchannel("A")))
    working.alpha_composite(glow)
    opened = image.rotate(-1, Image.Resampling.BICUBIC, center=(w * .5, h * .88))
    spent = ImageEnhance.Brightness(ImageEnhance.Color(image).enhance(.65)).enhance(.72)
    pen = ImageDraw.Draw(spent)
    pen.ellipse((w * .72, h * .13, w * .80, h * .21), fill="#95594F", outline="#1D1B18", width=2)
    return {"idle": idle, "closed": idle, "working": working, "open": opened, "spent": spent}


def preserve_handdrawn(name, output):
    """Keep the approved fixed-base pack intact, also in an empty build stage."""
    source = ROOT / "anim" / (name + ".zip")
    destination = output / "anim" / source.name
    compiler = HANDDRAWN_PACKS[name]
    if not source.is_file():
        raise ValueError(f"Protected hand-drawn pack missing: {source}; "
                         f"build it with tools/{compiler}. Legacy fallback requires --force-legacy.")
    if source.resolve() != destination.resolve():
        destination.parent.mkdir(parents=True, exist_ok=True)
        copyfile(source, destination)
    print(f"SKIP legacy {name}: preserved hand-drawn pack; rebuild with tools/{compiler}")
    return {"handdrawn": True, "bytes": destination.stat().st_size}


def build(images, pivots, output=ROOT, *, force_legacy=None):
    # art_pipeline shares this CLI flag but does not forward it to world builds.
    if force_legacy is None:
        force_legacy = "--force-legacy" in sys.argv[1:]
    for name, key in BUILDINGS.items():
        if name in HANDDRAWN_PACKS and not force_legacy:
            preserve_handdrawn(name, output)
            continue
        image = images[key]
        animation(name, structure_states(image), output / "anim" / (name + ".zip"), pivots[key])
    for level in range(1, 6):
        name = f"pc_dark_terminal_lv{level}"
        if name in HANDDRAWN_PACKS and not force_legacy:
            preserve_handdrawn(name, output)
            continue
        key = "bldg_terminal_lv5" if level >= 5 else "bldg_terminal_lv3" if level >= 3 else "bldg_terminal_lv1"
        drawing = images[key].copy()
        pen = ImageDraw.Draw(drawing)
        for mark in range(level):
            x, y = drawing.width * (.37 + mark * .055), drawing.height * .65
            pen.polygon(((x, y - 6), (x + 5, y), (x, y + 6), (x - 5, y)), fill="#B49A70", outline="#1D1B18")
        animation(name, structure_states(drawing), output / "anim" / (name + ".zip"), pivots[key])


if __name__ == "__main__":
    from art_pipeline import main
    main()
