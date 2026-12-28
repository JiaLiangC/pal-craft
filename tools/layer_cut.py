"""Read-only pixel ownership shared by the art director and Build compiler."""
from hashlib import sha256
from io import BytesIO
import json
import re

from PIL import Image, ImageDraw


def partition(parts, size, folder):
    if not 2 <= len(parts) <= 24 or set(parts[0]) != {"name"}:
        raise ValueError("Supply a remainder layer first and 1-23 named cutouts")
    names = [p["name"] for p in parts]
    if len(set(names)) != len(names) or not all(re.fullmatch("[a-z][a-z0-9_]*", n) for n in names):
        raise ValueError("Use unique lowercase identifiers")
    owner = Image.new("L", size)
    for i, p in enumerate(parts[1:], 1):
        if set(p) == {"name", "polygon"}:
            pts = [tuple(point) for point in p["polygon"]]
            if len(pts) < 3 or any(not (0 <= x < size[0] and 0 <= y < size[1]) for x,y in pts):
                raise ValueError(f"Invalid contour for {names[i]}")
            ImageDraw.Draw(owner).polygon(pts, fill=i)
        elif set(p) == {"name", "mask"}:
            with Image.open(folder / p["mask"]) as mask:
                if mask.size != size or mask.mode not in ("1", "L"):
                    raise ValueError("Expected a grayscale mask at source resolution")
                owner.paste(i, (0, 0, *size), mask.convert("L").point(lambda x: 255 if x >= 128 else 0))
        else:
            raise ValueError(f"{names[i]} needs one mask or polygon")
    return owner


def separate(source, parts, folder):
    owner = partition(parts, source.size, folder)
    layers = {}
    for i, item in enumerate(parts):
        mask = owner.point([255 if v == i else 0 for v in range(256)])
        layer = Image.new("RGBA", source.size)
        layer.paste(source, (0, 0), mask)
        if not layer.getchannel("A").getbbox():
            raise ValueError(f"Empty layer: {item['name']}")
        layers[item["name"]] = layer
    return layers


def cut_source(path, part_list, grid, cell):
    recipe = json.loads(part_list.read_text(encoding="utf8"))
    raw = path.read_bytes()
    digest = sha256(raw).hexdigest()
    cols, rows = grid
    for key, actual in (("source_sha256", digest), ("grid", list(grid)), ("cell", cell)):
        if key in recipe and recipe[key] != actual:
            raise ValueError(f"Wrong source or pose for {part_list.name}: {key}")
    with Image.open(BytesIO(raw)) as art:
        if art.mode != "RGBA" or min(cols, rows) < 1 or art.width % cols or art.height % rows:
            raise ValueError("Expected an RGBA source with an exact grid")
        if not 0 <= cell < cols * rows:
            raise ValueError("Cell is zero-based and must be inside the sheet")
        w, h = art.width // cols, art.height // rows
        origin = cell % cols * w, cell // cols * h
        x, y = origin
        source = art.crop((x, y, x+w, y+h))
    return source, separate(source, recipe["parts"], part_list.parent), origin, digest
