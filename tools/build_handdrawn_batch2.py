#!/usr/bin/env python3
"""Deterministically compile only the four Batch 2 whole-body companion banks."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi
from pathlib import Path
from struct import pack_into, unpack_from
import tempfile
from types import SimpleNamespace
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image, ImageDraw, ImageFont

from build_handdrawn_flagship import crop, held, resize
from build_world import ident
from dxt5 import encode_ktex
from petanim import catalog
from petanim.encoder import _animation, _build, _layout

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/art/batch2-handdrawn.json"
KINDS = ("bunnyman", "shadow_monkey", "bee", "lightninggoat")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half", "lid", "lids", "eyelids")
CEL_HEIGHT = 300
ATLAS_SIDE = 2048


def read_animations(data):
    """Read the emitted ANIM records for fast build-contract verification."""
    if data[:8] != b"ANIM\x04\x00\x00\x00":
        raise ValueError("Expected native ANIM v4")
    position, clips = 24, {}
    for _ in range(unpack_from("<I", data, 20)[0]):
        length = unpack_from("<I", data, position)[0]
        position += 4
        name = data[position:position+length].decode()
        position += length
        facing, bank, fps, count = unpack_from("<BIfI", data, position)
        position += 13
        frames = []
        for _ in range(count):
            bounds = unpack_from("<4f", data, position)
            events, elements = unpack_from("<II", data, position+16)
            position += 24+events*4
            rows = [unpack_from("<III7f", data, position+i*40) for i in range(elements)]
            position += elements*40
            frames.append((bounds, rows))
        if name in clips:
            raise ValueError(f"Duplicate direction/clip: {name}")
        clips[name] = dict(facing=facing, bank=bank, fps=fps, frames=frames)
    return clips


def load_character(kind, manifest, walks_only=False):
    character = manifest["characters"][kind]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    if master_hash != character["master_sha256"]:
        raise ValueError(f"{kind}: canonical original changed")
    original, _ = crop(Image.open(master))
    cels, groups, registration = [resize(original, CEL_HEIGHT/original.height)], {}, {}
    walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
    walk_hash = sha256(walk.read_bytes()).hexdigest()
    for action in (("walk",) if walks_only else ("walk", "skill", "states")):
        path = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        with Image.open(path) as source:
            sheet, info = source.copy(), source.info
        count = 8 if action == "states" else 16
        if sheet.mode != "RGBA" or sheet.size != (1024, count//4*256):
            raise ValueError(f"{path}: expected fixed transparent RGBA grid")
        if (info.get("pc_master_sha256") != master_hash
                or info.get("pc_model") != "gpt-image-2.6-flare"
                or info.get("pc_quality") != "high" or info.get("pc_style") != "dst-woodcut"):
            raise ValueError(f"{path}: reference/model/quality/style lock violated")
        if action != "walk" and info.get("pc_walk_sha256") != walk_hash:
            raise ValueError(f"{path}: stale dual-reference anchor")
        cells, boxes = [], []
        for i in range(count):
            x, y = i % 4*256, i // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36 or box[3] != 216:
                raise ValueError(f"{path}: cel {i} violated 14% margin / baseline: {box}")
            if (action != "states" or i < 5) and not 173 <= cell.height <= 177:
                raise ValueError(f"{path}: upright cel {i} shrank")
            cells.append(cell)
            boxes.append(box)
        if len({(c.size, sha256(c.tobytes()).digest()) for c in cells}) != count:
            raise ValueError(f"{path}: repeated static cels")
        groups[action] = []
        for i, cell in enumerate(cells):
            ratio = CEL_HEIGHT / (cells[0].height if action == "states" and i >= 5 else cell.height)
            groups[action].append(len(cels))
            cels.append(resize(cell, ratio))
        registration[action] = dict(source=str(path.relative_to(ROOT)),
            sha256=sha256(path.read_bytes()).hexdigest(), source_size=list(sheet.size),
            unique_cels=count, cell_alpha_bounds=boxes,
            min_margin=min(min(l, t, 256-r, 256-b) for l, t, r, b in boxes),
            model=info["pc_model"], quality="high", style="dst-woodcut",
            refs=[character["master"]]+([str(walk.relative_to(ROOT / "art_raw"))] if action != "walk" else []))
    return cels, groups, registration


def tracks(kind, cels, groups, character):
    walk, strike, states = (groups[name] for name in ("walk", "skill", "states"))
    stride24 = held(walk, [2, 1]*8)
    stride18 = held(walk, [2]+[1]*7+[2]+[1]*7)
    attack24 = held(strike, [2, 2]+[1]*8+[2]*6)
    attack20 = held(strike, [1]*10+[2, 2, 2, 2, 1, 1])
    work = held(strike, [2]*5+[1]*5+[3, 2, 3, 2, 3, 2])
    definitions = {
        "idle": (30, [0]*50), "walk": (30, stride24), "run": (30, stride18),
        "work": (30, work), "attack": (30, attack20 if kind == "bee" else attack24),
        "cast": (30, attack24), "guard": (30, [states[3]]*24),
        "hit": (24, [states[4]]*8), "frozen": (30, [states[3]]),
        "sleep_pre": (20, [0]*3+[states[5]]*6+[states[6]]*3),
        "sleep_loop": (8, [states[6]]*15),
        "sleep_pst": (20, [states[6]]*3+[states[5]]*6+[0]*3),
        "death": (24, [states[4]]*3+[states[5]]*4+[states[7]]*8),
    }
    for action, species in catalog.EXTRAS.items():
        if kind in species:
            definitions[action] = (30, work)
    definitions["primary"] = definitions["attack"]
    definitions["secondary"] = definitions["cast"]
    native = catalog.timing(kind)
    for name, (count, fps) in native.items():
        if name not in definitions or len(definitions[name][1]) != count or definitions[name][0] != fps:
            raise ValueError(f"{kind}/{name}: changed native clip timing")
    contacts = {name: count//2 for name, (count, _) in native.items()
                if catalog.has_contact(kind, name) and name != "guard"}
    contacts.update(primary=len(definitions["primary"][1])//2, secondary=12)
    for name, frame in contacts.items():
        if definitions[name][1].index(strike[10]) != frame:
            raise ValueError(f"{kind}/{name}: painted impact cel 10 lost native frame {frame}")
    height = character["world_height"]
    baseline = character["native_idle_bounds"][1]+height/2
    ratio = height/CEL_HEIGHT
    positions = ((0, -.55), (-.1, -.5), (.1, -.85), (.2, -.5), (.3, -.15),
                 (-.1, -.5), (-.1, -.5), (0, -.65), (0, -.65), (0, -.65))
    clips, timing = [], {}
    for name, (fps, indices) in definitions.items():
        frames = []
        for frame, index in enumerate(indices):
            sy = 1.0
            if name == "sleep_loop":
                sy += .006*(1-cos(2*pi*frame/len(indices)))/2
            cel_height = cels[index].height*ratio
            elements = [(slot, 0, slot, (1, 0, 0, 1, x*height, baseline+y*height))
                        for slot, (x, y) in zip(SLOTS, positions)]
            elements.append(("body", index, "body", (1, 0, 0, sy, 0, baseline-cel_height*sy/2)))
            frames.append(elements)
        clips.append((name, 5, fps, frames))
        exposures = 1+sum(a != b for a, b in zip(indices, indices[1:]))
        timing[name] = dict(fps=fps, frames=len(indices), duration=len(indices)/fps,
                            unique_cels=len(set(indices)), exposures=exposures,
                            effective_cel_fps=exposures*fps/len(indices), cel_indices=indices)
        if name in contacts or name == "guard":
            timing[name]["impact"] = contacts.get(name, 12)
    return clips, timing, ratio, baseline


def world_build(build, images, ratio, atlas_size):
    """Bake world scale into BILD geometry so body matrices stay literal unit scale."""
    data = bytearray(build)
    length = unpack_from("<I", data, 16)[0]
    position = 20+length
    atlases = unpack_from("<I", data, position)[0]
    position += 4
    for _ in range(atlases):
        length = unpack_from("<I", data, position)[0]
        position += 4+length
    names = {ident(name): name for name in images}
    vertex_scales = {}
    for _ in range(unpack_from("<I", data, 8)[0]):
        symbol, count = unpack_from("<II", data, position)
        position += 8
        scale = ratio if names[symbol] == "body" else 1.0
        for _ in range(count):
            index, duration, x, y, w, h, first, vertices = unpack_from("<II4fII", data, position)
            pack_into("<4f", data, position+8, x*scale, y*scale, w*scale, h*scale)
            for vertex in range(first, first+vertices):
                vertex_scales[vertex] = scale
            position += 32
    count = unpack_from("<I", data, position)[0]
    position += 4
    for vertex in range(count):
        x, y, z, u, v, q = unpack_from("<6f", data, position)
        scale = vertex_scales[vertex]
        pack_into("<6f", data, position, x*scale, y*scale, z,
                  u*atlas_size[0]/ATLAS_SIDE, 1-(1-v)*atlas_size[1]/ATLAS_SIDE, q)
        position += 24
    return bytes(data)


def archive_bytes(payload):
    buffer = BytesIO()
    with ZipFile(buffer, "w") as archive:
        for filename, data in payload:
            archive.writestr(ZipInfo(filename), data, compress_type=ZIP_DEFLATED, compresslevel=9)
    return buffer.getvalue()


def read_build(data):
    if data[:8] != b"BILD\x06\x00\x00\x00":
        raise ValueError("Expected native BILD v6")
    length = unpack_from("<I", data, 16)[0]
    name = data[20:20+length].decode()
    position = 20+length
    if unpack_from("<I", data, position)[0] != 1:
        raise ValueError("Expected one atlas")
    position += 4
    length = unpack_from("<I", data, position)[0]
    if data[position+4:position+4+length] != b"atlas-0.tex":
        raise ValueError("Unexpected atlas name")
    position += 4+length
    symbols = {}
    for _ in range(unpack_from("<I", data, 8)[0]):
        symbol, count = unpack_from("<II", data, position)
        position += 8
        symbols[symbol] = {}
        for _ in range(count):
            index, duration, x, y, w, h, first, vertices = unpack_from("<II4fII", data, position)
            if duration != 1 or x != 0 or y != 0 or min(w, h) <= 0 or vertices % 6:
                raise ValueError("Invalid BILD frame geometry")
            symbols[symbol][index] = dict(width=w, height=h, first=first, vertices=vertices)
            position += 32
    count = unpack_from("<I", data, position)[0]
    position += 4
    vertices = [unpack_from("<6f", data, position+index*24) for index in range(count)]
    if any(not (0 <= vertex[3] <= 1 and 0 <= vertex[4] <= 1) for vertex in vertices):
        raise ValueError("BILD UV outside the atlas")
    if any(frame["first"]+frame["vertices"] > count
           for frames in symbols.values() for frame in frames.values()):
        raise ValueError("BILD vertex range overflow")
    return name, symbols, vertices


def verify_pack(kind, data, timing, character, groups, baseline):
    """Verify this build's native records without invoking any test suite."""
    with ZipFile(BytesIO(data)) as archive:
        if archive.namelist() != ["anim.bin", "build.bin", "atlas-0.tex"]:
            raise ValueError("Unexpected package members")
        texture = archive.read("atlas-0.tex")
        if texture[:4] != b"KTEX" or unpack_from("<HH", texture, 8) != (ATLAS_SIDE, ATLAS_SIDE):
            raise ValueError("Expected exact 2048x2048 atlas")
        build_name, build_symbols, _ = read_build(archive.read("build.bin"))
        clips = read_animations(archive.read("anim.bin"))
    if set(clips) != set(timing):
        raise ValueError("Changed clip set")
    expected_symbols = {ident(name) for name in (*SLOTS, "body")}
    if build_name != f"pc_buddy_{kind}" or set(build_symbols) != expected_symbols:
        raise ValueError("Changed build bank or symbols")
    body_build = build_symbols[ident("body")]
    if set(body_build) != set(range(41)):
        raise ValueError("Missing canonical original or painted cels")
    upright = [0]+groups["walk"]+groups["skill"]+groups["states"][:5]
    if any(body_build[index]["height"] != character["world_height"] for index in upright):
        raise ValueError("Emitted BILD upright height shrank or changed native scale")
    if any(set(build_symbols[ident(slot)]) != {0} for slot in SLOTS):
        raise ValueError("Invalid invisible slot frames")
    for name, clip in clips.items():
        info = timing[name]
        if (clip["facing"] != 5 or clip["bank"] != ident(f"pc_buddy_{kind}")
                or clip["fps"] != info["fps"] or len(clip["frames"]) != info["frames"]):
            raise ValueError(f"{kind}/{name}: emitted direction/bank/clock mismatch")
        body_rows = []
        for frame, (_, rows) in enumerate(clip["frames"]):
            if {row[0] for row in rows} != expected_symbols or any(row[0] != row[2] for row in rows):
                raise ValueError(f"{kind}/{name}: invalid slot/lid layers")
            body = next(row for row in rows if row[0] == ident("body"))
            if body[1] != info["cel_indices"][frame]:
                raise ValueError("Emitted cel exposure mismatch")
            if body[3:6] != (1.0, 0.0, 0.0) or body[7] != 0.0:
                raise ValueError("Body transform rotated or moved horizontally")
            if name == "sleep_loop":
                if not 1.0 <= body[6] <= 1.0060001:
                    raise ValueError("Sleep breathing exceeds 0.006")
            elif body[6] != 1.0:
                raise ValueError("Procedural vertical stretch outside sleep")
            foot = body[8]+body_build[body[1]]["height"]*body[6]/2
            if abs(foot-baseline) > .0001:
                raise ValueError("Emitted ground/hover baseline moved")
            body_rows.append(body)
        if name == "idle":
            if any(body != body_rows[0] for body in body_rows) or body_rows[0][1] != 0:
                raise ValueError("Idle wobble / changed canonical cel")
            if clip["frames"][0][0][3] != character["world_height"]:
                raise ValueError("Native world height changed")
        if name in ("walk", "run") and len({row[8] for row in body_rows}) != 1:
            raise ValueError("Locomotion vertical bounce")
        if "impact" in info and name != "guard":
            if info["cel_indices"].index(groups["skill"][10]) != info["impact"]:
                raise ValueError("Emitted impact shifted")
    return dict(atlas=[ATLAS_SIDE, ATLAS_SIDE], facing=5, facings=2,
                idle_cel=0, idle_sx=1.0, idle_sy=1.0, locomotion_bounce=0.0,
                max_sleep_breathing=.006, baseline=baseline, verified_clips=len(clips))


