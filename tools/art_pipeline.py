"""Normalize the 94 approved woodcut PNGs and build reproducible DST assets.

Usage: python3 tools/art_pipeline.py [--art-raw DIR] [--output DIR]
       python3 tools/art_pipeline.py --check-only
Check-only validates inputs, derived canvases and encoders in disposable staging.
No artwork or binary payload is ever printed.
"""
import argparse
from collections import deque
from dataclasses import dataclass
import json
import math
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageDraw, ImageFilter
from build_world import ROOT, atlas, power_of_two
import build_world
import build_pets
import build_sphere_icons

MANIFESTS = ("mvp-0.8.json", "pack-0.9.json", "pack-0.10.json")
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


def load_assets(raw):
    overrides = {}
    metadata = raw / "art_manifest.json"
    if metadata.exists():
        document = json.loads(metadata.read_text(encoding="utf-8"))
        entries = document.get("items", document.get("assets", document)) if isinstance(document, dict) else document
        overrides = {a["id"]: a for a in entries} if isinstance(entries, list) else entries
        if not isinstance(overrides, dict):
            raise ValueError("art_manifest.json must contain keyed assets or an items list")
    assets, seen_paths = {}, set()
    for filename in MANIFESTS:
        document = json.loads((ROOT / "tools/art" / filename).read_text(encoding="utf-8"))
        for item in document["items"]:
            values = {**document.get("defaults", {}), **item, **overrides.get(item["id"], {})}
            key, relative = values["id"], Path(values["out"])
            path = (raw / relative).resolve()
            if relative.is_absolute() or not path.is_relative_to(raw.resolve()):
                raise ValueError(f"Asset escapes art-raw: {key}")
            if key in assets or relative in seen_paths:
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
            seen_paths.add(relative)
    if len(assets) != 94:
        raise ValueError(f"Expected 94 approved source assets, got {len(assets)}")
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
    ax, ay = .5, 1 if asset.category == "buildings" else .5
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


def badge(index, color, size=64, kind="symbol"):
    tile = Image.new("RGBA", (size, size))
    pen = ImageDraw.Draw(tile)
    pen.polygon(((5, 12), (32, 4), (58, 12), (55, 48), (32, 60), (8, 48)), fill=color, outline=INK, width=3)
    if kind == "medal":
        pen.polygon(((12, 36), (9, 63), (23, 56), (31, 63), (36, 35)), fill="#B9945A", outline=INK, width=2)
    # Rotated tool/element strokes provide a stable, distinct woodcut sigil.
    for i in range(3 + index % 4):
        angle = (i / (3 + index % 4) + index / 17) * math.tau
        x, y = 32 + math.cos(angle) * 19, 31 + math.sin(angle) * 19
        pen.line(((32, 31), (x, y)), fill=INK, width=3)
    pen.ellipse((25, 24, 39, 38), fill="#DCC6A0", outline=INK, width=2)
    return tile


