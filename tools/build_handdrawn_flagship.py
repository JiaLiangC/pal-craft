#!/usr/bin/env python3
"""Compile reference-locked flagship cels without touching other species or FX."""
import argparse
from hashlib import sha256
import json
from math import pi, sin
from pathlib import Path
from statistics import median
from struct import unpack_from
import tempfile
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFont
from petanim import catalog
from petanim.encoder import _layout, encode

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/art/flagship-handdrawn.json"
KINDS = ("hound", "firehound", "icehound", "beefalo")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half")
LIDS = ("lid", "lids", "eyelids")
CEL_HEIGHT = 300


def crop(image):
    image = image.convert("RGBA")
    image.putalpha(image.getchannel("A").point(lambda a: a if a >= 12 else 0))
    box = image.getchannel("A").getbbox()
    if not box:
        raise ValueError("Empty character cel")
    return image.crop(box), box


def resize(image, ratio):
    return image.resize((max(1, round(image.width*ratio)), max(1, round(image.height*ratio))),
                        Image.Resampling.LANCZOS)


def load_character(kind, manifest):
    character = manifest["characters"][kind]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    original, _ = crop(Image.open(master))
    cels, groups, registration = [resize(original, CEL_HEIGHT/original.height)], {}, {}
    walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
    walk_hash = sha256(walk.read_bytes()).hexdigest()
    model, ratio = None, None
    for action in ("walk", character["skill"], "states"):
        path = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        sheet = Image.open(path)
        if sheet.info.get("pc_master_sha256") != master_hash:
            raise ValueError(f"{path}: stale canonical reference")
        if model is None:
            model = sheet.info.get("pc_model")
        if model not in ("gpt-image-2.6-flare", "gpt-image-2.6-sunburst") or sheet.info.get("pc_model") != model:
            raise ValueError(f"{path}: single-model lock violated")
        if action != "walk" and sheet.info.get("pc_walk_sha256") != walk_hash:
            raise ValueError(f"{path}: stale dual-reference walk anchor")
        count = 8 if action == "states" else 16
        if sheet.size != (1024, count//4*256) or sheet.mode != "RGBA":
            raise ValueError(f"{path}: expected fixed RGBA grid")
        cells, boxes = [], []
        for i in range(count):
            x, y = i % 4*256, i // 4*256
            cell, box = crop(sheet.crop((x, y, x+256, y+256)))
            if min(box[0], box[1], 256-box[2], 256-box[3]) < 36:
                raise ValueError(f"{path}: cel {i} margin below 14 percent: {box}")
            if box[3] != 216:
                raise ValueError(f"{path}: cel {i} lost the shared foot baseline")
            cells.append(cell)
            boxes.append(box)
        if len({sha256(cell.tobytes()).digest() for cell in cells}) != count:
            raise ValueError(f"{path}: repeated painted cels")
        if action == "walk":
            ratio = CEL_HEIGHT/median(cell.height for cell in cells)
        # Idle 0 anchors one uniform state scale; prone poses stay naturally low.
        sheet_ratio = CEL_HEIGHT/cells[0].height if action == "states" else ratio
        groups[action] = []
        for cell in cells:
            groups[action].append(len(cels))
            cels.append(resize(cell, sheet_ratio))
        registration[action] = dict(source=str(path.relative_to(ROOT)),
            sha256=sha256(path.read_bytes()).hexdigest(), model=model,
            refs=[character["master"]] + ([str(walk.relative_to(ROOT / "art_raw"))] if action != "walk" else []),
            source_size=list(sheet.size), unique_cels=count, cell_alpha_bounds=boxes,
            min_margin=min(min(l, t, 256-r, 256-b) for l, t, r, b in boxes),
            registered_sizes=[list(cels[i].size) for i in groups[action]])
    return cels, groups, registration, master_hash


def held(cels, durations):
    if len(cels) != len(durations) or any(type(n) is not int or n not in (1, 2, 3) for n in durations):
        raise ValueError("Painted cels require explicit one-, two- or three-frame exposures")
    return [cel for cel, duration in zip(cels, durations) for _ in range(duration)]


def tracks(kind, cels, groups, world_height):
    walk, states = groups["walk"], groups["states"]
    skill = catalog.SIGNATURES[kind]
    action = "charge" if kind == "beefalo" else "pounce"
    strike = groups[action]
    stride18 = held(walk, [2]+[1]*7+[2]+[1]*7)
    stride24 = held(walk, [2, 1]*8)
    work = held(strike, [2]*5+[1]*5+[3, 2, 2, 3, 2, 3])
    cast = held(strike, [2, 2]+[1]*8+[2]*6)
    attack = cast if kind == "beefalo" else held(strike, [1]*10+[2, 2, 2, 2, 1, 1])
    durations = ([2]*6+[1]*4+[3, 3, 3, 3, 2, 2] if kind == "beefalo" else
                 [2, 2, 2, 1, 1]+[1]*5+[3, 2, 2, 3, 2, 3])
    signature = held(strike, durations)
    # Two complete strides in 36 ticks; haul samples two cycles across 30 ticks.
    haul = [walk[(frame*32//30) % 16] for frame in range(30)]
    # Beefalo's canonical illustration is frontal. Retain it at body[0] while
    # playing the walk-anchored side idle, so no runtime pose turns front-on.
    rest = states[0] if kind == "beefalo" else 0
    definitions = {
        "idle": (30, [rest]*50),
        "walk": (30, stride18*2 if kind == "beefalo" else stride24),
        "run": (30, stride24 if kind == "beefalo" else stride18),
        "attack": (30, attack), "cast": (30, cast), "work": (30, work),
        "guard": (30, [states[3]]*24), "hit": (24, [states[4]]*8),
        "frozen": (30, [states[3]]),
        "sleep_pre": (20, [rest]*3+[states[5]]*6+[states[6]]*3),
        "sleep_loop": (8, [states[6]]*15),
        "sleep_pst": (20, [states[6]]*3+[states[5]]*6+[rest]*3),
        "death": (24, [states[4]]*3+[states[5]]*4+[states[7]]*8),
        skill["clip"]: (40, signature),
    }
    if kind == "beefalo":
        definitions["haul"] = (30, haul)
    for name, (count, fps) in catalog.timing(kind).items():
        if name not in definitions or len(definitions[name][1]) != count or definitions[name][0] != fps:
            raise ValueError(f"{kind}/{name}: changed native timing contract")
    if len(signature) != skill["frames"]:
        raise ValueError("Changed signature frame count")
    impacts = {"attack": len(attack)//2, "cast": 12, "work": 15,
               skill["clip"]: skill["markers"][1][0]}
    for name, frame in impacts.items():
        if definitions[name][1].index(strike[10]) != frame:
            raise ValueError(f"{kind}/{name}: painted cel 10 must first appear at F{frame}")
    fast_cels = range(6, 10) if kind == "beefalo" else range(5, 10)
    if any(signature.count(strike[i]) != 1 for i in fast_cels):
        raise ValueError("40 FPS smear drawings must each be exposed exactly once")
    scale = world_height/CEL_HEIGHT
    positions = ((0, -.55), (-.1, -.50), (.1, -.88), (.25, -.55), (.35, -.13),
                 (-.1, -.52), (-.1, -.52))
    clips, timing = [], {}
    for name, (fps, indices) in definitions.items():
        frames = []
        for frame, index in enumerate(indices):
            cel = cels[index]
            sy = 1.0
            if name == "sleep_loop":
                phase = frame / len(indices) * 2*pi
                sy += .006 * (1-sin(phase+pi/2)) / 2
            lift = 0
            if action == "pounce" and name in impacts and index in strike[5:10]:
                lift = (.03, .10, .14, .10, .05)[strike.index(index)-5]*world_height
            body = ("body", index, "body", (scale, 0, 0, scale*sy, 0, -cel.height*scale*sy/2-lift))
            elements = [(slot, 0, slot, (.65, 0, 0, .65, x*world_height, y*world_height))
                        for slot, (x, y) in zip(SLOTS, positions)]
            elements.append(body)
            elements.extend((lid, 0, lid, (1, 0, 0, 1, 0, -world_height*.65)) for lid in LIDS)
            frames.append(elements)
        clips.append((name, 5, fps, frames))
        exposures = 1+sum(a != b for a, b in zip(indices, indices[1:]))
        timing[name] = dict(fps=fps, frames=len(indices), duration=len(indices)/fps,
                            unique_cels=len(set(indices)), exposures=exposures,
                            effective_cel_fps=exposures*fps/len(indices), cel_indices=indices)
        if name in impacts:
            timing[name]["impact"] = impacts[name]
    timing[skill["clip"]].update(markers=list(skill["markers"]), fast_fps=40,
        fast_frames=[signature.index(strike[i]) for i in fast_cels])
    return clips, timing


def contact_sheet(characters, output, walks_only=False):
    width, row_height, label_width = 76, 112, 142
    canvas = Image.new("RGB", (label_width+16*width, len(characters)*(1 if walks_only else 3)*row_height+30), "#e4dac8")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 10)
    draw.text((8, 8), "CANONICAL ORIGINAL / RIGHT-FACING SIDE=5 / 16 WHOLE-BODY CELS / IMPACT CEL 10", font=font, fill="#34281e")
    row = 0
    for kind, cels, groups in characters:
        all_indices = [0]+[index for group in groups.values() for index in group]
        ratio = min(82/max(cels[i].height for i in all_indices),
                    70/max(cels[i].width for i in all_indices))
        for action in (("walk",) if walks_only else ("walk", "charge" if kind == "beefalo" else "pounce", "states")):
            top = 28+row*row_height
            draw.text((6, top), f"{kind} / {action}", font=font, fill="#34281e")
            original = resize(cels[0], ratio)
            canvas.paste(original, ((label_width-original.width)//2, top+108-original.height), original)
            indices = groups[action]
            for col, index in enumerate(indices):
                cel = resize(cels[index], ratio)
                label = (" SLEEP" if action == "states" and col in (5, 6) else
                         " HIT" if action != "walk" and col == 10 else "")
                draw.text((label_width+col*width+2, top), f"{col:02d}{label}", font=font, fill="#34281e")
                canvas.paste(cel, (label_width+col*width+(width-cel.width)//2, top+108-cel.height), cel)
            row += 1
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output, "WEBP", quality=70, method=6)
    while output.stat().st_size > 120_000:
        canvas = canvas.resize((round(canvas.width*.9), round(canvas.height*.9)), Image.Resampling.LANCZOS)
        canvas.save(output, "WEBP", quality=70, method=6)


def compile_character(kind, manifest, output):
    cels, groups, registration, master_hash = load_character(kind, manifest)
    character = manifest["characters"][kind]
    world_height = character["world_height"]
    clips, timing = tracks(kind, cels, groups, world_height)
    name = f"pc_buddy_{kind}"
    # Alpha=1 is visually empty but retains a valid native symbol and layer.
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{slot: [tiny] for slot in (*SLOTS, *LIDS)}}
    # The shared encoder also permits 4096x1024 at this pixel budget. Select
    # texture resolution before encoding, without changing BILD world geometry.
    texture_scales = []
    for step in range(23):
        ratio = 1-step/32
        dimensions = [tuple(max(1, round(n*ratio)) for n in image.size) for image in (*cels, tiny)]
        layout = _layout(dimensions, 2048**2)
        if layout and max(layout[0]) <= 2048:
            texture_scales.append(ratio)
    if not texture_scales:
        raise ValueError("Flagship cels cannot fit the bounded atlas")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pc-flagship-build-", dir=output) as folder:
        folder = Path(folder)
        target = folder / f"{name}.zip"
        for texture_scale in texture_scales:
            stats = encode(name, images, clips, target, texture_scale=texture_scale,
                           atlas_pixels=2048**2, snap_bounds=True)
            if stats["width"] > 2048 or stats["height"] > 2048:
                raise ValueError("Exceeded flagship atlas target")
            if target.stat().st_size <= 2_000_000:
                break
            target.unlink()
        else:
            raise ValueError("Cannot meet the flagship package byte budget")
        signature = folder / f"pc_sig_{kind}.zip"
        signature_clips = [clip for clip in clips if clip[0] == catalog.SIGNATURES[kind]["clip"]]
        encode(f"pc_sig_{kind}", images, signature_clips, signature,
               package="anim_only", bank=name, snap_bounds=True)
        target = target.replace(output / target.name)
        signature = signature.replace(output / signature.name)
    report = dict(bank=name, world_height=world_height, native_idle_bounds=character["native_idle_bounds"],
        original_sha256=master_hash, original_bank_cel=0, facing=5, facings=2,
        bytes=target.stat().st_size, sha256=sha256(target.read_bytes()).hexdigest(),
        **stats, timing=timing, registration=registration,
        signature=dict(pack=signature.name, package="anim_only", bank=name, fps=40,
            frames=len(signature_clips[0][3]), bytes=signature.stat().st_size,
            sha256=sha256(signature.read_bytes()).hexdigest()))
    print(kind, json.dumps({key: report[key] for key in ("bytes", "width", "height", "world_height", "sha256", "signature")}), flush=True)
    return report, (kind, cels, groups)


def inspect_existing():
    """Read native side idle bounds before replacement; never infer another pet's scale."""
    for kind in KINDS:
        with ZipFile(ROOT / f"anim/pc_buddy_{kind}.zip") as archive:
            data = archive.read("anim.bin")
        position = 24
        for _ in range(unpack_from("<I", data, 20)[0]):
            length = unpack_from("<I", data, position)[0]
            position += 4
            name = data[position:position+length].decode()
            position += length
            facing, _, fps, count = unpack_from("<BIfI", data, position)
            position += 13
            first = unpack_from("<4f", data, position)
            for _ in range(count):
                events, elements = unpack_from("<II", data, position+16)
                position += 24+events*4+elements*40
            if name == "idle" and facing == 5:
                print(kind, json.dumps(dict(bounds=first, world_height=first[3], fps=fps, frames=count)))
                break


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    parser.add_argument("--sheet", type=Path, default=Path("/tmp/flagship-16cel-sheet.webp"))
    parser.add_argument("--walks-only", action="store_true", help="Make the walk approval sheet without building packs")
    parser.add_argument("--inspect-existing", action="store_true")
    args = parser.parse_args()
    if args.inspect_existing:
        inspect_existing()
        return
    manifest = json.loads(MANIFEST.read_text())
    characters, reports = [], {}
    for kind in KINDS:
        if args.walks_only:
            original, _ = crop(Image.open(ROOT / "art_raw" / manifest["characters"][kind]["master"]))
            cels = [resize(original, CEL_HEIGHT/original.height)]
            path = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
            sheet = Image.open(path)
            cells = [crop(sheet.crop((i % 4*256, i // 4*256, i % 4*256+256, i // 4*256+256)))[0] for i in range(16)]
            ratio = CEL_HEIGHT/median(cell.height for cell in cells)
            cels.extend(resize(cell, ratio) for cell in cells)
            characters.append((kind, cels, {"walk": list(range(1, 17))}))
        else:
            reports[kind], character = compile_character(kind, manifest, args.output)
            characters.append(character)
    contact_sheet(characters, args.sheet, args.walks_only)
    if not args.walks_only:
        args.sheet.with_suffix(".json").write_text(json.dumps(reports, indent=2)+"\n")
    print("Contact sheet:", args.sheet, args.sheet.stat().st_size, "bytes", flush=True)


if __name__ == "__main__":
    main()