def compile_character(kind, manifest, output):
    cels, groups, registration = load_character(kind, manifest)
    character = manifest["characters"][kind]
    clips, timing, ratio, baseline = tracks(kind, cels, groups, character)
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{name: [tiny] for name in SLOTS}}
    dimensions = [im.size for im in (*cels, tiny)]
    texture_scale = next((1-step/32 for step in range(23)
                          if (layout := _layout([tuple(max(1, round(n*(1-step/32))) for n in size)
                                                 for size in dimensions], ATLAS_SIDE**2))
                          and max(layout[0]) <= ATLAS_SIDE), None)
    if texture_scale is None:
        raise ValueError("Whole-body cels cannot fit bounded atlas")
    name = f"pc_buddy_{kind}"
    build, atlas, stats = _build(name, images, texture_scale, ATLAS_SIDE**2)
    if max(atlas.size) > ATLAS_SIDE:
        raise ValueError("Atlas exceeds 2048")
    build = world_build(build, images, ratio, atlas.size)
    world_images = {symbol: [SimpleNamespace(size=(im.width*(ratio if symbol == "body" else 1),
                                                   im.height*(ratio if symbol == "body" else 1)))
                              for im in frames] for symbol, frames in images.items()}
    animation, frame_count, elements, peak = _animation(name, world_images, clips, snap_bounds=True)
    if atlas.size != (ATLAS_SIDE, ATLAS_SIDE):
        square = Image.new("RGBA", (ATLAS_SIDE, ATLAS_SIDE))
        square.paste(atlas, (0, 0))
        atlas = square
    stats.update(width=ATLAS_SIDE, height=ATLAS_SIDE, free_pixels=ATLAS_SIDE**2-stats["padded_pixels"])
    payload = [("anim.bin", animation), ("build.bin", build), ("atlas-0.tex", encode_ktex(atlas))]
    encoded = archive_bytes(payload)
    if encoded != archive_bytes(payload):
        raise ValueError("Non-deterministic archive serialization")
    verification = verify_pack(kind, encoded, timing, character, groups, baseline)
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pc-batch2-build-", dir=output) as folder:
        target = Path(folder) / f"{name}.zip"
        target.write_bytes(encoded)
        target.replace(output / target.name)
    report = dict(bank=name, bytes=len(encoded), sha256=sha256(encoded).hexdigest(),
        world_height=character["world_height"], native_idle_bounds=character["native_idle_bounds"],
        original_sha256=character["master_sha256"], original_bank_cel=0, **stats,
        frames=frame_count, elements=elements, max_elements=peak,
        body_cels=len(cels), timing=timing, registration=registration, verification=verification)
    print(kind, json.dumps({key: report[key] for key in ("bytes", "sha256", "world_height", "verification")}), flush=True)
    return report, (kind, cels, groups)