def derive(images):
    derived = {}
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
        derived["medal_" + key[5:]] = badge(index, ("#9C8059", "#9DA19B", "#766484", "#94B4BC")[index // 4], kind="medal")
    for index, (key, color) in enumerate(ATTRIBUTES.items()):
        derived["attribute_" + key] = badge(index, color)
    for index, key in enumerate(("white", "blue", "purple", "gold")):
        derived["quality_" + key] = badge(index, ("#AEA48D", "#728F9E", "#8D7D9D", "#B4A06C")[index])
    for index, key in enumerate(TRAITS):
        derived["trait_" + key] = badge(index, "#A5A087")
    for index, key in enumerate(SKILLS):
        derived["skill_" + key] = badge(index, "#A38D67" if index < 14 else "#A47870" if index not in (24, 28, 30, 37) else "#73968F")
    for index, key in enumerate(DISTRICTS):
        derived["district_" + key] = badge(index, "#769477")
    panel = images["ui_parchment_panel"]
    paper = panel.crop(panel.getchannel("A").getbbox())
    cuts_x, cuts_y = (0, 40, paper.width - 40, paper.width), (0, 40, paper.height - 40, paper.height)
    for row in range(3):
        for col in range(3):
            derived[f"paper_{row + 1}{col + 1}"] = paper.crop(
                (cuts_x[col], cuts_y[row], cuts_x[col + 1], cuts_y[row + 1])).resize((64, 64), Image.Resampling.LANCZOS)
    for key in ("frame", "panel", "leather", "banner", "button", "slot_iron", "slot_brass", "slot_leather", "bubble", "log_strip", "furnace", "nest"):
        derived[key] = panel.resize((512, 256) if key in ("frame", "panel", "leather") else (128, 64), Image.Resampling.LANCZOS)
    derived["combat_wheel"] = images["ui_radial_ring"]
    for index, key in enumerate("sphere ancient sphere_full ancient_full gear heart brain paw star alert arrow book terminal bed spa workpost vein workshop feeder storage supply nursery cargo egg honey fire ice ration toolkit spiritfeed plant harvest gather haul water tend apiary mine chop kindle smelt cool extinguish guard fish cook attack control support lock unlock search compare bell bell_urgent bell_muted work_gear travel_gear shadow_medal copper_bell".split()):
        derived[key] = badge(index, "#A39372")
    return derived


def validate_canvas(images):
    for key, image in images.items():
        if not all(power_of_two(n) for n in image.size):
            raise ValueError(f"Non-power-of-two derived canvas: {key}")
        if image.mode != "RGBA" or image.getchannel("A").getbbox() is None:
            raise ValueError(f"Empty or invalid image: {key}")


def run(args):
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
            pivots[key] = asset.pivot
        except (OSError, ValueError) as error:
            raise ValueError(f"{key}: {error}") from error
    images.update({key: calibrate(im, palette) for key, im in derive(images).items()})
    validate_canvas(images)
    # Check-only exercises encoders in a disposable staging directory, then deletes
    # it. It never changes the destination or produces preview/binary stdout.
    with tempfile.TemporaryDirectory(prefix="palcraft-art-") as temporary:
        stage = Path(temporary)
        portraits = {"pc_" + k: im.resize((256, 256), Image.Resampling.LANCZOS) for k, im in images.items() if k.startswith("pet_")}
        bosses = {"pc_" + k: im.resize((256, 256), Image.Resampling.LANCZOS) for k, im in images.items() if k.startswith("boss_")}
        ui = {"pc_" + k: im.resize((256, 256) if k in ("ui_radial_ring", "combat_wheel") else (512, 256) if k == "frame" else (256, 128) if k in ("panel", "leather") else (64, 64), Image.Resampling.LANCZOS)
              for k, im in images.items() if not k.startswith(("pet_", "boss_", "bldg_", "prop_"))}
        atlas(portraits, stage / "images/ui/pc_portraits", 2048)
        atlas(bosses, stage / "images/ui/pc_bosses", 2048)
        atlas(ui, stage / "images/pc_forge", 2048)
        atlas(ui, stage / "images/ui/pc_ui_atlas", 2048)
        build_sphere_icons.build(images, stage)
        build_sphere_icons.validate(stage)
        build_pets.build(images, pivots, stage)
        build_world.build(images, pivots, stage)
        if not args.check_only:
            for path in sorted(stage.rglob("*")):
                if path.is_file():
                    destination = args.output / path.relative_to(stage)
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    pending = destination.with_suffix(destination.suffix + ".tmp")
                    shutil.copyfile(path, pending)
                    pending.replace(destination)
            if args.webp_dir:
                args.webp_dir.mkdir(parents=True, exist_ok=True)
                for key, image in images.items():
                    image.save(args.webp_dir / (key + ".webp"), "WEBP", quality=85, method=6)
    print(f"{'Validated' if args.check_only else 'Packed'} {len(assets)} approved sources, {len(images) - len(assets)} derived assets; 27 species, 6 spheres, 14 gear, 16 Boss cards.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art-raw", type=Path, help="Approved PNG root; resolves main checkout for a worktree")
    parser.add_argument("--output", type=Path, default=ROOT, help="DST output root")
    parser.add_argument("--webp-dir", type=Path, help="Optional preview export directory")
    parser.add_argument("--check-only", action="store_true", help="Validate without changing output assets")
    args = parser.parse_args()
    try:
        run(args)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Art pipeline: {error}\n")


if __name__ == "__main__":
    main()
