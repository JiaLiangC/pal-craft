#!/usr/bin/env python3
"""Append five painted signatures, preserving every existing native clip record.

Only the five named base packages and the requested WebP are written. Compilation
is offline, performed twice before any ZIP is replaced, and never invokes tests.
"""
import argparse
from contextlib import contextmanager
from hashlib import sha256
import importlib
from io import BytesIO
import json
from pathlib import Path
from struct import pack, pack_into, unpack_from
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFont

from build_handdrawn_batch2 import archive_bytes, read_animations, read_build
from build_handdrawn_flagship import crop, held, resize
from build_world import ident
from dxt5 import encode_ktex
from petanim.encoder import _animation, _build, _layout

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/art/wave11b-signatures.json"
KINDS = ("rook", "spider_warrior", "lightninggoat", "leif", "lavae")
ATLAS_SIDE = 2048
SHEET = Path("/tmp/wave11b-signatures-sheet.webp")


def animation_sections(data):
    """Retain native records verbatim, including bounds, events, slots and depth."""
    if data[:8] != b"ANIM\x04\x00\x00\x00":
        raise ValueError("Expected native ANIM v4")
    position, sections = 24, {}
    for _ in range(unpack_from("<I", data, 20)[0]):
        start = position
        length = unpack_from("<I", data, position)[0]
        position += 4
        name = data[position:position+length].decode("ascii")
        position += length
        count = unpack_from("<I", data, position+9)[0]
        position += 13
        elements_total = events_total = 0
        for _ in range(count):
            events, elements = unpack_from("<II", data, position+16)
            position += 24+events*4+elements*40
            elements_total += elements
            events_total += events
        if name in sections:
            raise ValueError(f"Duplicate clip/facing: {name}")
        sections[name] = (data[start:position], count, elements_total, events_total)
    if position > len(data) or not sections:
        raise ValueError("Truncated native animation")
    return sections, data[position:]


def assemble_animation(sections, names):
    totals = [sum(row[i] for row in sections.values()) for i in (2, 1, 3)]
    return pack("<4s5I", b"ANIM", 4, *totals, len(sections)) + b"".join(
        row[0] for row in sections.values()) + names


def source_pack(kind, spec, *, directory=None):
    path = (ROOT / "anim" if directory is None else directory) / f"pc_buddy_{kind}.zip"
    encoded = path.read_bytes()
    with ZipFile(BytesIO(encoded)) as archive:
        if archive.namelist() != ["anim.bin", "build.bin", "atlas-0.tex"]:
            raise ValueError(f"{kind}: unexpected archive members")
        animation, build, texture = (archive.read(p) for p in archive.namelist())
    sections, names = animation_sections(animation)
    replacing = sections.pop(spec["clip"], None)
    if not replacing and sha256(encoded).hexdigest() != spec["base_pack_sha256"]:
        raise ValueError(f"{kind}: baseline package changed")
    animation = assemble_animation(sections, names)
    if sha256(animation).hexdigest() != spec["base_anim_sha256"]:
        raise ValueError(f"{kind}: existing native clips changed")
    bank, symbols, vertices = read_build(build)
    if bank != f"pc_buddy_{kind}" or unpack_from("<HH", texture, 8) != (2048, 2048):
        raise ValueError(f"{kind}: baseline bank or atlas changed")
    body = symbols[ident("body")]
    if set(body) != set(range(57 if replacing else 41)):
        raise ValueError(f"{kind}: expected canonical + existing 40 hand-drawn cels")
    return animation, sections, names, symbols, vertices


