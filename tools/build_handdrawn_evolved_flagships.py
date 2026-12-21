#!/usr/bin/env python3
"""Compile only the five evolved flagship banks; never run game/tests or FX builds."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi
from pathlib import Path
import re
from struct import pack, unpack, unpack_from
import sys
from types import SimpleNamespace
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFont

sys.dont_write_bytecode = True
from build_handdrawn_batch2 import archive_bytes, read_animations, read_build, world_build
from build_handdrawn_flagship import crop, held, resize
from build_world import ident
from dxt5 import encode_ktex
from petanim import catalog
from petanim.encoder import _animation, _build, _layout

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/art/evolved-flagship-handdrawn.json"
SHEET = Path("/tmp/wave11c-evolved-sheet.webp")
MODEL = "gpt-image-2.6-sunburst"
KINDS = ("hound_pack_leader", "firehound_hearth_chef", "icehound_frost_inspector",
         "beefalo_caravan_leader", "bee_holy_honey_healer")
ACTIVE_KINDS = ("bee_holy_honey_healer",)
CEL_HEIGHT = 224
ATLAS_SIDE = 2048
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half", "lid", "lids", "eyelids")


def sheet_path(kind, action):
    return ROOT / f"art_raw/pets_hd/evo_{kind}_{action}.png"


def native_float(value):
    return unpack("<f", pack("<f", value))[0]


def native_records(path):
    """Read every old directional record before reducing to native two-faced side=5."""
    with ZipFile(path) as archive:
        data = archive.read("anim.bin")
    if data[:8] != b"ANIM\x04\x00\x00\x00":
        raise ValueError(f"{path}: expected ANIM v4")
    position, records = 24, []
    for _ in range(unpack_from("<I", data, 20)[0]):
        length = unpack_from("<I", data, position)[0]
        position += 4
        name = data[position:position+length].decode()
        position += length
        facing, _, fps, count = unpack_from("<BIfI", data, position)
        position += 13
        bounds = list(unpack_from("<4f", data, position))
        for _ in range(count):
            events, elements = unpack_from("<II", data, position+16)
            position += 24+events*4+elements*40
        records.append(dict(name=name, facing=facing, fps=fps, frames=count,
                            **(dict(bounds=bounds) if name == "idle" else {})))
    return records


def capture_native(manifest):
    runtime = catalog.RUNTIME.read_text()
    for kind, character in manifest["characters"].items():
        if "native_clips" in character:
            raise ValueError(f"{kind}: refusing to overwrite the original native snapshot")
        path = ROOT / f"anim/pc_buddy_{kind}.zip"
        base_path = ROOT / f"anim/pc_buddy_{character['base']}.zip"
        original, base = native_records(path), native_records(base_path)
        native = {r["name"]: {k: r[k] for k in ("frames", "fps", "facing")}
                  for r in original if r["facing"] == 5}
        line = next(line for line in runtime.splitlines()
                    if re.match(rf"\s*{character['base']}\s*=", line))
        impacts = {name: int(frame) for name, frame in
                   re.findall(r"(\w+)=\{frames=\d+,(?:fps=\d+,)?impact=(\d+)", line)}
        for record in base:
            if record["facing"] != 5:
                raise ValueError("Expected already-upgraded side=5 base bank")
            values = {key: record[key] for key in ("frames", "fps", "facing")}
            if record["name"] in native and native[record["name"]] != values:
                raise ValueError(f"{kind}: evolved/base timing conflict")
            native[record["name"]] = values
        for name, values in native.items():
            if name in impacts:
                values["impact"] = impacts[name]
            elif name in ("primary", "secondary"):
                values["impact"] = values["frames"]//2
        bounds = next(r["bounds"] for r in original if r["name"] == "idle" and r["facing"] == 5)
        character.update(native_pack_sha256=sha256(path.read_bytes()).hexdigest(),
            base_pack_sha256=sha256(base_path.read_bytes()).hexdigest(),
            master_sha256=sha256((ROOT/"art_raw"/character["master"]).read_bytes()).hexdigest(),
            native_records=original, base_records=base, native_idle_bounds=bounds,
            world_height=bounds[3], native_clips=native)
        if character.get("signature"):
            with ZipFile(base_path) as archive:
                clip = read_animations(archive.read("anim.bin"))[character["signature"]]
            sequence = [next(row[1] for row in rows if row[0] == ident("body"))
                        for _, rows in clip["frames"]]
            order = list(dict.fromkeys(sequence))
            if len(order) != 16:
                raise ValueError("Base signature is not a complete 16-cel signature")
            character["signature_exposures"] = [order.index(index) for index in sequence]
            character["signature_markers"] = list(catalog.SIGNATURES[character["base"]]["markers"])
            if character["signature_exposures"].index(10) != native[character["signature"]]["impact"]:
                raise ValueError("Base signature impact is not painted cel 10")
        print(kind, json.dumps(dict(height=bounds[3], clips=native)), flush=True)
    MANIFEST.write_text(json.dumps(manifest, indent=2)+"\n")


def load_character(kind, character, walks_only=False):
    master = ROOT / "art_raw" / character["master"]
    if sha256(master.read_bytes()).hexdigest() != character["master_sha256"]:
        raise ValueError(f"{kind}: master changed")
    with Image.open(master) as source:
        original, _ = crop(source)
    cels = [resize(original, CEL_HEIGHT/original.height)]
    groups, registration = {}, {}
    walk_hash = sha256(sheet_path(kind, "walk").read_bytes()).hexdigest()
    if not walks_only and walk_hash != character.get("approved_walk_sha256"):
        raise ValueError(f"{kind}: missing exact approved walk")
    actions = ["walk"] if walks_only else ["walk", "skill", "states"] + (
        [character["signature"]] if character.get("signature") else [])
    for action in actions:
        path = sheet_path(kind, action)
        with Image.open(path) as source:
            sheet, info = source.copy(), source.info
        expected = dict(pc_model=MODEL, pc_quality="high", pc_complexity="high",
            pc_background="transparent", pc_style="dst-woodcut", pc_trim="false",
            pc_square="false", pc_action=action, pc_master_sha256=character["master_sha256"])
        if action != "walk":
            expected["pc_walk_sha256"] = walk_hash
        if (sheet.mode != "RGBA" or sheet.size != (1024, 1024)
                or any(info.get(key) != value for key, value in expected.items())):
            raise ValueError(f"{path}: fixed-grid / model / identity anchor lock violated")
        cells, boxes = [], []
        for index in range(16):
            x, y = index % 4*256, index // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36 or box[3] != 216:
                raise ValueError(f"{path}: cel {index} clipped / margin / baseline lost: {box}")
            cells.append(cell)
            boxes.append(box)
        if len({(c.size, sha256(c.tobytes()).digest()) for c in cells}) != 16:
            raise ValueError(f"{path}: duplicate static cels")
        groups[action] = []
        for index, cell in enumerate(cells):
            # Locomotion is registered at one exact height/baseline. Actions and
            # prone states use one sheet scale, retaining their drawn anatomy.
            reference = cell.height if action == "walk" else cells[0].height
            groups[action].append(len(cels))
            cels.append(resize(cell, CEL_HEIGHT/reference))
        registration[action] = dict(source=str(path.relative_to(ROOT)),
            sha256=sha256(path.read_bytes()).hexdigest(), model=MODEL, unique_cels=16,
            refs=[character["master"]] + ([str(sheet_path(kind,"walk").relative_to(ROOT/"art_raw"))]
                                         if action != "walk" else []),
            cell_alpha_bounds=boxes, min_margin=min(min(l,t,256-r,256-b) for l,t,r,b in boxes))
    return cels, groups, registration


def tracks(kind, cels, groups, character):
    walk, strike, states = (groups[name] for name in ("walk", "skill", "states"))
    rest = states[0]
    stride24 = held(walk, [2,1]*8)
    stride18 = held(walk, [2]+[1]*7+[2]+[1]*7)
    # Two twelve-exposure strides alternate their omitted in-betweens, retaining
    # all sixteen drawings and a clean loop in beefalo's native 24/36 ticks.
    heavy_run = [walk[(frame*32//24+(frame >= 12)) % 16] for frame in range(24)]
    heavy_walk = held(heavy_run, [2,1]*12)
    attack24 = held(strike, [2,2]+[1]*8+[2]*6)
    attack20 = held(strike, [1]*10+[2,2,2,2,1,1])
    work = held(strike, [2]*5+[1]*5+[3,2,3,2,3,2])
    sequences = dict(idle=[rest]*50,
        walk=heavy_walk if character["base"] == "beefalo" else stride24,
        run=heavy_run if character["base"] == "beefalo" else stride18,
        work=work, attack=attack24 if character["base"] == "beefalo" else attack20,
        cast=attack24, guard=attack24 if character["base"] == "bee" else [states[3]]*24,
        hit=[states[4]]*8, frozen=[states[2]],
        sleep_pre=[rest]*3+[states[5]]*6+[states[6]]*3,
        sleep_loop=[states[6]]*15, sleep_pst=[states[6]]*3+[states[5]]*6+[rest]*3,
        death=[states[4]]*3+[states[5]]*4+[states[7]]*8)
    if character["base"] == "beefalo":
        sequences["haul"] = work
    if character["base"] == "bee":
        sequences.update(primary=attack20, secondary=attack24)
    if character.get("signature"):
        action = character["signature"]
        sequences[action] = [groups[action][index] for index in character["signature_exposures"]]
    if set(sequences) != set(character["native_clips"]):
        raise ValueError(f"{kind}: native clip name set changed")
    height = character["world_height"]
    baseline = character["native_idle_bounds"][1]+height/2
    ratio = height/CEL_HEIGHT
    positions = ((0,-.55),(-.1,-.5),(.1,-.85),(.2,-.5),(.3,-.15),
                 (-.1,-.5),(-.1,-.5),(0,-.65),(0,-.65),(0,-.65))
    clips, timing = [], {}
    for name, native in character["native_clips"].items():
        indices, fps = sequences[name], native["fps"]
        if len(indices) != native["frames"] or native["facing"] != 5:
            raise ValueError(f"{kind}/{name}: native timing changed")
        impact_group = groups[name] if name.startswith("sig_") else strike
        if "impact" in native and (name != "guard" or character["base"] == "bee"):
            if indices.index(impact_group[10]) != native["impact"]:
                raise ValueError(f"{kind}/{name}: zero-based impact shifted")
        frames = []
        for frame, index in enumerate(indices):
            sy = 1 + (.006*(1-cos(2*pi*frame/len(indices)))/2 if name == "sleep_loop" else 0)
            lift = 0
            if name == "sig_pounce" and index in impact_group[5:10]:
                lift = (.03,.10,.14,.10,.05)[impact_group.index(index)-5]*height
            elements = [(slot,0,slot,(1,0,0,1,x*height,baseline+y*height))
                        for slot,(x,y) in zip(SLOTS,positions)]
            cel_height = native_float(cels[index].height*ratio)
            elements.append(("body",index,"body",(1,0,0,sy,0,
                            native_float(baseline-cel_height*sy/2-lift))))
            frames.append(elements)
        clips.append((name,5,fps,frames))
        exposures = 1+sum(a != b for a,b in zip(indices,indices[1:]))
        timing[name] = dict(**native, cel_indices=indices, unique_cels=len(set(indices)),
                            effective_cel_fps=exposures*fps/len(indices))
    return clips, timing, ratio, baseline, rest


def inspect_compiled(kind, encoded, character, groups, timing, baseline, rest):
    """Read back this compilation's native records; this is not a test suite."""
    with ZipFile(BytesIO(encoded)) as archive:
        if archive.namelist() != ["anim.bin","build.bin","atlas-0.tex"]:
            raise ValueError("Unexpected members")
        name, symbols, _ = read_build(archive.read("build.bin"))
        clips = read_animations(archive.read("anim.bin"))
        texture = archive.read("atlas-0.tex")
    if (name != f"pc_buddy_{kind}" or set(clips) != set(timing)
            or set(symbols) != {ident(s) for s in (*SLOTS,"body")}
            or texture[:4] != b"KTEX" or unpack_from("<HH",texture,8) != (2048,2048)):
        raise ValueError("Compiled bank / symbol / clip / atlas contract changed")
    bodies = symbols[ident("body")]
    if len(bodies) != 1+16*len(groups):
        raise ValueError("Missing canonical master or whole-body cels")
    if any(bodies[i]["height"] != character["world_height"] for i in groups["walk"]+[rest]):
        raise ValueError("Native idle/locomotion world height changed")
    for clip_name, clip in clips.items():
        info = timing[clip_name]
        if (clip["facing"] != 5 or clip["bank"] != ident(name)
                or clip["fps"] != info["fps"] or len(clip["frames"]) != info["frames"]):
            raise ValueError("Compiled frame count / FPS / facing mismatch")
        body_rows = []
        for frame, (_, rows) in enumerate(clip["frames"]):
            if len(rows) != 11 or {row[0] for row in rows} != set(symbols):
                raise ValueError("Unexpected body or attachment layers")
            body = next(row for row in rows if row[0] == ident("body"))
            if (body[1] != info["cel_indices"][frame] or body[3:6] != (1.,0.,0.)
                    or body[7] != 0. or not 1 <= body[6] <= 1.0060001
                    or (clip_name != "sleep_loop" and body[6] != 1)):
                raise ValueError("Compiled exposure or unit body transform mismatch")
            foot = body[8]+bodies[body[1]]["height"]*body[6]/2
            if clip_name != "sig_pounce" and abs(foot-baseline) > .0001:
                raise ValueError("Compiled foot/hover baseline changed")
            body_rows.append(body)
        if clip_name == "idle" and (body_rows[0][1] != rest
                or any(row != body_rows[0] for row in body_rows)
                or clip["frames"][0][0][3] != character["world_height"]):
            raise ValueError("Idle canonical cel, height or no-wobble lock changed")
        if clip_name in ("walk","run") and len({row[8] for row in body_rows}) != 1:
            raise ValueError("Procedural locomotion bounce")
    if character.get("signature"):
        action = character["signature"]
        actual = [groups[action].index(i) for i in timing[action]["cel_indices"]]
        if actual != character["signature_exposures"]:
            raise ValueError("Signature timing no longer byte-for-frame matches base exposures")
        fast = range(6,10) if action == "sig_charge" else range(5,10)
        if any(actual.count(i) != 1 for i in fast):
            raise ValueError("Fast signature smear must be one-on-one at 40 FPS")
    return dict(atlas=[2048,2048], side=5, facings=2, idle_cel=rest,
                idle_sx=1., idle_sy=1., locomotion_bounce=0., max_sleep_breathing=.006)


