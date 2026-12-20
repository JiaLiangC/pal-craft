#!/usr/bin/env python3
"""Deterministically compile only Batch 3 whole-body banks and hound signature."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi
from pathlib import Path
from struct import unpack_from
import tempfile
from types import SimpleNamespace
from zipfile import ZipFile

from PIL import Image

from build_handdrawn_batch2 import (archive_bytes, contact_sheet, read_animations,
                                   read_build, world_build)
from build_handdrawn_flagship import crop, held, resize
from build_world import ident
from dxt5 import encode_ktex
from petanim import catalog
from petanim.encoder import _animation, _build, _layout

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/art/batch3-handdrawn.json"
KINDS = ("frostfirehound", "spider_warrior", "leif", "moonmoth")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half", "lid", "lids", "eyelids")
CEL_HEIGHT = 300
ATLAS_SIDE = 2048


def load_character(kind, manifest, walks_only=False):
    character = manifest["characters"][kind]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    if master_hash != character["master_sha256"]:
        raise ValueError(f"{kind}: canonical original changed")
    with Image.open(master) as source:
        original, _ = crop(source)
    cels, groups, registration = [resize(original, CEL_HEIGHT/original.height)], {}, {}
    walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
    walk_hash = sha256(walk.read_bytes()).hexdigest()
    for action in (("walk",) if walks_only else ("walk", "skill", "states")):
        path = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        with Image.open(path) as source:
            sheet, info = source.copy(), source.info
        count = 8 if action == "states" else 16
        if sheet.mode != "RGBA" or sheet.size != (1024, count//4*256):
            raise ValueError(f"{path}: expected fixed RGBA grid")
        if (info.get("pc_master_sha256") != master_hash
                or info.get("pc_model") != "gpt-image-2.6-flare"
                or info.get("pc_quality") != "high" or info.get("pc_style") != "dst-woodcut"
                or info.get("pc_action") != action):
            raise ValueError(f"{path}: reference/model/quality/style/action lock violated")
        if action != "walk" and info.get("pc_walk_sha256") != walk_hash:
            raise ValueError(f"{path}: stale dual-reference walk")
        cells, boxes = [], []
        for index in range(count):
            x, y = index % 4*256, index // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36 or box[3] != 216:
                raise ValueError(f"{path}: cel {index} lost margin / baseline: {box}")
            if (action != "states" or index < 5) and not (
                    .98*character["registration_height"] <= cell.height <= character["registration_height"]):
                raise ValueError(f"{path}: upright cel {index} shrank")
            cells.append(cell)
            boxes.append(box)
        if len({(cell.size, sha256(cell.tobytes()).digest()) for cell in cells}) != count:
            raise ValueError(f"{path}: repeated static cels")
        groups[action] = []
        for index, cell in enumerate(cells):
            reference_height = cells[0].height if action == "states" and index >= 5 else cell.height
            groups[action].append(len(cels))
            cels.append(resize(cell, CEL_HEIGHT/reference_height))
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
    rest = 0 if character["idle_source"] == "master" else states[0]
    definitions = {
        "idle": (30, [rest]*50), "walk": (30, stride24), "run": (30, stride18),
        "work": (30, work),
        "attack": (30, attack20 if kind in ("frostfirehound", "moonmoth") else attack24),
        "cast": (30, attack24), "guard": (30, [states[3]]*24),
        "hit": (24, [states[4]]*8), "frozen": (30, [states[3]]),
        "sleep_pre": (20, [rest]*3+[states[5]]*6+[states[6]]*3),
        "sleep_loop": (8, [states[6]]*15),
        "sleep_pst": (20, [states[6]]*3+[states[5]]*6+[rest]*3),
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
    if kind == "frostfirehound":
        signature = catalog.SIGNATURES[kind]
        indices = held(strike, [2, 2, 2, 1, 1]+[1]*5+[3, 2, 2, 3, 2, 3])
        definitions[signature["clip"]] = (signature["fps"], indices)
        contacts[signature["clip"]] = signature["markers"][1][0]
        if len(indices) != signature["frames"] or any(indices.count(strike[i]) != 1 for i in range(5, 10)):
            raise ValueError("Changed 28-frame signature or 40 FPS one-on-one smears")
    for name, frame in contacts.items():
        if definitions[name][1].index(strike[10]) != frame:
            raise ValueError(f"{kind}/{name}: impact cel 10 lost native frame {frame}")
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
    if kind == "frostfirehound":
        timing["sig_pounce"].update(markers=list(signature["markers"]), fast_fps=40,
            fast_frames=[definitions["sig_pounce"][1].index(strike[i]) for i in range(5, 10)])
    return clips, timing, ratio, baseline, rest


def verify_pack(kind, data, timing, character, groups, baseline, rest):
    """Read back native build records as part of deterministic compilation."""
    with ZipFile(BytesIO(data)) as archive:
        if archive.namelist() != ["anim.bin", "build.bin", "atlas-0.tex"]:
            raise ValueError("Unexpected package members")
        texture = archive.read("atlas-0.tex")
        if texture[:4] != b"KTEX" or unpack_from("<HH", texture, 8) != (ATLAS_SIDE, ATLAS_SIDE):
            raise ValueError("Expected exact 2048x2048 atlas")
        build_name, symbols, _ = read_build(archive.read("build.bin"))
        clips = read_animations(archive.read("anim.bin"))
    expected_symbols = {ident(name) for name in (*SLOTS, "body")}
    if set(clips) != set(timing) or build_name != f"pc_buddy_{kind}" or set(symbols) != expected_symbols:
        raise ValueError("Changed clip set, build name or symbol layers")
    body_build = symbols[ident("body")]
    if set(body_build) != set(range(41)):
        raise ValueError("Missing canonical original or painted cels")
    upright = [0]+groups["walk"]+groups["skill"]+groups["states"][:5]
    if any(body_build[index]["height"] != character["world_height"] for index in upright):
        raise ValueError("BILD height changed native world scale")
    if any(set(symbols[ident(slot)]) != {0} for slot in SLOTS):
        raise ValueError("Invalid invisible slot frames")
    for name, clip in clips.items():
        info = timing[name]
        if (clip["facing"] != 5 or clip["bank"] != ident(f"pc_buddy_{kind}")
                or clip["fps"] != info["fps"] or len(clip["frames"]) != info["frames"]):
            raise ValueError(f"{kind}/{name}: direction/bank/clock mismatch")
        body_rows = []
        for frame, (_, rows) in enumerate(clip["frames"]):
            if (len(rows) != len(expected_symbols) or {row[0] for row in rows} != expected_symbols
                    or any(row[0] != row[2] for row in rows)):
                raise ValueError(f"{kind}/{name}: invalid slot/lid layers")
            body = next(row for row in rows if row[0] == ident("body"))
            if body[1] != info["cel_indices"][frame]:
                raise ValueError("Emitted cel exposure mismatch")
            if body[3:6] != (1.0, 0.0, 0.0) or body[7] != 0.0:
                raise ValueError("Body rotated or moved horizontally")
            if name == "sleep_loop":
                if not 1.0 <= body[6] <= 1.0060001:
                    raise ValueError("Sleep breathing exceeds 0.006")
            elif body[6] != 1.0:
                raise ValueError("Procedural stretch outside sleep")
            foot = body[8]+body_build[body[1]]["height"]*body[6]/2
            if abs(foot-baseline) > .0001:
                raise ValueError("Ground/hover baseline moved")
            body_rows.append(body)
        if name == "idle":
            if any(body != body_rows[0] for body in body_rows) or body_rows[0][1] != rest:
                raise ValueError("Idle wobble or changed canonical right-facing cel")
            if clip["frames"][0][0][3] != character["world_height"]:
                raise ValueError("Native world height changed")
        if name in ("walk", "run") and len({row[8] for row in body_rows}) != 1:
            raise ValueError("Locomotion vertical bounce")
        if "impact" in info and name != "guard":
            if info["cel_indices"].index(groups["skill"][10]) != info["impact"]:
                raise ValueError("Emitted impact shifted")
    return dict(atlas=[ATLAS_SIDE, ATLAS_SIDE], facing=5, facings=2, idle_cel=rest,
                idle_sx=1.0, idle_sy=1.0, locomotion_bounce=0.0,
                max_sleep_breathing=.006, baseline=baseline, verified_clips=len(clips))


def compile_character(kind, manifest, output):
    cels, groups, registration = load_character(kind, manifest)
    character = manifest["characters"][kind]
    clips, timing, ratio, baseline, rest = tracks(kind, cels, groups, character)
    # Alpha=1 retains valid native slots while remaining visually invisible.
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
    verification = verify_pack(kind, encoded, timing, character, groups, baseline, rest)
    packages = {f"{name}.zip": encoded}
    signature_report = None
    if kind == "frostfirehound":
        signature_animation, _, _, _ = _animation(name, world_images,
            [clip for clip in clips if clip[0] == "sig_pounce"], snap_bounds=True)
        sig_data = archive_bytes([("anim.bin", signature_animation)])
        sig_clips = read_animations(signature_animation)
        if sig_clips != {"sig_pounce": read_animations(animation)["sig_pounce"]}:
            raise ValueError("Signature compatibility pack differs from body bank")
        if sig_data != archive_bytes([("anim.bin", signature_animation)]):
            raise ValueError("Non-deterministic signature archive")
        packages["pc_sig_frostfirehound.zip"] = sig_data
        signature_report = dict(pack="pc_sig_frostfirehound.zip", bytes=len(sig_data),
            sha256=sha256(sig_data).hexdigest(), package="anim_only", bank=name,
            fps=40, frames=28, impact=13, fast_fps=40)
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pc-batch3-build-", dir=output) as folder:
        for filename, data in packages.items():
            target = Path(folder)/filename
            target.write_bytes(data)
            target.replace(output/filename)
    report = dict(bank=name, bytes=len(encoded), sha256=sha256(encoded).hexdigest(),
        world_height=character["world_height"], native_idle_bounds=character["native_idle_bounds"],
        native_pack_sha256=character["native_pack_sha256"],
        original_sha256=character["master_sha256"], original_bank_cel=0, **stats,
        frames=frame_count, elements=elements, max_elements=peak,
        body_cels=len(cels), timing=timing, registration=registration, verification=verification)
    if signature_report:
        report["signature"] = signature_report
    print(kind, json.dumps({key: report[key] for key in ("bytes", "sha256", "world_height", "verification")}), flush=True)
    return report, (kind, cels, groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    parser.add_argument("--sheet", type=Path, default=Path("/tmp/batch3-16cel-sheet.webp"))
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