def signature_cels(kind, spec):
    path = ROOT / "art_raw" / spec["out"]
    with Image.open(path) as source:
        sheet, metadata = source.copy(), source.info
    expected = dict(pc_model="gpt-image-2.6-sunburst", pc_quality="high", pc_complexity="high",
                    pc_style="dst-woodcut", pc_background="transparent", pc_trim="false",
                    pc_square="false", pc_action=spec["clip"], pc_facing="5", pc_cels="16",
                    pc_master_sha256=spec["master_sha256"], pc_walk_sha256=spec["walk_sha256"])
    if sheet.mode != "RGBA" or sheet.size != (1024, 1024) or any(
            metadata.get(k) != v for k, v in expected.items()):
        raise ValueError(f"{kind}: signature provenance/grid contract violated")
    if sha256((ROOT / "art_raw" / spec["master"]).read_bytes()).hexdigest() != spec["master_sha256"]:
        raise ValueError(f"{kind}: canonical original changed")
    if sha256((ROOT / f"art_raw/pets_hd/{kind}_walk.png").read_bytes()).hexdigest() != spec["walk_sha256"]:
        raise ValueError(f"{kind}: approved walk changed")
    cels = []
    for index in range(16):
        x, y = index % 4*256, index // 4*256
        cel, bounds = crop(sheet.crop((x, y, x+256, y+256)))
        if min(bounds[0], bounds[1], 256-bounds[2], 256-bounds[3]) < 36 or bounds[3] != 216:
            raise ValueError(f"{kind}: cel {index+1} lost margin/baseline: {bounds}")
        cels.append(cel)
    if len({(c.size, sha256(c.tobytes()).digest()) for c in cels}) != 16:
        raise ValueError(f"{kind}: repeated static signature drawing")
    return cels


def world_geometry(data, geometry, atlas_size):
    """Keep old world geometry exact while newly packed UVs use the same 2048 page."""
    data = bytearray(data)
    length = unpack_from("<I", data, 16)[0]
    position = 20+length
    atlases = unpack_from("<I", data, position)[0]
    position += 4
    for _ in range(atlases):
        length = unpack_from("<I", data, position)[0]
        position += 4+length
    scales = {}
    for _ in range(unpack_from("<I", data, 8)[0]):
        symbol, count = unpack_from("<II", data, position)
        position += 8
        for _ in range(count):
            index, _, _, _, w, h, first, vertices = unpack_from("<II4fII", data, position)
            width, height = geometry[symbol][index]
            pack_into("<4f", data, position+8, 0, 0, width, height)
            for vertex in range(first, first+vertices):
                scales[vertex] = width/w, height/h
            position += 32
    count = unpack_from("<I", data, position)[0]
    position += 4
    for vertex in range(count):
        x, y, z, u, v, q = unpack_from("<6f", data, position)
        sx, sy = scales[vertex]
        pack_into("<6f", data, position, x*sx, y*sy, z,
                  u*atlas_size[0]/ATLAS_SIDE, 1-(1-v)*atlas_size[1]/ATLAS_SIDE, q)
        position += 24
    return bytes(data)


