"""Normalize the approved woodcut PNGs and build reproducible DST assets.

Usage: python3 tools/art_pipeline.py [--art-raw DIR] [--output DIR]
       python3 tools/art_pipeline.py --check-only
       python3 tools/art_pipeline.py --skill-glyphs-only [--skill-preview FILE.webp]
Check-only validates inputs, derived canvases and encoders in disposable staging.
No artwork or binary payload is ever printed.
"""
import argparse
from collections import deque
from dataclasses import dataclass
import json
import math
from pathlib import Path
import random
import re
import shutil
from struct import pack_into, unpack_from
import subprocess
import tempfile
from xml.etree import ElementTree

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps
from build_world import ROOT, atlas, power_of_two
import build_world
import build_pets
import build_flowers
import build_sphere_icons
import dxt5
import skill_glyphs

MANIFESTS = ("mvp-0.8.json", "pack-0.9.json", "pack-0.10.json", "pack-tierc.json", "flowers.json")


INK = "#1D1B18"
ATTRIBUTES = dict(fire="#B85038", ice="#4E8AA3", thunder="#B8963A", grass="#5E8549",
                  rock="#827564", dark="#6A528C", lunar="#83B8CC", shadow="#7E55A3")
TRAITS = ("lumber_pro", "swift_foot", "huge_power", "frugal", "pickup", "iron_gut", "glutton",
          "early_bird", "gourmet", "night_owl", "lightning_rod", "ice_coat", "flame_body",
          "flower_veil", "sturdy", "tough_claws", "healer", "loyal_guard", "lunar_grace", "planar_bond")
SKILLS = ("work_chant", "chain_chop", "replant", "rock_breaker", "vein_scent", "bulk_haul",
          "urgent_delivery", "fresh_saddle", "gather_all", "camp_chef", "frugal_cook", "frost_firefight",
          "honey_care", "sample_sort", "pack_pounce", "shadow_fang", "flame_combo", "fire_storm",
          "cold_breath", "ice_smash", "thunder_interrupt", "thunder_call", "iron_charge", "rock_guard",
          "thorn_aura", "heavy_combo", "web_ambush", "honey_heal", "life_bloom", "agile_escape",
          "shadow_curtain", "despair_hammer", "void_assault", "abyss_bite", "enlightened_beam",
          "crystal_burst", "moon_stomp", "moon_shelter")
DISTRICTS = ("golden_forest", "aroma_kitchen", "bee_garden", "recovery_court", "logistics_hub", "hearth_workshop")


@dataclass(frozen=True)
class Asset:
    id: str
    category: str
    path: Path
    size: tuple
    pivot: tuple
    padding: float


def companion_banks(assets=None):
    """Use approved IDs: a missing ZIP must never shrink the expected roster."""
    if assets is None:
        assets = {item["id"] for filename in MANIFESTS
                  for item in json.loads((ROOT / "tools/art" / filename).read_text(encoding="utf-8"))["items"]}
    return tuple(build_pets.appearances(assets))


def raw_directory():
    local = ROOT / "art_raw"
    if local.is_dir():
        return local
    result = subprocess.run(["git", "rev-parse", "--git-common-dir"], cwd=ROOT,
                            capture_output=True, text=True, check=True)
    common = Path(result.stdout.strip())
    if not common.is_absolute():
        common = ROOT / common
    return common.resolve().parent / "art_raw"


def output_path(root, relative):
    path = root / relative
    if not path.resolve().is_relative_to(root.resolve()):
        raise ValueError(f"Output escapes destination: {relative}")
    return path


