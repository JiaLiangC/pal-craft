#!/usr/bin/env python3
"""Compile the four Batch 6 whole-body banks against captured native contracts."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi
from pathlib import Path
import re
from struct import unpack_from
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
MANIFEST = ROOT / "tools/art/batch6-handdrawn.json"
KINDS = ("crow", "lavae", "saladmander", "cave_bat")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half", "lid", "lids", "eyelids")
CEL_HEIGHT = 300
ATLAS_SIDE = 2048
MODEL = "gpt-image-2.6-sunburst"


def capture_native(manifest):
    """One-time pre-overwrite measurement of all existing ZIP clip tables."""
    runtime = catalog.RUNTIME.read_text()
    for kind in KINDS:
        character = manifest["characters"][kind]
        if "native_clips" in character:
            raise ValueError(f"{kind}: native snapshot already exists; refusing replacement")
        source = ROOT / f"anim/pc_buddy_{kind}.zip"
        with ZipFile(source) as archive:
            clips = read_animations(archive.read("anim.bin"))
        line = next(line for line in runtime.splitlines()
                    if re.match(rf"\s*{kind}\s*=", line))
        impacts = {name: int(frame) for name, frame in
                   re.findall(r"(\w+)=\{frames=\d+,(?:fps=\d+,)?impact=(\d+)", line)}
        native = {name: dict(frames=len(clip["frames"]), fps=clip["fps"],
                            facing=clip["facing"],
                            **(dict(impact=impacts[name]) if name in impacts else {}))
                  for name, clip in clips.items()}
        if {name: (v["frames"], v["fps"]) for name,v in native.items()} != catalog.timing(kind):
            raise ValueError(f"{kind}: native ZIP disagrees with current timing catalog")
        bounds = list(clips["idle"]["frames"][0][0])
        master = ROOT / "art_raw" / character["master"]
        character.update(master_sha256=sha256(master.read_bytes()).hexdigest(),
            native_pack_sha256=sha256(source.read_bytes()).hexdigest(),
            world_height=bounds[3], native_idle_bounds=bounds, native_clips=native)
        print(kind, json.dumps(dict(height=bounds[3], clips=native)), flush=True)
    MANIFEST.write_text(json.dumps(manifest, indent=2)+"\n")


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
    if not walks_only and character.get("approved_walk_sha256") != walk_hash:
        raise ValueError(f"{kind}: missing or stale approved walk")
    for action in (("walk",) if walks_only else ("walk", "skill", "states")):
        path = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        with Image.open(path) as source:
            sheet, info = source.copy(), source.info
        count = 8 if action == "states" else 16
        if sheet.mode != "RGBA" or sheet.size != (1024, count//4*256):
            raise ValueError(f"{path}: expected fixed transparent RGBA grid")
        expected = dict(pc_model=MODEL, pc_quality="high", pc_style="dst-woodcut",
                        pc_background="transparent", pc_trim="false", pc_square="false",
                        pc_master_sha256=master_hash, pc_action=action)
        if action != "walk":
            expected["pc_walk_sha256"] = walk_hash
        if any(info.get(key) != value for key,value in expected.items()):
            raise ValueError(f"{path}: reference/model/quality/grid lock violated")
        cells, boxes = [], []
        for index in range(count):
            x, y = index % 4*256, index // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36 or box[3] != 216:
                raise ValueError(f"{path}: cel {index} lost margin or baseline: {box}")
            if (action != "states" or index < 5) and not (
                    .98*character["registration_height"] <= cell.height <= character["registration_height"]):
                raise ValueError(f"{path}: upright cel {index} shrank")
            cells.append(cell)
            boxes.append(box)
        if len({(cell.size, sha256(cell.tobytes()).digest()) for cell in cells}) != count:
            raise ValueError(f"{path}: repeated static drawings")
        groups[action] = []
        for index, cell in enumerate(cells):
            reference = cells[0].height if action == "states" and index >= 5 else cell.height
            groups[action].append(len(cels))
            cels.append(resize(cell, CEL_HEIGHT/reference))
        registration[action] = dict(sha256=sha256(path.read_bytes()).hexdigest(),
            unique_cels=count, cell_alpha_bounds=boxes,
            min_margin=min(min(l,t,256-r,256-b) for l,t,r,b in boxes), model=MODEL,
            refs=[character["master"]]+([str(walk.relative_to(ROOT/"art_raw"))] if action != "walk" else []))
    return cels, groups, registration


def tracks(kind, cels, groups, character):
    walk, strike, states = (groups[name] for name in ("walk", "skill", "states"))
    rest = states[0]
    attack24 = held(strike, [2,2]+[1]*8+[2]*6)
    attack20 = held(strike, [1]*10+[2,2,2,2,1,1])
    work = held(strike, [2]*5+[1]*5+[3,2,3,2,3,2])
    sequences = dict(idle=[rest]*50, walk=held(walk, [2,1]*8),
        run=held(walk, [2]+[1]*7+[2]+[1]*7), work=work,
        attack=attack20 if character["native_clips"]["attack"]["frames"] == 20 else attack24,
        hit=[states[4]]*8, frozen=[states[2]], guard=[states[3]]*24,
        cast=attack24, sleep_pre=[rest]*3+[states[5]]*6+[states[6]]*3,
        sleep_loop=[states[6]]*15, sleep_pst=[states[6]]*3+[states[5]]*6+[rest]*3,
        death=[states[4]]*3+[states[5]]*4+[states[7]]*8)
    if "pick" in character["native_clips"]:
        sequences["pick"] = work
    if set(sequences) != set(character["native_clips"]):
        raise ValueError(f"{kind}: changed native clip set")
    height = character["world_height"]
    baseline = character["native_idle_bounds"][1]+height/2
    ratio = height/CEL_HEIGHT
    positions = ((0,-.55),(-.1,-.5),(.1,-.85),(.2,-.5),(.3,-.15),
                 (-.1,-.5),(-.1,-.5),(0,-.65),(0,-.65),(0,-.65))
    clips, timing = [], {}
    for name, native in character["native_clips"].items():
        indices, fps = sequences[name], native["fps"]
        if len(indices) != native["frames"] or native["facing"] != 5:
            raise ValueError(f"{kind}/{name}: changed native timing/facing")
        if "impact" in native and name != "guard" and indices.index(strike[10]) != native["impact"]:
            raise ValueError(f"{kind}/{name}: impact cel 10 shifted")
        frames = []
        for frame,index in enumerate(indices):
            sy = 1.0 + (.006*(1-cos(2*pi*frame/len(indices)))/2 if name == "sleep_loop" else 0)
            cel_height = cels[index].height*ratio
            elements = [(slot,0,slot,(1,0,0,1,x*height,baseline+y*height))
                        for slot,(x,y) in zip(SLOTS,positions)]
            elements.append(("body",index,"body",(1,0,0,sy,0,baseline-cel_height*sy/2)))
            frames.append(elements)
        clips.append((name,5,fps,frames))
        exposures = 1+sum(a != b for a,b in zip(indices,indices[1:]))
        timing[name] = dict(**native, unique_cels=len(set(indices)),
            effective_cel_fps=exposures*fps/len(indices), cel_indices=indices)
    return clips,timing,ratio,baseline,rest


def verify_pack(kind, data, timing, character, groups, baseline, rest):
    """Read back native records as part of compilation; invokes no test suite."""
    with ZipFile(BytesIO(data)) as archive:
        if archive.namelist() != ["anim.bin","build.bin","atlas-0.tex"]:
            raise ValueError("Unexpected package members")
        texture = archive.read("atlas-0.tex")
        if texture[:4] != b"KTEX" or unpack_from("<HH",texture,8) != (ATLAS_SIDE,ATLAS_SIDE):
            raise ValueError("Expected exact 2048x2048 atlas")
        build_name,symbols,_ = read_build(archive.read("build.bin"))
        clips = read_animations(archive.read("anim.bin"))
    if (build_name != f"pc_buddy_{kind}" or set(clips) != set(character["native_clips"])
            or set(symbols) != {ident(n) for n in (*SLOTS,"body")}):
        raise ValueError("Native clip/symbol contract changed")
    if any(set(symbols[ident(slot)]) != {0} for slot in SLOTS):
        raise ValueError("Invalid invisible attachment/lid frames")
    bodies = symbols[ident("body")]
    if set(bodies) != set(range(41)):
        raise ValueError("Missing canonical original or painted cels")
    if any(bodies[i]["height"] != character["world_height"]
           for i in [0]+groups["walk"]+groups["skill"]+groups["states"][:5]):
        raise ValueError("Native world height changed")
    for name,clip in clips.items():
        info = timing[name]
        if (len(clip["frames"]) != info["frames"] or clip["fps"] != info["fps"] or clip["facing"] != 5):
            raise ValueError("Emitted native timing/facing changed")
        body_rows = []
        for frame,(_,rows) in enumerate(clip["frames"]):
            if len(rows) != 11 or {r[0] for r in rows} != set(symbols):
                raise ValueError("Missing body/attachment/lid layers")
            body = next(r for r in rows if r[0] == ident("body"))
            if body[1] != info["cel_indices"][frame] or body[3:6] != (1.,0.,0.) or body[7] != 0:
                raise ValueError("Emitted exposure/rigid unit transform changed")
            if not (1 <= body[6] <= 1.0060001) or (name != "sleep_loop" and body[6] != 1):
                raise ValueError("Procedural stretch outside sleep breathing limit")
            if abs(body[8]+bodies[body[1]]["height"]*body[6]/2-baseline) > .0001:
                raise ValueError("Ground/hover baseline moved")
            body_rows.append(body)
        if name == "idle" and (any(row != body_rows[0] for row in body_rows) or body_rows[0][1] != rest):
            raise ValueError("Idle must lock one canonical right-facing cel")
        if name == "idle" and clip["frames"][0][0][3] != character["world_height"]:
            raise ValueError("Native idle height changed")
        if name in ("walk","run") and len({row[8] for row in body_rows}) != 1:
            raise ValueError("Procedural locomotion bounce")
    return dict(atlas=[2048,2048],side=5,facings=2,idle_cel=rest,idle_sx=1.,idle_sy=1.,
                locomotion_bounce=0.,max_sleep_breathing=.006,clips=len(clips))


def compile_character(kind, manifest):
    cels,groups,registration = load_character(kind,manifest)
    character = manifest["characters"][kind]
    clips,timing,ratio,baseline,rest = tracks(kind,cels,groups,character)
    tiny = Image.new("RGBA",(1,1),(0,0,0,1))
    images = {"body":cels,**{name:[tiny] for name in SLOTS}}
    dimensions = [im.size for im in (*cels,tiny)]
    texture_scale = next((1-step/32 for step in range(23)
        if (layout := _layout([tuple(max(1,round(n*(1-step/32))) for n in size)
                              for size in dimensions],ATLAS_SIDE**2))
        and max(layout[0]) <= ATLAS_SIDE),None)
    if texture_scale is None:
        raise ValueError("Whole-body cels cannot fit bounded atlas")
    name = f"pc_buddy_{kind}"
    build,atlas,stats = _build(name,images,texture_scale,ATLAS_SIDE**2)
    if max(atlas.size) > ATLAS_SIDE:
        raise ValueError("Atlas exceeds 2048")
    build = world_build(build,images,ratio,atlas.size)
    world_images = {symbol:[SimpleNamespace(size=(im.width*(ratio if symbol == "body" else 1),
        im.height*(ratio if symbol == "body" else 1))) for im in frames] for symbol,frames in images.items()}
    animation,_,_,_ = _animation(name,world_images,clips,snap_bounds=True)
    if atlas.size != (ATLAS_SIDE,ATLAS_SIDE):
        square = Image.new("RGBA",(ATLAS_SIDE,ATLAS_SIDE))
        square.paste(atlas,(0,0))
        atlas = square
    encoded = archive_bytes([("anim.bin",animation),("build.bin",build),("atlas-0.tex",encode_ktex(atlas))])
    verification = verify_pack(kind,encoded,timing,character,groups,baseline,rest)
    return encoded,dict(bytes=len(encoded),sha256=sha256(encoded).hexdigest(),
        native_height=character["world_height"],clip_count=len(clips),
        walk_cel_fps=timing["walk"]["effective_cel_fps"],
        run_cel_fps=timing["run"]["effective_cel_fps"],
        timing=timing,registration=registration,verification=verification),(kind,cels,groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture-native",action="store_true")
    parser.add_argument("--walks-only",action="store_true")
    parser.add_argument("--sheet-only",action="store_true")
    parser.add_argument("--twice",action="store_true",help="Compile twice and compare every ZIP byte")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    if args.capture_native:
        capture_native(manifest)
        return
    if any(catalog.directions()[kind] != 2 for kind in KINDS):
        raise ValueError("Batch 6 must retain native two-facing banks")
    characters = []
    for kind in KINDS:
        if args.walks_only or args.sheet_only:
            cels,groups,_ = load_character(kind,manifest,args.walks_only)
            characters.append((kind,cels,groups))
            continue
        encoded,report,character = compile_character(kind,manifest)
        if args.twice:
            second,_,_ = compile_character(kind,manifest)
            if encoded != second:
                raise ValueError(f"{kind}: two independent compiles differ")
            report["byte_identical"] = True
            report["second_compile_sha256"] = sha256(second).hexdigest()
        (ROOT/f"anim/pc_buddy_{kind}.zip").write_bytes(encoded)
        summary = {key: report[key] for key in (
            "bytes", "sha256", "native_height", "clip_count", "walk_cel_fps",
            "run_cel_fps", "verification")}
        summary["min_registered_margin"] = min(
            action["min_margin"] for action in report["registration"].values())
        if args.twice:
            summary.update(byte_identical=report["byte_identical"],
                           second_compile_sha256=report["second_compile_sha256"])
        print(kind,json.dumps(summary),flush=True)
        characters.append(character)
    sheet = Path("/tmp/batch6-16cel-sheet.webp")
    contact_sheet(characters,sheet,args.walks_only)
    print("Contact sheet:",sheet,sheet.stat().st_size,"bytes",flush=True)


if __name__ == "__main__":
    main()