def compile_character(kind, spec, source, *, base_cels=None):
    old_animation, sections, names, old_symbols, old_vertices = source
    batch = spec["base_batch"]
    manifest = json.loads((ROOT / f"tools/art/batch{batch}-handdrawn.json").read_text())
    if base_cels is None:
        base_cels, _, _ = importlib.import_module(f"build_handdrawn_batch{batch}").load_character(kind, manifest)
    cels = base_cels
    painted = signature_cels(kind, spec)
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    # Preserve the existing texel resolution; reduce ONLY the added cels if needed.
    original_dimensions = [im.size for im in (*cels, tiny)]
    original_scale = next((1-step/32 for step in range(23) if (
        layout := _layout([tuple(max(1, round(n*(1-step/32))) for n in size)
                          for size in original_dimensions], ATLAS_SIDE**2))
        and max(layout[0]) <= ATLAS_SIDE), None)
    if original_scale is None:
        raise ValueError(f"{kind}: cannot reproduce the existing atlas resolution")
    for step in range(23):
        signature_scale = 1-step/32
        added = [resize(im, signature_scale) for im in painted]
        dimensions = [im.size for im in (*cels, *added, tiny)]
        layout = _layout([tuple(max(1, round(n*original_scale)) for n in size)
                          for size in dimensions], ATLAS_SIDE**2)
        if layout and max(layout[0]) <= ATLAS_SIDE:
            break
    else:
        raise ValueError(f"{kind}: signature cannot fit without shrinking existing art")
    images = {"body": cels+added}
    body_hash = ident("body")
    known_symbols = {ident("body"): "body"}
    # Every existing attachment is a transparent native slot; retain its name/index.
    from build_handdrawn_batch2 import SLOTS
    known_symbols.update((ident(name), name) for name in SLOTS)
    if set(old_symbols) != set(known_symbols):
        raise ValueError(f"{kind}: unexpected baseline symbols")
    images.update({name: [tiny] for name in SLOTS})
    geometry = {symbol: {index: (row["width"], row["height"]) for index, row in rows.items()
                         if symbol != body_hash or index < 41}
                for symbol, rows in old_symbols.items()}
    height = manifest["characters"][kind]["world_height"]
    # A sheet-wide world scale preserves the artist's crouches, rears and smears.
    ratio = height/painted[0].height
    geometry[body_hash].update((41+i, (cel.width*ratio, cel.height*ratio)) for i, cel in enumerate(painted))
    bank = f"pc_buddy_{kind}"
    build, atlas, stats = _build(bank, images, original_scale, ATLAS_SIDE**2)
    if stats["texture_scale"] != original_scale or max(atlas.size) > ATLAS_SIDE:
        raise ValueError(f"{kind}: existing art was downsampled")
    build = world_geometry(build, geometry, atlas.size)
    if atlas.size != (ATLAS_SIDE, ATLAS_SIDE):
        square = Image.new("RGBA", (ATLAS_SIDE, ATLAS_SIDE))
        square.paste(atlas, (0, 0))
        atlas = square
    old_clips = read_animations(old_animation)
    template = old_clips["cast"]["frames"][0][1]
    idle_body = next(row for row in old_clips["idle"]["frames"][0][1] if row[0] == body_hash)
    baseline = idle_body[8]+old_symbols[body_hash][idle_body[1]]["height"]/2
    indices = held(list(range(41, 57)), spec["holds"])
    if len(indices) != spec["frames"] or indices.index(51) != spec["impact"]:
        raise ValueError(f"{kind}: exposure timing lost the exact impact")
    if any(indices.count(i) != 1 for i in range(46, 50)):
        raise ValueError(f"{kind}: peak smear frames must play on ones at 40 FPS")
    if not 0 <= spec["windup"] < spec["impact"] < spec["recover"] < spec["frames"]:
        raise ValueError(f"{kind}: invalid marker timing")
    frames = []
    for index in indices:
        frame = []
        for row in template:
            symbol, _, layer = row[:3]
            matrix = row[3:9]
            if symbol == body_hash:
                matrix = (1, 0, 0, 1, 0, baseline-geometry[body_hash][index][1]/2)
            frame.append((known_symbols[symbol], index if symbol == body_hash else row[1],
                          known_symbols[layer], matrix))
        frames.append(frame)
    world_images = {name: [SimpleNamespace(size=geometry[ident(name)][i]) for i in range(len(ims))]
                    for name, ims in images.items()}
    signature, _, _, _ = _animation(bank, world_images, [(spec["clip"], 5, 40, frames)], snap_bounds=True)
    new_sections, new_names = animation_sections(signature)
    if new_names != names:
        raise ValueError(f"{kind}: signature changed the native hash-name table")
    animation = assemble_animation({**sections, **new_sections}, names)
    encoded = archive_bytes([("anim.bin", animation), ("build.bin", build), ("atlas-0.tex", encode_ktex(atlas))])
    with ZipFile(BytesIO(encoded)) as archive:
        actual_animation = archive.read("anim.bin")
        _, actual_symbols, actual_vertices = read_build(archive.read("build.bin"))
        if unpack_from("<HH", archive.read("atlas-0.tex"), 8) != (2048, 2048):
            raise ValueError("Atlas overflow")
    actual_sections, actual_names = animation_sections(actual_animation)
    if set(actual_symbols[body_hash]) != set(range(57)):
        raise ValueError(f"{kind}: expected all 41 base and 16 signature cels")
    for name, record in sections.items():
        if actual_sections[name] != record:
            raise ValueError(f"{kind}/{name}: existing native clip bytes changed")
    if actual_names != names or set(actual_sections) != set(sections) | {spec["clip"]}:
        raise ValueError(f"{kind}: native clip/name set changed")
    for symbol, rows in old_symbols.items():
        for index, old in rows.items():
            if symbol == body_hash and index >= 41:
                continue
            current = actual_symbols[symbol][index]
            if any(current[key] != old[key] for key in ("width", "height", "vertices")):
                raise ValueError(f"{kind}: original cel geometry changed")
            before = old_vertices[old["first"]:old["first"]+old["vertices"]]
            after = actual_vertices[current["first"]:current["first"]+current["vertices"]]
            if any(any(abs(a-b) > .00004 for a, b in zip(u[:3], v[:3])) for u, v in zip(before, after)):
                raise ValueError(f"{kind}: original cel mesh changed")
            # UV origin may move; the sampled raster dimensions must remain exact.
            for axis in (3, 4):
                if abs((max(v[axis] for v in after)-min(v[axis] for v in after)) -
                       (max(v[axis] for v in before)-min(v[axis] for v in before))) > 1e-7:
                    raise ValueError(f"{kind}: original cel texture resolution changed")
    actual = read_animations(actual_animation)
    for name in ("idle", "walk", "run"):
        bodies = [next(row for row in rows if row[0] == body_hash) for _, rows in actual[name]["frames"]]
        if len({row[8] for row in bodies}) != 1 or (name == "idle" and len(set(bodies)) != 1):
            raise ValueError(f"{kind}: fixed idle or zero locomotion bounce lost")
    clip = actual[spec["clip"]]
    if (clip["facing"], clip["fps"], len(clip["frames"])) != (5, 40, spec["frames"]):
        raise ValueError(f"{kind}: signature facing/FPS/timing changed")
    exposed = [next(row[1] for row in rows if row[0] == body_hash) for _, rows in clip["frames"]]
    if exposed != indices or set(exposed) != set(range(41, 57)):
        raise ValueError(f"{kind}: missing or reordered signature cels")
    report = dict(species=kind, clip=spec["clip"], frames=spec["frames"], fps=40, impact=spec["impact"],
                  windup=spec["windup"], recover=spec["recover"], skills=spec["skills"],
                  bytes=len(encoded), sha256=sha256(encoded).hexdigest(), preserved_clips=len(sections),
                  preserved_body_cels=41, new_cels=16, atlas=[2048, 2048], side=5, facings=2,
                  world_height=height, original_texture_scale=original_scale, signature_texture_scale=signature_scale*original_scale)
    return encoded, report