def load_assets(raw):
    overrides = {}
    metadata = raw / "art_manifest.json"
    if metadata.exists():
        document = json.loads(metadata.read_text(encoding="utf-8"))
        entries = document.get("items", document.get("assets", document)) if isinstance(document, dict) else document
        if isinstance(entries, list):
            for entry in entries:
                if not isinstance(entry, dict) or not isinstance(entry.get("id"), str) or entry["id"] in overrides:
                    raise ValueError("Invalid or duplicate art override")
                overrides[entry["id"]] = entry
        elif isinstance(entries, dict):
            overrides = entries.copy()
        else:
            raise ValueError("art_manifest.json must contain keyed assets or an items list")
    assets, seen_paths = {}, set()
    for filename in MANIFESTS:
        document = json.loads((ROOT / "tools/art" / filename).read_text(encoding="utf-8"))
        for item in document["items"]:
            key = item["id"]
            if not isinstance(key, str) or not re.fullmatch(r"[a-z0-9_]+", key):
                raise ValueError(f"Invalid approved asset ID: {key}")
            override = overrides.pop(key, {})
            if not isinstance(override, dict) or override.get("id", key) != key:
                raise ValueError(f"Invalid override for immutable asset ID: {key}")
            values = {**document.get("defaults", {}), **item, **override}
            relative = Path(values["out"])
            path = (raw / relative).resolve()
            if relative.is_absolute() or not path.is_relative_to(raw.resolve()):
                raise ValueError(f"Asset escapes art-raw: {key}")
            if key in assets or path in seen_paths:
                raise ValueError(f"Duplicate asset ID or output: {key}")
            size = tuple(int(n) for n in values["resize"].lower().split("x"))
            pivot = (float(values.get("pivot_x", .5)), float(values["pivot_y"]))
            padding = float(values.get("pad_ratio", .08))
            if len(size) != 2 or not all(power_of_two(n) and 32 <= n <= 2048 for n in size):
                raise ValueError(f"Invalid power-of-two resolution: {key}")
            if not all(math.isfinite(n) and 0 <= n <= 1 for n in pivot) or not 0 <= padding < .4:
                raise ValueError(f"Invalid pivot or padding: {key}")
            if not path.is_file():
                raise ValueError(f"Missing approved PNG: {relative}")
            assets[key] = Asset(key, values["category"], path, size, pivot, padding)
            seen_paths.add(path)
    if overrides:
        raise ValueError(f"Unknown override IDs: {sorted(overrides)}")
    if len(assets) != 179:
        raise ValueError(f"Expected 179 approved source assets, got {len(assets)}")
    return assets


def remove_islands(alpha, minimum=16):
    """Connected run labels avoid allocating a Python tuple per opaque pixel."""
    width, height = alpha.size
    data = alpha.tobytes()
    parents, counts, runs, previous = [], [], [], []

    def root(label):
        while parents[label] != label:
            parents[label] = parents[parents[label]]
            label = parents[label]
        return label

    for y in range(height):
        current, x, cursor = [], 0, 0
        while x < width:
            if data[y * width + x] < 8:
                x += 1
                continue
            start = x
            while x < width and data[y * width + x] >= 8:
                x += 1
            label = len(parents)
            parents.append(label)
            counts.append(x - start)
            while cursor < len(previous) and previous[cursor][1] < start:
                cursor += 1
            index = cursor
            while index < len(previous) and previous[index][0] <= x:
                other = root(previous[index][2])
                here = root(label)
                if other != here:
                    parents[other] = here
                    counts[here] += counts[other]
                index += 1
            current.append((start, x, label))
            runs.append((y, start, x, label))
        previous = current
    clean = bytearray(len(data))
    for y, start, end, label in runs:
        if counts[root(label)] >= minimum:
            offset = y * width
            clean[offset + start:offset + end] = data[offset + start:offset + end]
    return Image.frombytes("L", alpha.size, bytes(clean))