def contact_sheet(characters, output, walks_only=False):
    width, row_height, label_width = 76, 112, 150
    canvas = Image.new("RGB", (label_width+16*width, len(characters)*(1 if walks_only else 3)*row_height+30), "#e4dac8")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 10)
    draw.text((8, 8), "ORIGINAL REFERENCE / RIGHT-FACING SIDE=5 / 16 WHOLE-BODY CELS / IMPACT CEL 10", font=font, fill="#34281e")
    row = 0
    for kind, cels, groups in characters:
        ratio = min(82/max(c.height for c in cels), 70/max(c.width for c in cels))
        for action, indices in groups.items():
            top = 28+row*row_height
            draw.text((6, top), f"{kind} / {action}", font=font, fill="#34281e")
            original = resize(cels[0], ratio)
            canvas.paste(original, ((label_width-original.width)//2, top+108-original.height), original)
            for col, index in enumerate(indices):
                cel = resize(cels[index], ratio)
                label = " SLEEP" if action == "states" and col in (5, 6) else " HIT" if action == "skill" and col == 10 else ""
                draw.text((label_width+col*width+2, top), f"{col:02d}{label}", font=font, fill="#34281e")
                canvas.paste(cel, (label_width+col*width+(width-cel.width)//2, top+108-cel.height), cel)
            row += 1
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output, "WEBP", quality=70, method=6)
    while output.stat().st_size >= 120_000:
        canvas = canvas.resize((round(canvas.width*.9), round(canvas.height*.9)), Image.Resampling.LANCZOS)
        canvas.save(output, "WEBP", quality=70, method=6)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    parser.add_argument("--sheet", type=Path, default=Path("/tmp/batch2-16cel-sheet.webp"))
    parser.add_argument("--walks-only", action="store_true")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    characters, reports = [], {}
    for kind in KINDS:
        if args.walks_only:
            cels, groups, _ = load_character(kind, manifest, walks_only=True)
            characters.append((kind, cels, groups))
        else:
            reports[kind], character = compile_character(kind, manifest, args.output)
            characters.append(character)
    contact_sheet(characters, args.sheet, args.walks_only)
    if reports:
        args.sheet.with_suffix(".json").write_text(json.dumps(reports, indent=2)+"\n")
    print("Contact sheet:", args.sheet, args.sheet.stat().st_size, "bytes", flush=True)


if __name__ == "__main__":
    main()