def contact_sheet(manifest):
    """Show every full 256px cell, including its safety margins, beside its master."""
    width, row_height, cell = 17*112+12, 148, 112
    sheet = Image.new("RGB", (width, row_height*len(KINDS)), "#e4ddce")
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 12)
    except OSError:
        font = ImageFont.load_default()
    for row, kind in enumerate(KINDS):
        spec = manifest["characters"][kind]
        top = row*row_height
        draw.text((6, top+3), f"{kind}  |  {spec['clip']}  {spec['frames']}f / 40 FPS  impact F{spec['impact']} (0-based)", font=font, fill="#242821")
        with Image.open(ROOT / "art_raw" / spec["master"]) as image:
            original = image.convert("RGBA")
        original.thumbnail((cell-8, cell-8), Image.Resampling.LANCZOS)
        sheet.paste(original, (6+(cell-original.width)//2, top+26+(cell-original.height)//2), original)
        with Image.open(ROOT / "art_raw" / spec["out"]) as image:
            source = image.convert("RGBA")
        for index in range(16):
            x, y = index % 4*256, index // 4*256
            cel = source.crop((x, y, x+256, y+256)).resize((cell, cell), Image.Resampling.LANCZOS)
            left = 6+(index+1)*cell
            draw.rectangle((left, top+23, left+cell-2, top+23+cell), fill="#f4efdf" if index % 2 == 0 else "#d9d1bd")
            sheet.paste(cel, (left, top+23), cel)
            draw.text((left+2, top+row_height-14), str(index+1), font=font,
                      fill="#943424" if index == 10 else "#42473c")
    sheet.save(SHEET, quality=70, method=6)
    print(f"SHEET {SHEET} bytes={SHEET.stat().st_size}", flush=True)


@contextmanager
def staged_output(output):
    """Publish only complete batches; temporary files share the target filesystem."""
    if output is None:  # Contact sheets never prepare or publish banks.
        yield None
        return
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="pc-banks-", dir=output) as folder:
        stage = Path(folder)
        yield stage
        paths = sorted(stage.glob("pc_buddy_*.zip"))
        # Save existing inodes before the first replace so a late I/O failure
        # cannot leave a mixture of revisions in a multi-character batch.
        previous = stage / "previous"
        previous.mkdir()
        for path in paths:
            dest = output / path.name
            if dest.exists():
                (previous / path.name).hardlink_to(dest)
        installed = []
        try:
            for path in paths:
                installed.append(path.replace(output / path.name))
        except OSError:
            for dest in reversed(installed):
                backup = previous / dest.name
                if backup.exists():
                    backup.replace(dest)
                else:
                    dest.unlink()
            raise


def publish_bank(output, kind, encoded, report, cels, *, twice=False):
    """The 41-cel intermediate must never be visible as a signed partner's bank."""
    with staged_output(output) as stage:
        path = stage / f"pc_buddy_{kind}.zip"
        path.write_bytes(encoded)
        if kind not in KINDS:
            return
        spec = json.loads(MANIFEST.read_text())["characters"][kind]
        source = source_pack(kind, spec, directory=stage)
        complete, signature = compile_character(kind, spec, source, base_cels=cels)
        if twice:
            second, repeated = compile_character(kind, spec, source, base_cels=cels)
            if complete != second or signature != repeated:
                raise ValueError(f"{kind}: signature rebuild differs")
            report["second_compile_sha256"] = signature["sha256"]
        path.write_bytes(complete)
        report.update(bytes=signature["bytes"], sha256=signature["sha256"], body_cels=57,
                      signature=signature)
        if "clip_count" in report:
            report["clip_count"] += 1
        if "frames" in report:
            report["frames"] += spec["frames"]
            report["elements"] += spec["frames"] * len(source[3])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sheet-only", action="store_true", help="Render the compact inspection sheet without compiling")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    pending = []
    if not args.sheet_only:
        for kind in KINDS:
            spec = manifest["characters"][kind]
            source = source_pack(kind, spec)
            first, report = compile_character(kind, spec, source)
            second, repeated = compile_character(kind, spec, source)
            if first != second or report != repeated:
                raise ValueError(f"{kind}: double compilation is not byte-identical")
            report["byte_identical"] = True
            pending.append((ROOT / f"anim/pc_buddy_{kind}.zip", first))
            print(json.dumps(report, sort_keys=True), flush=True)
    contact_sheet(manifest)
    if pending:
        with staged_output(ROOT / "anim") as stage:
            for path, data in pending:
                (stage / path.name).write_bytes(data)


if __name__ == "__main__":
    main()