def compile_character(kind, character):
    cels, groups, registration = load_character(kind, character)
    clips, timing, ratio, baseline, rest = tracks(kind,cels,groups,character)
    tiny = Image.new("RGBA",(1,1),(0,0,0,1))
    images = {"body":cels, **{slot:[tiny] for slot in SLOTS}}
    dimensions = [im.size for im in (*cels,tiny)]
    texture_scale = next((1-step/32 for step in range(23)
        if (layout := _layout([tuple(max(1,round(n*(1-step/32))) for n in size)
                              for size in dimensions], ATLAS_SIDE**2))
        and max(layout[0]) <= ATLAS_SIDE), None)
    if texture_scale is None:
        raise ValueError("Whole-body cels exceed bounded atlas")
    name = f"pc_buddy_{kind}"
    build, atlas, _ = _build(name,images,texture_scale,ATLAS_SIDE**2)
    if max(atlas.size) > ATLAS_SIDE:
        raise ValueError("Atlas exceeds 2048")
    build = world_build(build,images,ratio,atlas.size)
    # ANIM bounds must use the exact float32 geometry emitted into BILD. A
    # float64 roundoff at an eighth-pixel edge would otherwise expand the box.
    world_images = {symbol:[SimpleNamespace(size=(native_float(im.width*(ratio if symbol == "body" else 1)),
        native_float(im.height*(ratio if symbol == "body" else 1)))) for im in frames] for symbol,frames in images.items()}
    animation,_,_,_ = _animation(name,world_images,clips,snap_bounds=True)
    if atlas.size != (2048,2048):
        square = Image.new("RGBA",(2048,2048))
        square.paste(atlas,(0,0))
        atlas = square
    encoded = archive_bytes([("anim.bin",animation),("build.bin",build),("atlas-0.tex",encode_ktex(atlas))])
    verification = inspect_compiled(kind,encoded,character,groups,timing,baseline,rest)
    report = dict(bytes=len(encoded), sha256=sha256(encoded).hexdigest(),
        native_height=character["world_height"], clips=len(clips), timing=timing,
        registration=registration, verification=verification)
    return encoded, report, (kind,cels,groups)


