#!/usr/bin/env python3
"""Compile Batch 5 whole-body banks against the recorded original ZIP contracts."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi
from pathlib import Path
from struct import unpack_from
import sys
import tempfile
from types import SimpleNamespace
from zipfile import ZipFile

from PIL import Image

from build_handdrawn_batch2 import (archive_bytes, contact_sheet, read_animations,
                                   read_build, world_build)
from build_handdrawn_flagship import crop, held, resize
from build_world import ident
from dxt5 import encode_ktex
from petanim.encoder import _animation, _build, _layout

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/art"))
from generate_batch5 import cel_height

MANIFEST = ROOT / "tools/art/batch5-handdrawn.json"
KINDS = ("rocky", "tallbird", "penguin", "rabbit", "mole")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half", "lid", "lids", "eyelids")
CEL_HEIGHT = 300
ATLAS_SIDE = 2048


def contract(character, manifest):
    records = {**manifest["native_clips"], **character["special_clips"]}
    return {name: records[name] for name in character["native_clip_order"]}


def inspect_existing(kind, character, native):
    """Before replacing an original, confirm the measured immutable timing table."""
    path = ROOT / f"anim/pc_buddy_{kind}.zip"
    with ZipFile(path) as archive:
        clips = read_animations(archive.read("anim.bin"))
    if list(clips) != list(native):
        raise ValueError(f"{kind}: existing clip names/order differ from original snapshot")
    if any(len(clips[n]["frames"]) != c["frames"] or clips[n]["fps"] != c["fps"]
           or clips[n]["facing"] != 5 for n, c in native.items()):
        raise ValueError(f"{kind}: existing native timing/direction changed")
    if clips["idle"]["frames"][0][0][3] != character["world_height"]:
        raise ValueError(f"{kind}: native idle height changed")
    if sha256(path.read_bytes()).hexdigest() == character["native_pack_sha256"]:
        if list(clips["idle"]["frames"][0][0]) != character["native_idle_bounds"]:
            raise ValueError(f"{kind}: native bounds snapshot mismatch")


def load_character(kind, manifest, walks_only=False):
    character = manifest["characters"][kind]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    if master_hash != character["master_sha256"]:
        raise ValueError(f"{kind}: canonical master changed")
    with Image.open(master) as source:
        original, _ = crop(source)
    cels, groups, registration = [resize(original, CEL_HEIGHT/original.height)], {}, {}
    walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
    walk_hash = sha256(walk.read_bytes()).hexdigest()
    if not walks_only and character.get("approved_walk_sha256") != walk_hash:
        raise ValueError(f"{kind}: missing/stale approved walk")
    for action in (("walk",) if walks_only else ("walk", "skill", "states")):
        path = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        with Image.open(path) as source:
            sheet, info = source.copy(), source.info
        count = 8 if action == "states" else 16
        if sheet.mode != "RGBA" or sheet.size != (1024, count//4*256):
            raise ValueError(f"{path}: expected fixed transparent RGBA grid")
        expected = dict(pc_model="gpt-image-2.6-sunburst", pc_quality="high",
                        pc_style="dst-woodcut", pc_background="transparent",
                        pc_trim="false", pc_square="false",
                        pc_master_sha256=master_hash, pc_action=action)
        if action != "walk":
            expected["pc_walk_sha256"] = walk_hash
        if any(info.get(key) != value for key, value in expected.items()):
            raise ValueError(f"{path}: reference/model/quality/grid lock violated")
        cells, boxes = [], []
        for index in range(count):
            x, y = index % 4*256, index // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36 or box[3] != 216:
                raise ValueError(f"{path}: cel {index} lost margin/baseline: {box}")
            height = cel_height(character, action, index)
            if (action != "states" or index < 5) and not .98*height <= cell.height <= height:
                raise ValueError(f"{path}: cel {index} registration height changed")
            cells.append(cell)
            boxes.append(box)
        if len({(c.size, sha256(c.tobytes()).digest()) for c in cells}) != count:
            raise ValueError(f"{path}: repeated static drawings")
        groups[action] = []
        for index, cell in enumerate(cells):
            groups[action].append(len(cels))
            if action == "states" and index >= 5:
                reference, target = cells[0].height, CEL_HEIGHT
            else:
                reference = cell.height
                target = CEL_HEIGHT*cel_height(character, action, index)/character["registration_height"]
            # Prone/transition/rest drawings retain their authored relative height.
            cels.append(resize(cell, target/reference))
        registration[action] = dict(sha256=sha256(path.read_bytes()).hexdigest(),
            unique_cels=count, min_margin=min(min(l, t, 256-r, 256-b) for l, t, r, b in boxes))
    return cels, groups, registration


def tracks(kind, cels, groups, character, native):
    walk, strike, states = (groups[name] for name in ("walk", "skill", "states"))
    attack = held(strike, [2, 2]+[1]*8+[2]*6)
    work = held(strike, [2]*5+[1]*5+[3, 2, 3, 2, 3, 2])
    rest = states[0]
    definitions = {
        "idle": [rest]*50, "walk": held(walk, [2, 1]*8),
        "run": held(strike if kind == "penguin" else walk, [2]+[1]*7+[2]+[1]*7),
        "work": work, "attack": attack, "cast": attack, "guard": [states[3]]*24,
        "hit": [states[4]]*8, "frozen": [states[3]],
        "sleep_pre": [rest]*3+[states[5]]*6+[states[6]]*3,
        "sleep_loop": [states[6]]*15,
        "sleep_pst": [states[6]]*3+[states[5]]*6+[rest]*3,
        "death": [states[4]]*3+[states[5]]*4+[states[7]]*8,
    }
    if kind == "rabbit":
        # Cel zero is the cropped original master, never a redrawn state cel.
        definitions["idle"] = [0]*native["idle"]["frames"]
    if kind == "penguin":
        definitions["slide_in"] = [rest]*2+[states[1]]*2+[states[2]]*2+[strike[0]]
        definitions["slide_out"] = list(reversed(definitions["slide_in"]))
    else:
        definitions["mine" if kind in ("rocky", "mole") else "pick"] = work
    if set(definitions) != set(native):
        raise ValueError(f"{kind}: changed clip set")
    height = character["world_height"]
    baseline, ratio = character["native_idle_bounds"][1]+height/2, height/CEL_HEIGHT
    positions = ((0, -.55), (-.1, -.5), (.1, -.85), (.2, -.5), (.3, -.15),
                 (-.1, -.5), (-.1, -.5), (0, -.65), (0, -.65), (0, -.65))
    clips, timing = [], {}
    for name, spec in native.items():
        indices, fps = definitions[name], spec["fps"]
        if len(indices) != spec["frames"]:
            raise ValueError(f"{kind}/{name}: changed native frame count")
        if "impact" in spec and name != "guard" and indices.index(strike[10]) != spec["impact"]:
            raise ValueError(f"{kind}/{name}: cel 10 shifted native impact")
        frames = []
        for frame, index in enumerate(indices):
            sy = 1.0+.006*(1-cos(2*pi*frame/len(indices)))/2 if name == "sleep_loop" else 1.0
            elements = [(slot, 0, slot, (1, 0, 0, 1, x*height, baseline+y*height))
                        for slot, (x, y) in zip(SLOTS, positions)]
            elements.append(("body", index, "body",
                             (1, 0, 0, sy, 0, baseline-cels[index].height*ratio*sy/2)))
            frames.append(elements)
        clips.append((name, 5, fps, frames))
        exposures = 1+sum(a != b for a, b in zip(indices, indices[1:]))
        timing[name] = dict(**spec, unique_cels=len(set(indices)), cel_indices=indices,
                            effective_cel_fps=exposures*fps/len(indices))
    return clips, timing, ratio, baseline, rest


def verify_pack(kind, data, timing, character, groups, baseline, rest):
    """Read emitted native records as part of asset compilation, without test suites."""
    with ZipFile(BytesIO(data)) as archive:
        if archive.namelist() != ["anim.bin", "build.bin", "atlas-0.tex"]:
            raise ValueError("Unexpected archive members")
        texture = archive.read("atlas-0.tex")
        if texture[:4] != b"KTEX" or unpack_from("<HH", texture, 8) != (ATLAS_SIDE, ATLAS_SIDE):
            raise ValueError("Expected exact 2048x2048 atlas")
        name, symbols, _ = read_build(archive.read("build.bin"))
        clips = read_animations(archive.read("anim.bin"))
    expected = {ident(slot) for slot in (*SLOTS, "body")}
    if list(clips) != list(timing) or name != f"pc_buddy_{kind}" or set(symbols) != expected:
        raise ValueError("Changed native bank/clip/slot contract")
    body_build = symbols[ident("body")]
    if set(body_build) != set(range(41)):
        raise ValueError("Missing original or painted cels")
    for clip_name, clip in clips.items():
        spec = timing[clip_name]
        if (clip["facing"] != 5 or clip["bank"] != ident(name)
                or clip["fps"] != spec["fps"] or len(clip["frames"]) != spec["frames"]):
            raise ValueError("Changed clip direction/clock")
        bodies = []
        for frame, (_, rows) in enumerate(clip["frames"]):
            if len(rows) != len(expected) or {row[0] for row in rows} != expected:
                raise ValueError("Invalid layers")
            body = next(row for row in rows if row[0] == ident("body"))
            if body[1] != spec["cel_indices"][frame] or body[3:6] != (1.0, 0.0, 0.0) or body[7] != 0:
                raise ValueError("Cel changed or body rotated/stretched/translated")
            if clip_name == "sleep_loop":
                if not 1 <= body[6] <= 1.0060001:
                    raise ValueError("Breathing exceeded 0.006")
            elif body[6] != 1.0:
                raise ValueError("Procedural stretch outside sleep")
            foot = body[8]+body_build[body[1]]["height"]*body[6]/2
            if abs(foot-baseline) > .0001:
                raise ValueError("Baseline moved")
            bodies.append(body)
        idle_cel = 0 if kind == "rabbit" else rest
        if clip_name == "idle" and (bodies[0][1] != idle_cel or any(b != bodies[0] for b in bodies)):
            raise ValueError("Idle is not a single locked canonical cel")
        if clip_name == "idle" and clip["frames"][0][0][3] != character["world_height"]:
            raise ValueError("Native idle height changed")
        if clip_name in ("walk", "run"):
            if len({b[8] for b in bodies}) != 1 or spec["unique_cels"] != 16:
                raise ValueError("Locomotion bounce or missing hand-drawn cels")
        if "impact" in spec and clip_name != "guard":
            if spec["cel_indices"].index(groups["skill"][10]) != spec["impact"]:
                raise ValueError("Native impact shifted")
    if kind == "penguin":
        if timing["slide_in"]["cel_indices"] != timing["slide_out"]["cel_indices"][::-1]:
            raise ValueError("Slide bridge does not reverse smoothly")
        if timing["run"]["cel_indices"][0] != timing["slide_in"]["cel_indices"][-1]:
            raise ValueError("Belly slide entry/run seam changed")
    return dict(atlas=[2048, 2048], side=5, facings=2, clips=len(clips),
                idle_sx=1, idle_sy=1, locomotion_bounce=0, max_sleep_breathing=.006)


def compile_character(kind, manifest):
    character = manifest["characters"][kind]
    native = contract(character, manifest)
    inspect_existing(kind, character, native)
    cels, groups, registration = load_character(kind, manifest)
    clips, timing, ratio, baseline, rest = tracks(kind, cels, groups, character, native)
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{slot: [tiny] for slot in SLOTS}}
    dimensions = [im.size for im in (*cels, tiny)]
    texture_scale = next((1-step/32 for step in range(23)
        if (layout := _layout([tuple(max(1, round(n*(1-step/32))) for n in size)
                               for size in dimensions], ATLAS_SIDE**2))
        and max(layout[0]) <= ATLAS_SIDE), None)
    if texture_scale is None:
        raise ValueError("Whole-body cels exceed atlas budget")
    name = f"pc_buddy_{kind}"
    build, atlas, _ = _build(name, images, texture_scale, ATLAS_SIDE**2)
    build = world_build(build, images, ratio, atlas.size)
    world_images = {symbol: [SimpleNamespace(size=(im.width*(ratio if symbol == "body" else 1),
                                                   im.height*(ratio if symbol == "body" else 1)))
                              for im in frames] for symbol, frames in images.items()}
    animation, _, _, _ = _animation(name, world_images, clips, snap_bounds=True)
    if atlas.size != (ATLAS_SIDE, ATLAS_SIDE):
        square = Image.new("RGBA", (ATLAS_SIDE, ATLAS_SIDE))
        square.paste(atlas, (0, 0))
        atlas = square
    encoded = archive_bytes([("anim.bin", animation), ("build.bin", build),
                             ("atlas-0.tex", encode_ktex(atlas))])
    verification = verify_pack(kind, encoded, timing, character, groups, baseline, rest)
    report = dict(bytes=len(encoded), sha256=sha256(encoded).hexdigest(),
                  native_height=character["world_height"], clip_count=len(timing),
                  special_clips=character["special_clips"],
                  walk_cel_fps=timing["walk"]["effective_cel_fps"],
                  run_cel_fps=timing["run"]["effective_cel_fps"],
                  registration=registration, verification=verification)
    return encoded, report, (kind, cels, groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--walks-only", action="store_true")
    parser.add_argument("--inspect-only", action="store_true")
    parser.add_argument("--characters", nargs="+", choices=KINDS,
                        help="Limit inspection or compilation to these characters")
    parser.add_argument("--repeat", type=int, choices=(1, 2), default=2)
    parser.add_argument("--twice", action="store_true", help="Require byte-identical independent compilations")
    args = parser.parse_args()
    if args.twice:
        args.repeat = 2
    manifest = json.loads(MANIFEST.read_text())
    sheet = Path("/tmp/batch5-16cel-sheet.webp")
    if args.walks_only or args.inspect_only:
        characters = [(kind, *load_character(kind, manifest, args.walks_only)[:2])
                      for kind in args.characters or KINDS]
        contact_sheet(characters, sheet, args.walks_only)
    else:
        reports, characters = {}, []
        # Compile every bank twice before replacing any archive.
        packages = {}
        for kind in args.characters or KINDS:
            encoded, report, character = compile_character(kind, manifest)
            for _ in range(args.repeat-1):
                repeated, _, _ = compile_character(kind, manifest)
                if encoded != repeated:
                    raise ValueError(f"{kind}: independent compilations differ")
            report["byte_identical"] = args.repeat == 2
            packages[kind], reports[kind] = encoded, report
            characters.append(character)
            print(kind, json.dumps(report), flush=True)
        for kind, encoded in packages.items():
            output = ROOT / f"anim/pc_buddy_{kind}.zip"
            with tempfile.TemporaryDirectory(prefix="pc-batch5-build-", dir=output.parent) as folder:
                staged = Path(folder)/output.name
                staged.write_bytes(encoded)
                staged.replace(output)
        # A targeted rebuild must not rewrite shared manifest/report files.
        if not args.characters:
            manifest["compilation"] = reports
            MANIFEST.write_text(json.dumps(manifest, indent=2)+"\n")
        contact_sheet(characters, sheet)
    print("Contact sheet:", sheet, sheet.stat().st_size, "bytes", flush=True)


if __name__ == "__main__":
    main()