def clean_alpha(image):
    alpha = image.getchannel("A")
    # Only flood a neutral, uniform matte connected to the canvas border.
    # Enclosed eyes, pale fur and highlights cannot be removed by this operation.
    if alpha.getextrema()[0] == 255:
        width, height = image.size
        pixels = image.load()
        corners = [pixels[x, y][:3] for x, y in ((0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1))]
        reference = tuple(sum(c[i] for c in corners) // 4 for i in range(3))
        if max(reference) - min(reference) > 24 or any(max(abs(c[i] - reference[i]) for i in range(3)) > 18 for c in corners):
            raise ValueError("Opaque source has no unambiguous neutral border matte")
        mask, visited, queue = bytearray(b"\xff" * (width * height)), bytearray(width * height), deque()
        for x in range(width):
            queue.extend(((x, 0), (x, height - 1)))
        for y in range(height):
            queue.extend(((0, y), (width - 1, y)))
        while queue:
            x, y = queue.popleft()
            index = y * width + x
            if visited[index]:
                continue
            visited[index] = 1
            if max(abs(pixels[x, y][i] - reference[i]) for i in range(3)) > 28:
                continue
            mask[index] = 0
            for xx, yy in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if 0 <= xx < width and 0 <= yy < height and not visited[yy * width + xx]:
                    queue.append((xx, yy))
        alpha = Image.frombytes("L", image.size, bytes(mask))
    image.putalpha(remove_islands(alpha.filter(ImageFilter.MinFilter(3))))
    if image.getchannel("A").getbbox() is None:
        raise ValueError("Source has no foreground after alpha cleanup")
    return image


def normalize(image, asset):
    body = image.crop(image.getchannel("A").getbbox())
    width, height = asset.size
    pad = max(4, round(min(width, height) * asset.padding))
    px, py = asset.pivot
    # Ground assets are anchored at the bottom; portrait/UI assets at center.
    ax, ay = .5, 1 if asset.category in ("buildings","flowers") else .5
    limits = [(width - 2 * pad) / body.width, (height - 2 * pad) / body.height]
    for available, proportion, extent in ((px * width - pad, ax, body.width),
                                          ((1 - px) * width - pad, 1 - ax, body.width),
                                          (py * height - pad, ay, body.height),
                                          ((1 - py) * height - pad, 1 - ay, body.height)):
        if proportion:
            limits.append(available / (proportion * extent))
    scale = min(limits)
    if scale <= 0:
        raise ValueError(f"Pivot leaves no drawable area: {asset.id}")
    body = body.resize((max(1, round(body.width * scale)), max(1, round(body.height * scale))), Image.Resampling.LANCZOS)
    x, y = round(px * width - ax * body.width), round(py * height - ay * body.height)
    if x < 2 or y < 2 or x + body.width > width - 2 or y + body.height > height - 2:
        raise ValueError(f"Pivot clips foreground/outline: {asset.id}")
    canvas = Image.new("RGBA", asset.size)
    canvas.alpha_composite(body, (x, y))
    return canvas


def calibrate(image, palette):
    hue, saturation, value = image.convert("RGB").convert("HSV").split()

    def compress(channel, limit):
        maximum = int(limit * 255)
        knee = maximum * .8
        return channel.point([min(maximum, round(n if n <= knee else knee + (maximum - knee) *
                             (1 - math.exp(-(n - knee) / max(1, maximum - knee))))) for n in range(256)])

    result = Image.merge("HSV", (hue, compress(saturation, palette["max_saturation"]), compress(value, palette["max_value"]))).convert("RGB").convert("RGBA")
    # HSV -> RGB rounding can otherwise exceed the saturation cap in dark ink.
    red, green, blue, _ = result.split()
    maximum = ImageChops.lighter(ImageChops.lighter(red, green), blue)
    floor = maximum.point([math.ceil(n * (1 - palette["max_saturation"])) for n in range(256)])
    result = Image.merge("RGBA", (ImageChops.lighter(red, floor), ImageChops.lighter(green, floor),
                                  ImageChops.lighter(blue, floor), image.getchannel("A")))
    return result


def outline(image):
    alpha = image.getchannel("A")
    border = ImageChops.subtract(alpha.filter(ImageFilter.MaxFilter(5)), alpha)
    ink = Image.new("RGBA", image.size, INK)
    ink.putalpha(border)
    ink.alpha_composite(image)
    return ink


SKINS = {
    "card": ("#FAEED6", "#AE946A"), "inset": ("#E7D4AF", "#AA885D"),
    "btnp": ("#335848", "#1F382A"), "btns": ("#F2D9A6", "#926F41"),
    "btna": ("#F7D38B", "#80431D"), "btnd": ("#25332E", "#17211D"),
    "btng": ("#B85038", "#7B3122"), "strip": ("#F2E6CD", "#3A3124"),
    "specimen": ("#DDD6B8", "#AC9A71"),
}
BUILDING_ICONS = dict(vein="vein", bed="bed_basic", spa="spa", feeder="feeder", furnace="furnace",
                      nursery="nursery", terminal="terminal_lv1", workpost="worksign", archive="archive",
                      bed_upgraded="bed_upgraded")
FUNCTIONS = """sphere ancient sphere_full ancient_full gear heart brain paw star alert arrow book workshop
storage supply cargo egg honey fire ice ration toolkit spiritfeed plant harvest gather haul water tend apiary
mine chop kindle smelt cool extinguish guard lock unlock search compare work_gear travel_gear shadow_medal
copper_bell lumber camp forest""".split()


def skin(key, fill, edge):
    # Draw once across all seams. A seeded, low-contrast grain keeps rebuilds reproducible.
    tile = Image.new("RGBA", (96, 96))
    pen = ImageDraw.Draw(tile)
    radius = 21 if key.startswith("btn") else 25
    pen.rounded_rectangle((0, 0, 95, 95), radius, fill=edge)
    bevel = 6 if key.startswith("btn") else 3
    rim = 6 if key == "btna" else 3
    if key == "btna":
        pen.rounded_rectangle((3,3,92,92),radius-3,fill="#D7943F")
    pen.rounded_rectangle((rim, rim, 95-rim, 95-bevel), radius-rim, fill=fill)
    if key == "btna":
        pen.rounded_rectangle((7,7,88,88),radius-7,outline="#FFE9B2",width=2)
        for cx in (12,83):
            for cy in (12,83):
                pen.ellipse((cx-3,cy-3,cx+3,cy+3), "#945B26")
                pen.ellipse((cx-2,cy-2,cx,cy), "#FFF3BC")
    grain = Image.new("RGBA", tile.size)
    pen = ImageDraw.Draw(grain)
    seed = random.Random(key)
    for _ in range(800):
        x, y = seed.randrange(96), seed.randrange(96)
        length = seed.randrange(2, 15) if key == "btnd" else seed.randrange(3)
        pen.line((x, y, x+length, y), fill=seed.choice(((255, 244, 207, 11), (56, 33, 14, 9))))
    pen.line((radius, rim+1, 95-radius, rim+1), fill=(30, 18, 5, 36) if key == "inset" else (255, 245, 217, 68))
    grain.putalpha(ImageChops.multiply(grain.getchannel("A"), tile.getchannel("A")))
    tile.alpha_composite(grain)
    if tile.getbbox() != (0, 0, 96, 96):
        raise ValueError(f"Skin margin: {key}")
    return tile


def icon(source, size=128, pad=4):
    body = ImageOps.contain(source.crop(source.getbbox()), (size-2*pad,) * 2, Image.Resampling.LANCZOS)
    tile = Image.new("RGBA", (size, size))
    tile.paste(body, ((size-body.width)//2, (size-body.height)//2))
    return tile


def seal(art, color, medal=False, *, ink_inset=0):
    tile = Image.new("RGBA", (128, 128))
    pen = ImageDraw.Draw(tile)
    if medal:
        for x in (26, 67):
            pen.polygon(((x, 68), (x+35, 68), (x+34, 126), (x+17, 114), (x, 126)),
                        fill=color, outline=INK, width=4)
    y = 52 if medal else 64
    radius = y-2
    for inset, fill in ((0, INK), (4, color), (12, INK), (15, "#F3E7CE")):
        r = radius-inset
        pen.ellipse((64-r, y-r, 64+r, y+r), fill=fill)
    for angle in range(5, 360, 15):
        pen.arc((68-radius, 6, 60+radius, 2*y-6), angle, angle+6, fill="#E0D4B2", width=2)
    tile.alpha_composite(icon(art, 128, 64-radius+17+ink_inset), (0, y-64))
    return tile.resize((64, 64), Image.Resampling.LANCZOS)


def interface(images):
    ui = {}
    for key in ("forest", "plain", "rock", "marsh", "ice", "rift", "lv1", "lv2", "lv3", "lv4", "lv5",
                "book", "arrow", "seal", "crest", "slot", "pedestal"):
        with Image.open(ROOT / "mock/art" / ("journal_" + key + ".webp")) as source:
            ui["journal_" + key] = source.convert("RGBA")
    for key, size in (("camp_settlement", (512, 128)), ("camp_sign", (256, 64))):
        with Image.open(ROOT / "mock/art" / (key + ".webp")) as source:
            ui[key] = source.convert("RGBA").resize(size, Image.Resampling.LANCZOS)
    with Image.open(ROOT / "mock/art/journal_knot.webp") as clasp:
        ui["journal_knot"] = icon(clasp.convert("RGBA"), 64, 1)
    for key in FUNCTIONS:
        path = ROOT / "mock/art" / (key + ".webp")
        if path.is_file():
            with Image.open(path) as source:
                ui[key] = icon(source.convert("RGBA"))
        else:
            ui[key] = icon(images["gear_bell" if key == "copper_bell" else "prop_pigking_crate"])
    for key, target in BUILDING_ICONS.items():
        ui[key] = icon(images["bldg_" + target], 256)
    for key, target in dict(bell="copper_bell", bell_urgent="alert", bell_muted="lock", nest="nursery",
                            fish="water", cook="kindle", attack="fire", support="heart", control="ice").items():
        ui[key] = ui[target]
    for key, target in zip(DISTRICTS, ("lumber", "feeder", None, "spa", "workpost", "furnace")):
        ui["district_" + key] = ui[target] if target else icon(images["pet_bee_base"], 256)
    for key, colors in SKINS.items():
        tile = skin(key, *colors)
        for y in range(3):
            for x in range(3):
                ui[f"{key}_{y+1}{x+1}"] = tile.crop((32*x, 32*y, 32*x+32, 32*y+32))
        aliases = {"card": ("frame", "panel", "leather"),
                   "btns": ("banner", "button"), "strip": ("bubble", "log_strip")}
        for alias in aliases.get(key, ()):
            ui[alias] = tile.resize((256, 128), Image.Resampling.LANCZOS)
    for material, border in (("iron", "#68675A"), ("brass", "#A17939"), ("leather", "#865939")):
        slot = skin("inset", "#D6C19B", border)
        ui["slot_" + material] = slot.resize((68, 68), Image.Resampling.LANCZOS)
    ui["hitbox"] = Image.new("RGBA", (32, 32), (255, 255, 255, 1))
    return ui


def silk_glyph():
    art = Image.new("RGBA", (128, 128))
    pen = ImageDraw.Draw(art)
    def point(i, radius):
        a = (i - 2) * math.pi / 4
        return (64 + radius * math.cos(a), 64 + radius * math.sin(a))
    threads = [[point(i, 57), point(i + 4, 57)] for i in range(4)]
    for radius in (24, 47):
        threads.append([point(i / 2, radius * (.82 if i % 2 else 1)) for i in range(17)])
    for color, width in (("#403936", 11), ("#fffae7", 6)):
        for line in threads:
            pen.line(line, fill=color, width=width, joint="curve")
    return art


def skill_seals():
    return {"skill_" + key: seal(art, "#A47870", ink_inset=inset)
            for key, art, inset in skill_glyphs.drawings()}


def _shared_block(data, offset, block, bounds):
    """A BC3 block shared with another icon must retain its two palettes.
    Only change the selectors of pixels strictly belonging to the new seal.
    """
    left, top, right, bottom = bounds
    a, b, packed, c0, c1, colour_bits = unpack_from("<BB6sHHI", data, offset)
    alpha_bits = int.from_bytes(packed, "little")
    alphas, colours = dxt5._alphas(a, b), dxt5._colors(c0, c1)
    for y in range(top, bottom):
        for x in range(left, right):
            r, g, blue, alpha = block.getpixel((x,y))
            ai = min(range(8), key=lambda i: abs(alphas[i]-alpha))
            ci = min(range(4), key=lambda i: (colours[i][0]-r)**2 + (colours[i][1]-g)**2
                     + (colours[i][2]-blue)**2)
            n = y*4+x
            alpha_bits = (alpha_bits & ~(7 << (3*n))) | (ai << (3*n))
            colour_bits = (colour_bits & ~(3 << (2*n))) | (ci << (2*n))
    pack_into("<6s", data, offset+2, alpha_bits.to_bytes(6, "little"))
    pack_into("<I", data, offset+12, colour_bits)


def _skill_atlas(path, tiles):
    """Re-use the installed atlas layout and keep all unrelated BC3 texels."""
    data = bytearray(path.read_bytes())
    levels = dxt5.validate_ktex(data, path.name)
    width, height, _ = levels[0]
    entries = {e.get("name"): e for e in ElementTree.parse(path.with_suffix(".xml")).iter("Element")}
    sheet = Image.new("RGBa", (width, height))
    boxes = {}
    for name, tile in tiles.items():
        e = entries[name + ".tex"]
        # Undo build_world.atlas's half-texel inset, in KTEX bottom-up order.
        x = round(float(e.get("u1"))*width-.5)
        y = round(float(e.get("v1"))*height-.5)
        r = round(float(e.get("u2"))*width+.5)
        b = round(float(e.get("v2"))*height+.5)
        if (r-x,b-y) != tile.size or not (0 <= x < r <= width and 0 <= y < b <= height):
            raise ValueError(f"{name}: unexpected icon bounds in {path}")
        sheet.paste(tile.convert("RGBa").transpose(Image.Transpose.FLIP_TOP_BOTTOM), (x,y))
        boxes[name] = x,y,r,b

    for w,h,start in levels:
        sx, sy = width//w, height//h
        if sx > 64 or sy > 64:
            break  # no longer any pixels exclusive to a single seal
        if (w,h) != sheet.size:
            sheet = sheet.resize((w,h), Image.Resampling.BOX)
        for x,y,r,b in boxes.values():
            left, top = (x+sx-1)//sx, (y+sy-1)//sy
            right, bottom = r//sx, b//sy
            if right <= left or bottom <= top:
                continue
            for v in range(top//4*4, bottom, 4):
                for u in range(left//4*4, right, 4):
                    offset = start + (v//4*((w+3)//4)+u//4)*16
                    block = sheet.crop((u,v,u+4,v+4))
                    if left <= u and top <= v and u+4 <= right and v+4 <= bottom:
                        data[offset:offset+16] = dxt5._encode_level(block)
                    else:
                        _shared_block(data, offset, block,
                                      (max(0,left-u), max(0,top-v), min(4,right-u), min(4,bottom-v)))
    return data, boxes


def pack_skill_seals(output, preview):
    icons = skill_seals()
    forge = output_path(output, "images/pc_forge.tex")
    items = output_path(output, "images/inventoryimages/pc_items.tex")
    books = {"pc_skillbook_" + key[6:]: tile for key,tile in icons.items() if key != "skill_instinct_strike"}
    forge_data, boxes = _skill_atlas(forge, {"pc_" + key: tile for key,tile in icons.items()})
    items_data, _ = _skill_atlas(items, books)
    if preview:
        sheet = dxt5.decode_ktex(forge_data)
        skill_glyphs.preview({name.removeprefix("pc_skill_"):
                              sheet.crop((x,sheet.height-b,r,sheet.height-y)).convert("RGBA")
                              for name,(x,y,r,b) in boxes.items()}, preview)
    forge.write_bytes(forge_data)
    items.write_bytes(items_data)
    print(f"Packed {len(icons)} skill seals and {len(books)} book icons into existing atlas slots.")


def derive(images):
    derived = interface(images)
    derived["hold"] = seal(derived["workpost"], "#BD8A36")
    bosses = sorted(key for key in images if key.startswith("boss_"))
    if len(bosses) != 16:
        raise ValueError("The approved pack must contain sixteen Boss portraits")
    for index, key in enumerate(bosses):
        image = images[key]
        silhouette = Image.new("RGBA", image.size, "#1B1E1D")
        silhouette.putalpha(image.getchannel("A"))
        hatch = Image.new("RGBA", image.size)
        pen = ImageDraw.Draw(hatch)
        for y in range(0, image.height, 9):
            pen.line((0, y, image.width, y - 35), fill=(77, 74, 63, 35), width=1)
        hatch.putalpha(ImageChops.multiply(hatch.getchannel("A"), silhouette.getchannel("A")))
        silhouette.alpha_composite(hatch)
        derived[key + "_silhouette"] = silhouette
        cleared = image.copy()
        pen = ImageDraw.Draw(cleared)
        x, y, radius = image.width - 36, 36, 26
        pen.ellipse((x - radius, y - radius, x + radius, y + radius), outline="#95594F", width=4)
        pen.line(((x - 14, y), (x - 4, y + 11), (x + 16, y - 13)), fill="#95594F", width=5)
        derived[key + "_cleared"] = cleared
        derived["medal_" + key[5:]] = seal(image, ("#9C8059", "#9DA19B", "#766484", "#94B4BC")[index // 4], True)
    for (key, color), glyph in zip(ATTRIBUTES.items(), "fire ice star plant mine shadow_medal ancient sphere".split()):
        derived["attribute_" + key] = seal(derived[glyph], color)
    for key, color in zip(("white", "blue", "purple", "gold"), ("#AEA48D", "#728F9E", "#8D7D9D", "#B4A06C")):
        derived["quality_" + key] = seal(derived["star"], color)
    traits = """chop paw haul ration gather guard honey star kindle brain gear ice fire plant storage
                work_gear heart guard ancient shadow_medal""".split()
    skills = """bell chop plant mine search haul arrow cargo gather kindle ration extinguish honey book
                paw shadow_medal fire kindle ice cool alert star gear guard plant work_gear lock honey heart
                travel_gear shadow_medal mine sphere sphere_full ancient ice paw ancient_full""".split()
    for index, key in enumerate(TRAITS):
        derived["trait_" + key] = seal(derived[traits[index]], ("#728F9E", "#8D7D9D", "#BD8A36")[index//7])
    for index, key in enumerate(SKILLS):
        color = "#A38D67" if index < 14 else "#A47870" if index not in (24, 28, 30, 37) else "#73968F"
        derived["skill_" + key] = seal(derived[skills[index]], color)
    for skill, flower in (("flower_sow","daisy"), ("flower_maintain","sunflower"),
                          ("flower_design","rose"), ("pollen_mist","dandelion"),
                          ("fragrant_company","lavender"), ("farm_care","tulip")):
        derived["skill_" + skill] = seal(images["flower_" + flower], "#6E8260")
    derived.update(skill_seals())
    derived["skill_web_ambush"] = seal(silk_glyph(), "#667E80")
    derived["skill_echo_strike"] = seal(images["pet_cave_bat"], "#73968F")
    panel = images["ui_parchment_panel"]
    paper = panel.crop(panel.getchannel("A").getbbox())
    cuts_x, cuts_y = (0, 40, paper.width - 40, paper.width), (0, 40, paper.height - 40, paper.height)
    for row in range(3):
        for col in range(3):
            derived[f"paper_{row + 1}{col + 1}"] = paper.crop(
                (cuts_x[col], cuts_y[row], cuts_x[col + 1], cuts_y[row + 1])).resize((64, 64), Image.Resampling.LANCZOS)
    derived["combat_wheel"] = images["ui_radial_ring"].resize((256, 256), Image.Resampling.LANCZOS)
    return derived


def validate_canvas(images):
    for key, image in images.items():
        # InvSlot uses the atlas region's native size. Only the packed texture needs POT dimensions.
        if key in ("slot_iron", "slot_brass", "slot_leather"):
            if image.size != (68, 68):
                raise ValueError(f"Invalid inventory slot dimensions: {key}")
        elif not all(power_of_two(n) for n in image.size):
            raise ValueError(f"Non-power-of-two derived canvas: {key}")
        if image.mode != "RGBA" or image.getchannel("A").getbbox() is None:
            raise ValueError(f"Empty or invalid image: {key}")


def publish(stage, output):
    for path in sorted(stage.rglob("*")):
        if path.is_file():
            destination = output_path(output, path.relative_to(stage))
            if (destination.parent.resolve() == ROOT / "anim" and path.suffix == ".zip"
                    and (path.stem.startswith("pc_buddy_") or path.stem in build_world.HANDDRAWN_PACKS)):
                # These are inputs, not products. Never replace them with a stale stage copy.
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=destination.parent) as pending_dir:
                pending = Path(pending_dir) / destination.name
                shutil.copyfile(path, pending)
                pending.replace(destination)
    # A complete checkout also contains separate skin, signature and FX packs.
    if output.resolve() == ROOT:
        from build_sig_anims import validate_assets
        validate_assets(output.resolve())
    else:
        dxt5.validate_assets(output)


def run(args):
    if getattr(args, "skill_glyphs_only", False):
        if args.check_only or args.webp_dir:
            raise ValueError("Use --skill-preview with --skill-glyphs-only, not --check-only or --webp-dir")
        return pack_skill_seals(args.output, args.skill_preview)
    if getattr(args, "skill_preview", None):
        raise ValueError("--skill-preview requires --skill-glyphs-only")
    raw = args.art_raw or raw_directory()
    assets = load_assets(raw)
    style = json.loads((ROOT / "tools/art/style-bible.json").read_text(encoding="utf-8"))
    palette = style["palette_rules"]
    if palette["max_saturation"] > .48 or palette["max_value"] > .86 or palette["ink_outline"].upper() != INK:
        raise ValueError("Style Bible violates the approved woodcut color limits")
    images, pivots = {}, {}
    for key, asset in assets.items():
        try:
            with Image.open(asset.path) as source:
                if source.format != "PNG" or max(source.size) > 8192:
                    raise ValueError("Expected PNG <= 8192 pixels per side")
                source.load()
                image = clean_alpha(source.convert("RGBA"))
            images[key] = outline(calibrate(normalize(image, asset), palette))
            if asset.category == "flowers":
                bounds = images[key].getchannel("A").getbbox()
                if not bounds or bounds[3] - bounds[1] < asset.size[1] * .45:
                    raise ValueError("Flower would be too small to see in the world")
            pivots[key] = asset.pivot
        except (OSError, ValueError) as error:
            raise ValueError(f"{key}: {error}") from error
    derived = derive(images)
    images.update(derived)
    validate_canvas(images)
    # Check-only exercises encoders in a disposable staging directory, then deletes
    # it. It never changes the destination or produces preview/binary stdout.
    with tempfile.TemporaryDirectory(prefix="palcraft-art-") as temporary:
        stage = Path(temporary) / "assets"
        stage.mkdir()
        portraits = {"pc_" + k: im.resize((256, 256), Image.Resampling.LANCZOS) for k, im in images.items() if k.startswith("pet_")}
        bosses = {"pc_" + k: im.resize((256, 256), Image.Resampling.LANCZOS) for k, im in images.items() if k.startswith("boss_")}
        ui = {"pc_" + k: im for k, im in derived.items() if not k.startswith("boss_")}
        for key, image in images.items():
            if key.startswith(("gear_", "ui_", "sphere_")):
                side = 256 if key == "ui_radial_ring" else 64
                ui["pc_" + key] = image.resize((side, side), Image.Resampling.LANCZOS)
        ui["pc_prop_pigking_crate"] = icon(images["prop_pigking_crate"], 256)
        if len(portraits) != 98:
            raise ValueError("Expected 27 bases, 44 forms and 27 shiny portraits")
        atlas(portraits, stage / "images/ui/pc_portraits", 2048)
        atlas(bosses, stage / "images/ui/pc_bosses", 2048)
        atlas(ui, stage / "images/pc_forge", 2048)
        build_sphere_icons.build(images, stage)
        build_sphere_icons.validate(stage)
        build_pets.build(images, companion_banks(assets), stage)
        build_world.build(stage)
        build_flowers.build(images, pivots, stage)
        dxt5.validate_assets(stage)
        if not args.check_only:
            publish(stage, args.output)
            if args.webp_dir:
                args.webp_dir.mkdir(parents=True, exist_ok=True)
                for key, image in images.items():
                    image.save(output_path(args.webp_dir, key + ".webp"), "WEBP", quality=85, method=6)
    print(f"{'Validated' if args.check_only else 'Packed'} {len(assets)} approved sources, "
          f"{len(images) - len(assets)} derived assets; 27 bases, 44 forms, 27 shinies, "
          "12 buildings, 6 spheres, 15 gear/crate, 7 supplies, 4 props, 16 Boss cards, 3 UI. "
          f"18 flowers. Verified DXT5 mip chains for 4 atlases and {dxt5.ANIMATION_COUNT} animations.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art-raw", type=Path, help="Approved PNG root; resolves main checkout for a worktree")
    parser.add_argument("--output", type=Path, default=ROOT, help="DST output root")
    parser.add_argument("--webp-dir", type=Path, help="Optional preview export directory")
    parser.add_argument("--check-only", action="store_true", help="Validate without changing output assets")
    parser.add_argument("--skill-glyphs-only", action="store_true",
                        help="Only replace the eight authored skill seals and their existing book icons")
    parser.add_argument("--skill-preview", type=Path, help="Small WEBP of the packed skill seals")
    args = parser.parse_args()
    try:
        run(args)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Art pipeline: {error}\n")


if __name__ == "__main__":
    main()
