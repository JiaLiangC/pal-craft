"""Compile pixel-centred companion sprites and affine tracks to BILD 6 / ANIM 4."""
from hashlib import sha256
from math import ceil, floor, inf
from pathlib import Path
from struct import pack
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image

if "." in __package__:
    from ..build_world import ident, string, symbols
    from ..dxt5 import encode_ktex
else:
    from build_world import ident, string, symbols
    from dxt5 import encode_ktex


MAX_ELEMENTS = 32
MAX_SIDE = 8192
PAD = 2
QUAD = ((0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1))


def _key(value):
    if not isinstance(value, str) or not value or "\0" in value:
        raise ValueError(f"Invalid animation identifier: {value!r}")
    return ident(value)


def _names(names):
    ordered = sorted(set(names), key=_key)
    for a, b in zip(ordered, ordered[1:]):
        if ident(a) == ident(b):
            raise ValueError(f"Ambiguous symbol hash: {a!r} and {b!r}")
    return ordered


def _number(value):
    return type(value) in (float, int) and -3.4e38 < value < 3.4e38


def _sequence(value):
    return isinstance(value, (list, tuple))


def _maxrects(sizes, width, height, order):
    """MaxRects best short side fit, without rotation. Free rectangles may overlap."""
    free = [(0, 0, width, height)]
    slots = {}
    for i in order:
        w, h = sizes[i]
        fits = ((r-l-w, b-t-h, t, l) for l, t, r, b in free if r-l >= w and b-t >= h)
        best = min(((min(dw, dh), max(dw, dh), t, l) for dw, dh, t, l in fits), default=None)
        if best is None:
            return None
        _, _, y, x = best
        slots[i] = x + PAD, y + PAD
        right, bottom = x + w, y + h
        pieces = set()
        for l, t, r, b in free:
            if r <= x or l >= right or b <= y or t >= bottom:
                pieces.add((l, t, r, b))
                continue
            if l < x:
                pieces.add((l, t, x, b))
            if r > right:
                pieces.add((right, t, r, b))
            if t < y:
                pieces.add((l, t, r, y))
            if b > bottom:
                pieces.add((l, bottom, r, b))
        # Containing rectangles must precede contained ones.
        free = []
        for l, t, r, b in sorted(pieces, key=lambda p: (p[0], p[1], -p[2], -p[3])):
            if not any(x1 <= l and y1 <= t and x2 >= r and y2 >= b for x1, y1, x2, y2 in free):
                free.append((l, t, r, b))
    return slots


def _layout(dimensions, budget):
    # Each allocation occupies whole BC3 blocks; unrelated colours never share a block.
    sizes = [tuple((n + PAD * 2 + 3) & ~3 for n in size) for size in dimensions]
    occupied = sum(w*h for w, h in sizes)
    sides = [1 << i for i in range(MAX_SIDE.bit_length())]
    min_w, min_h = map(max, zip(*sizes))
    candidates = [(w*h, max(w, h), w, h) for w in sides for h in sides
                  if w >= min_w and h >= min_h and occupied <= w*h <= budget]
    area = sorted(range(len(sizes)), key=lambda i: sizes[i][0]*sizes[i][1], reverse=True)
    longest = sorted(area, key=lambda i: max(sizes[i]), reverse=True)
    for _, _, width, height in sorted(candidates):
        slots = _maxrects(sizes, width, height, longest)
        if not slots and area != longest:
            slots = _maxrects(sizes, width, height, area)
        if not slots:
            continue
        return (width, height), slots, occupied
    return None


def _fit(sprites, scale, budget):
    """Pack dimensions first. Resample only the final mip-0 images, exactly once."""
    if budget is not None and (type(budget) is not int or budget < 1):
        raise ValueError("Expected a positive atlas pixel budget")
    for step in range(1 if budget is None else 23):
        ratio = scale * (1 - step/32)
        sizes = [tuple(max(1, round(n * ratio)) for n in im.size) for im in sprites]
        fit = _layout(sizes, MAX_SIDE**2 if budget is None else budget)
        if fit:
            shape, slots, occupied = fit
            sheet = Image.new("RGBA", shape)
            for i, (im, size) in enumerate(zip(sprites, sizes)):
                if size != im.size:
                    im = im.resize(size, Image.Resampling.LANCZOS)
                    if not im.getbbox():
                        raise ValueError(f"Texture scale erased sprite {i}")
                    sprites[i] = im
                sheet.paste(im, slots[i])
            return sheet, slots, occupied, ratio
    raise ValueError(f"Companion sprites do not fit atlas budget {budget}")