def contact_sheet(characters):
    """One compact scratch artifact, including every cel and its original master."""
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",12)
    tile, panel, master_width, row_height = 86, 360, 190, 392
    columns = max(len(groups) for _,_,groups in characters)
    canvas = Image.new("RGB",(master_width+columns*panel,len(characters)*row_height+26),"#ded2bc")
    draw = ImageDraw.Draw(canvas)
    draw.text((8,6),"WAVE 11C | ORIGINAL MASTER / WALK / SKILL / STATES / SIGNATURE | RIGHT SIDE=5 | 16 CELS",font=font,fill="#30281d")
    for row,(kind,cels,groups) in enumerate(characters):
        top = 28+row*row_height
        draw.text((8,top),kind.replace("_"," "),font=font,fill="#30281d")
        master = cels[0].copy()
        master.thumbnail((master_width-12,270))
        canvas.paste(master,((master_width-master.width)//2,top+245-master.height),master)
        for column,(action,indices) in enumerate(groups.items()):
            left = master_width+column*panel
            draw.text((left+4,top+20),action+" / 16 hand-drawn cels",font=font,fill="#30281d")
            scale = min(70/max(cels[i].width for i in indices),68/max(cels[i].height for i in indices))
            for index,cel_index in enumerate(indices):
                x, y = left+(index%4)*tile, top+42+(index//4)*tile
                draw.text((x+2,y),f"{index:02d}"+(" HIT" if index == 10 and action != "walk" else ""),font=font,fill="#30281d")
                cel = resize(cels[cel_index],scale)
                canvas.paste(cel,(x+(tile-cel.width)//2,y+84-cel.height),cel)
    canvas.save(SHEET,"WEBP",quality=70,method=6)
    while SHEET.stat().st_size > 120_000:
        canvas = canvas.resize((round(canvas.width*.94),round(canvas.height*.94)),Image.Resampling.LANCZOS)
        canvas.save(SHEET,"WEBP",quality=70,method=6)
    print("CONTACT_SHEET",str(SHEET),SHEET.stat().st_size,"bytes",flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture-native",action="store_true")
    parser.add_argument("--walks-only",action="store_true")
    parser.add_argument("--sheet-only",action="store_true")
    parser.add_argument("--sheet-character",choices=ACTIVE_KINDS)
    parser.add_argument("--characters",nargs="+",choices=ACTIVE_KINDS)
    parser.add_argument("--twice",action="store_true",help="Compile each pack twice and compare every ZIP byte")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    if set(manifest["characters"]) != set(KINDS):
        parser.error("Manifest must contain exactly the five authorized evolved flagships")
    if args.capture_native:
        capture_native(manifest)
        return
    if args.sheet_character and not (args.sheet_only or args.walks_only):
        parser.error("--sheet-character is only for contact sheets")
    characters = []
    for kind,character in manifest["characters"].items():
        if kind not in ACTIVE_KINDS:
            continue
        if args.characters and kind not in args.characters:
            continue
        if args.sheet_character and args.sheet_character != kind:
            continue
        if args.walks_only or args.sheet_only:
            cels,groups,_ = load_character(kind,character,args.walks_only)
            characters.append((kind,cels,groups))
            continue
        encoded,report,art = compile_character(kind,character)
        if args.twice:
            second,_,_ = compile_character(kind,character)
            if encoded != second:
                raise ValueError(f"{kind}: nondeterministic ZIP bytes")
            report.update(byte_identical=True, second_compile_sha256=sha256(second).hexdigest())
        (ROOT/f"anim/pc_buddy_{kind}.zip").write_bytes(encoded)
        character["build_report"] = report
        characters.append(art)
        print(kind,json.dumps({key:report[key] for key in (
            "bytes","sha256","native_height","clips","byte_identical") if key in report}),flush=True)
    contact_sheet(characters)
    if not (args.walks_only or args.sheet_only):
        MANIFEST.write_text(json.dumps(manifest,indent=2)+"\n")


if __name__ == "__main__":
    main()