def _quads(sprite):
    """Trim large sparse silhouettes, e.g. diagonal tails, without adding layers."""
    w, h = sprite.size
    full = [(0, 0, w, h)]
    if w*h < 4096:
        return full
    alpha = sprite.getchannel("A")
    sideways = w > h
    if sideways:
        alpha = alpha.transpose(Image.Transpose.TRANSPOSE)
    span, length = alpha.size
    bands = []
    stride = max(16, (length + 7) // 8)
    for top in range(0, length, stride):
        bottom = min(top + stride, length)
        # Inspect across strip boundaries and retain two texels for filtering.
        row = alpha.crop((0, max(0, top-PAD), span, min(length, bottom+PAD))).getbbox()
        if row:
            left, right = max(0, row[0]-PAD), min(span, row[2]+PAD)
            bands.append((top, left, bottom, right) if sideways else (left, top, right, bottom))
    area = sum((r-l)*(b-t) for l, t, r, b in bands)
    return bands if 0 < area <= .75 * w*h else full


def _build(name, images, scale, budget=None):
    if not isinstance(images, dict) or not images or not _number(scale) or scale <= 0:
        raise ValueError("Need non-empty symbols and a positive finite texture_scale")
    names = _names(images)
    sprites, seen, entries = [], {}, {}
    for symbol in names:
        if not _sequence(images[symbol]) or not images[symbol]:
            raise ValueError(f"No images for symbol {symbol!r}")
        for index, im in enumerate(images[symbol]):
            if not isinstance(im, Image.Image) or im.mode != "RGBA" or not im.getbbox():
                raise ValueError(f"Expected a visible RGBA sprite at {symbol}[{index}]")
            size = tuple(max(1, round(n * scale)) for n in im.size)
            if max(size) + 2 * PAD > MAX_SIDE:
                raise ValueError(f"Oversize sprite at {symbol}[{index}]: {size}")
            key = im.size, sha256(im.tobytes()).digest()
            if key not in seen:
                seen[key] = len(sprites)
                sprites.append(im)
            entries[symbol, index] = seen[key]

    sheet, slots, occupied, scale = _fit(sprites, scale, budget)
    data = bytearray(pack("<4sIII", b"BILD", 6, len(names), len(entries)))
    data += string(name) + pack("<I", 1) + string("atlas-0.tex")
    vertices = bytearray()
    quads = [_quads(im) for im in sprites]
    for symbol in names:
        data += pack("<II", ident(symbol), len(images[symbol]))
        for index, im in enumerate(images[symbol]):
            sprite = entries[symbol, index]
            x, y = slots[sprite]
            w, h = sprites[sprite].size
            data += pack("<II4fII", index, 1, 0, 0, *im.size, len(vertices) // 24, 6*len(quads[sprite]))
            for l, t, r, b in quads[sprite]:
                for u, v in QUAD:
                    px, py = (r if u else l), (b if v else t)
                    vertices += pack("<6f", (px/w-.5) * im.width, (py/h-.5) * im.height, 0,
                                     (x + px) / sheet.width, 1 - (y + py) / sheet.height, 0)
    data += pack("<I", len(vertices) // 24) + vertices + symbols(names)
    stats = {"width": sheet.width, "height": sheet.height, "sprites": len(sprites),
             "vertices": len(vertices) // 24, "texture_scale": scale,
             "draw_pixels": sum((r-l)*(b-t) for mesh in quads for l, t, r, b in mesh),
             "sprite_pixels": sum(im.width * im.height for im in sprites),
             "padded_pixels": occupied, "free_pixels": sheet.width * sheet.height - occupied}
    return data, sheet, stats


def _animation(name, images, clips, *, snap_bounds=False):
    if not _sequence(clips) or not 1 <= len(clips) <= 1000:
        raise ValueError("Expected 1..1000 animation clips")
    bank = _key(name)
    refs = {name}
    masks = {}
    data = bytearray()
    nframes = nelements = peak = 0
    for i, track in enumerate(clips):
        if not _sequence(track) or len(track) != 4:
            raise ValueError(f"Clip {i}: expected (name, facing, fps, frames)")
        clip, facing, fps, frames = track
        key = _key(clip)
        if type(facing) is not int or not 1 <= facing <= 255 or masks.get(key, 0) & facing:
            raise ValueError(f"Invalid or overlapping facing mask for {clip}: {facing}")
        masks[key] = masks.get(key, 0) | facing
        if not _sequence(frames) or not frames or not _number(fps) or fps < 1e-38:
            raise ValueError(f"Clip {clip} needs frames and positive fps")
        data += string(clip) + pack("<BIfI", facing, bank, fps, len(frames))
        nframes += len(frames)
        for number, frame in enumerate(frames):
            count = len(frame) if _sequence(frame) else 0
            if not 1 <= count <= MAX_ELEMENTS:
                raise ValueError(f"{clip}[{number}]: expected 1..{MAX_ELEMENTS} elements, got {count}")
            peak = max(peak, count)
            nelements += count
            left = top = inf
            right = bottom = -inf
            elements = bytearray()
            for i, element in enumerate(frame):
                if not _sequence(element) or len(element) != 4:
                    raise ValueError(f"{clip}[{number}]: malformed element {i}")
                symbol, index, layer, matrix = element
                if (not isinstance(symbol, str) or symbol not in images or type(index) is not int
                        or not 0 <= index < len(images[symbol])):
                    raise ValueError(f"{clip}[{number}]: unknown sprite {symbol}[{index}]")
                if not _sequence(matrix) or len(matrix) != 6 or not all(map(_number, matrix)):
                    raise ValueError(f"{clip}[{number}]: invalid matrix for {symbol}")
                a, b, c, d, tx, ty = matrix
                w, h = images[symbol][index].size
                dx = (abs(a) * w + abs(c) * h) / 2
                dy = (abs(b) * w + abs(d) * h) / 2
                left, top = min(left, tx-dx), min(top, ty-dy)
                right, bottom = max(right, tx+dx), max(bottom, ty+dy)
                # Native front-to-back z range is [-5, 5), independent of layer IDs.
                elements += pack("<III7f", _key(symbol), index, _key(layer), *matrix, 10*i/count - 5)
                refs.update((symbol, layer))
            if snap_bounds:
                left, top = floor(left*8)/8, floor(top*8)/8
                right, bottom = ceil(right*8)/8, ceil(bottom*8)/8
            bounds = (left+right)/2, (top+bottom)/2, right-left, bottom-top
            if not all(map(_number, bounds)) or min(bounds[2:]) <= 0:
                raise ValueError(f"{clip}[{number}]: invalid bounds")
            data += pack("<4fII", *bounds, 0, count) + elements
    header = pack("<4s5I", b"ANIM", 4, nelements, nframes, 0, len(clips))
    return header + data + symbols(_names(refs)), nframes, nelements, peak


def encode(name, images, clips, output, *, texture_scale=1.0, atlas_pixels=None, snap_bounds=False,
           package="build+anim", bank=None):
    """Write a new bank. Texture resolution never changes sprite or motion coordinates.

    images maps symbols to cropped RGBA images. Each (name, facing, fps, frames)
    clip contains front-to-back (symbol, index, layer, (a,b,c,d,tx,ty)) elements:
    (x',y') = (a*x+c*y+tx, b*x+d*y+ty), with (0,0) at the crop centre.
    package selects build+anim (default), build_only, or anim_only. For anim_only,
    images may contain RGBA images or positive (width, height) tuples: only their
    dimensions are used, so incremental clips need no texture encoding. bank can
    inject clips into an existing bank without changing the package filename.
    """
    _key(name)
    if package not in ("build+anim", "build_only", "anim_only"):
        raise ValueError(f"Unknown package kind: {package!r}")
    if package == "build_only" and clips:
        raise ValueError("build_only must not silently discard animation clips")
    payload, stats = [], {}
    frames = elements = peak = 0
    if package != "anim_only":
        build, sheet, stats = _build(name, images, texture_scale, atlas_pixels)
        payload.extend((("build.bin", build), ("atlas-0.tex", encode_ktex(sheet))))
    else:
        if not isinstance(images, dict) or not images:
            raise ValueError("anim_only needs symbol dimensions")
        _names(images)
        dimensions = {}
        for symbol, sprites in images.items():
            if not _sequence(sprites) or not sprites:
                raise ValueError(f"No dimensions for {symbol!r}")
            dimensions[symbol] = []
            for sprite in sprites:
                size = sprite.size if isinstance(sprite, Image.Image) else sprite
                if (not _sequence(size) or len(size) != 2
                        or not all(type(n) is int and 0 < n <= MAX_SIDE for n in size)):
                    raise ValueError(f"Invalid sprite dimensions for {symbol!r}: {size!r}")
                # _animation only reads width/height; no pixel buffer is allocated.
                dimensions[symbol].append(_Dimensions(*size))
        images = dimensions
    if package != "build_only":
        anim, frames, elements, peak = _animation(bank or name, images, clips, snap_bounds=snap_bounds)
        payload.insert(0, ("anim.bin", anim))
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "x") as archive:
        for filename, data in payload:
            archive.writestr(ZipInfo(filename), data, compress_type=ZIP_DEFLATED, compresslevel=9)
    return {**stats, "symbols": len(images), "clips": len(clips or ()), "frames": frames,
            "elements": elements, "max_elements": peak}


class _Dimensions:
    def __init__(self, width, height):
        self.size = width, height
        self.width, self.height = width, height
