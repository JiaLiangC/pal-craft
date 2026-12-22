#!/usr/bin/env python3
"""Compile complete painted Pigman cels directly to native DST animation banks.

No rigging, body-part extraction, inverse kinematics or custom shaders are used.
Positive animation Y points down; every cel's opaque bottom registers at Y=0.
The canonical DST side cel faces right; SetTwoFaced mirrors it towards the left.
"""
import argparse
from hashlib import sha256
import json
from math import pi, sin
from pathlib import Path
from statistics import median
import tempfile

from PIL import Image, ImageDraw, ImageFont, ImageOps
from petanim.encoder import encode

ROOT = Path(__file__).resolve().parents[1]
KINDS = ("base", "foreman")
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact")
LEGACY = ("belt", "brace", "ear", "far_arm", "far_foot", "far_leg", "far_thigh",
          "far_wrist", "grip", "head", "lids", "near_arm", "near_foot", "near_leg",
          "near_thigh", "near_wrist")
WORLD_HEIGHT = 280
CEL_HEIGHT = 216
PAINT_TO_WORLD = WORLD_HEIGHT / CEL_HEIGHT
CHOP_HOLDS = (2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 3)

# Coordinates in the original 256px cells, measured at the painted edge on
# cel 10 (not the ends of the wood chips or the hammer's inked speed lines).
CONTACTS = {
    "base": {"chop": (176, 192), "cleave": (172, 191)},
    "foreman": {"chop": (184, 166), "cleave": (188, 179)},
}
STRIKES = {"chop": "chop", "work": "chop", "primary": "chop",
           "attack": "cleave", "cast": "cleave", "sig_cleave": "cleave"}


def opaque_crop(image):
    # Discard imperceptible relay noise before measuring the planted baseline.
    image = image.convert("RGBA")
    alpha = image.getchannel("A")
    alpha = alpha.point(lambda value: value if value >= 12 else 0)
    image.putalpha(alpha)
    box = alpha.getbbox()
    if not box:
        raise ValueError("Empty painted cel")
    return image.crop(box), box


def sheet_cells(path, count):
    sheet = Image.open(path).convert("RGBA")
    expected = (1024, count // 4 * 256)
    if sheet.size != expected:
        raise ValueError(f"{path}: expected {expected}, got {sheet.size}")
    cells, boxes = [], []
    for index in range(count):
        x, y = index % 4 * 256, index // 4 * 256
        cel, box = opaque_crop(sheet.crop((x, y, x+256, y+256)))
        if min(box[0], box[1], 256-box[2], 256-box[3]) < (4 if count == 8 else 24):
            raise ValueError(f"{path}: cel {index} touches its edge: {box}")
        cells.append(cel)
        boxes.append(box)
    if len({sha256(c.tobytes()).digest() for c in cells}) != count:
        raise ValueError(f"{path}: repeated painted cels")
    return cells, boxes


def resize(cel, scale):
    return cel.resize((max(1, round(cel.width*scale)), max(1, round(cel.height*scale))),
                      Image.Resampling.LANCZOS)


def sole_axis(cel):
    """Midpoint of the two soles relative to the BILD cel centre."""
    band = cel.getchannel("A").crop((0, cel.height-5, cel.width, cel.height))
    columns, _ = band.point(lambda a: 255 if a >= 140 else 0).getprojection()
    spans = []
    for x, covered in enumerate(columns):
        if covered:
            if spans and x <= spans[-1][1]+1:
                spans[-1][1] = x+1
            else:
                spans.append([x, x+1])
    # The hem fringe and impact chips sometimes enter the contact band.
    left, right = sorted(spans, key=lambda p: p[1]-p[0], reverse=True)[:2]
    return (sum(left)+sum(right)) / 4 - cel.width / 2


def register_strike(kind, action, cels, indices, boxes, scale):
    """Keep one ink scale per take and leave the painted lean relative to the feet."""
    axis = sole_axis(cels[0]) * PAINT_TO_WORLD
    matrices = {}
    for index, (l,t,r,b) in zip(indices, boxes, strict=True):
        cel = cels[index]
        # The skirt at y=192 stays nearly constant in the raw cells. Use the
        # neutral poses as the ruler, undoing the old overhead-weapon allowance
        # without resampling the atlas or constraining the head and waist.
        size = PAINT_TO_WORLD * scale * (b-t) / cel.height
        x = axis - sole_axis(cel)*size
        matrices[index] = (size, 0, 0, size, x, -cel.height*size/2)
    hit = indices[10]
    u, v = CONTACTS[kind][action]
    l, t, r, b = boxes[10]
    size, _, _, _, x, _ = matrices[hit]
    contact = (x + ((u-l)/(r-l)-.5)*cels[hit].width*size,
               (v-b)/(b-t)*cels[hit].height*size)
    return matrices, contact


def load_character(kind):
    original_path = ROOT / f"art_raw/pets/pigman_{kind}.png"
    original, _ = opaque_crop(Image.open(original_path))
    original = resize(original, CEL_HEIGHT / original.height)
    cels, registration = [original], {}
    groups = {"strikes": {}}
    for action in ("walk", "chop", "cleave", "states"):
        path = ROOT / f"art_raw/pets_hd/pigman_{kind}_{action}.png"
        cells, boxes = sheet_cells(path, 8 if action == "states" else 16)
        # Red-tier sheets face right. Only the legacy prone states face left.
        cells = [ImageOps.mirror(cell) if action == "states" and i >= 5 else cell
                 for i, cell in enumerate(cells)]
        # Standing reference for low poses and weapon arcs alike.
        scale = CEL_HEIGHT / median(c.height for c in cells[:3] if c.height)
        indices = []
        for i, cell in enumerate(cells):
            if action == "walk":
                ratio = CEL_HEIGHT / median(c.height for c in cells)
            elif action in ("chop", "cleave"):
                # Preserve all existing BILD/texture sizes. These are storage
                # dimensions, not the displayed scale of the animal.
                heights = ((1, 1, 1, 1, 1.08, 1.14, 1.18, 1.08,
                            1, .99, .99, .99, 1, 1, 1, 1)
                           if action == "chop" else
                           (1, 1, 1, 1, 1.12, 1.18, 1.12, 1.05,
                            1, .99, .99, .99, 1, 1, 1, 1))
                ratio = CEL_HEIGHT * heights[i] / cell.height
            else:
                ratio = scale
            indices.append(len(cels))
            cels.append(resize(cell, ratio))
        groups[action] = indices
        registration[action] = dict(source=str(path.relative_to(ROOT)),
            sha256=sha256(path.read_bytes()).hexdigest(), cell_alpha_bounds=boxes,
            source_size=[1024, len(indices)//4*256], unique_cels=len(indices),
            min_margin=min(min(l, t, 256-r, 256-b) for l, t, r, b in boxes),
            registered_sizes=[cels[i].size for i in indices], baseline=0)
        if action in CONTACTS[kind]:
            poses, contact = register_strike(kind, action, cels, indices, boxes, scale)
            groups["strikes"][action] = poses, contact
            registration[action].update(sole_axis=sole_axis(original)*PAINT_TO_WORLD,
                                        source_to_world=scale*PAINT_TO_WORLD, impact=contact)
    return cels, groups, registration, sha256(original_path.read_bytes()).hexdigest()


def held(indices, durations):
    if len(indices) != len(durations) or any(d < 1 for d in durations):
        raise ValueError("Each painted cel needs a positive hold duration")
    return [index for index, duration in zip(indices, durations) for _ in range(duration)]


def tracks(cels, groups):
    walk, chop, cleave, states = (groups[k] for k in ("walk", "chop", "cleave", "states"))
    idle = [0]*24
    work = held(chop, CHOP_HOLDS)
    skill = held(cleave, [2]*6 + [1]*4 + [3] + [2, 2, 3, 3, 3])
    attack = held(cleave, [2, 2] + [1]*8 + [2]*6)
    haul = held(walk, [2]*14 + [1]*2)
    guard = held([states[3], states[4], states[3]], [12, 2, 10])
    definitions = {
        "idle": (30, idle), "walk": (30, held(walk, [2, 1]*8)),
        "run": (30, held(walk, [1]*16)), "chop": (30, work), "work": (30, work),
        "haul": (30, haul),
        "attack": (30, attack), "cast": (30, attack), "guard": (30, guard),
        "sig_cleave": (40, skill), "hit": (30, [states[4]]*8),
        "frozen": (30, [states[3]]),
        "sleep_pre": (30, held([0, states[5], states[6]], [3, 6, 3])),
        "sleep_loop": (30, [states[6]]*24),
        "sleep_pst": (30, held([states[6], states[5], 0], [3, 6, 3])),
        "death": (30, held([states[4], states[5], states[7]], [3, 4, 8])),
        "primary": (30, work), "secondary": (30, haul),
    }
    for name, expected in (("walk", 24), ("run", 16), ("haul", 30), ("secondary", 30),
                           ("chop", 30), ("work", 30), ("primary", 30),
                           ("sig_cleave", 32), ("attack", 24), ("cast", 24)):
        if len(definitions[name][1]) != expected:
            raise ValueError(f"{name}: runtime clip length changed")
    for name, index, impact in (("chop", chop[10], 15), ("work", chop[10], 15),
                                ("sig_cleave", cleave[10], 16),
                                ("attack", cleave[10], 12), ("cast", cleave[10], 12)):
        if definitions[name][1].index(index) != impact:
            raise ValueError(f"{name}: painted impact does not match runtime frame {impact}")
    clips, timing = [], {}
    for name, (fps, indices) in definitions.items():
        frames = []
        poses, impact = groups["strikes"].get(STRIKES.get(name), ({}, (105, -40)))
        for frame, index in enumerate(indices):
            cel = cels[index]
            phase = frame / len(indices) * 2*pi
            sx = sy = 1.0
            if name == "sleep_loop":
                sy += .006 * (1-sin(phase+pi/2)) / 2
            a, d = PAINT_TO_WORLD*sx, PAINT_TO_WORLD*sy
            body = ("body", index, "body", poses.get(index, (a, 0, 0, d, 0, -cel.height*d/2)))
            positions = ((0, -160), (65, -145), (0, -WORLD_HEIGHT),
                         (65, -165), impact)
            elements = [(slot, 0, slot, (.65, 0, 0, .65, x, y))
                        for slot, (x, y) in zip(SLOTS, positions)]
            elements.append(body)
            # Expression visibility has a valid invisible layer, not cut-out eyes.
            elements.append(("lids", 0, "lids", (1, 0, 0, 1, 0, -180)))
            frames.append(elements)
        clips.append((name, 5, fps, frames))
        timing[name] = dict(fps=fps, frames=len(frames), duration=len(frames)/fps,
                            unique_cels=len(set(indices)),
                            effective_cel_fps=len(set(indices))*fps/len(indices),
                            cel_indices=indices)
    for name in ("chop", "work", "primary"):
        timing[name].update(impact=15, hitstop=[15, 16], fast_frames=[12, 13, 14], fast_fps=30)
    for name in ("attack", "cast", "guard"):
        timing[name]["impact"] = 12
    for name in ("cast", "guard"):
        timing[name]["markers"] = [5, 12, 18]
    timing["sig_cleave"].update(impact=16, markers=[6, 16, 24], hitstop=[16,17,18],
                                fast_frames=[12, 13, 14, 15], fast_fps=40)
    return clips, timing


def contact_sheet(characters, output):
    width, height, label_width = 100, 155, 160
    canvas = Image.new("RGB", (label_width+16*width, 6*height+60), "#e3d4b8")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 11)
    draw.text((12, 10), "16 UNIQUE WHOLE-BODY CELS / RIGHT-FACING SIDE=5 / FOOT BASELINE=0 / ORIGINAL REFERENCES AT LEFT", font=font, fill="#34281e")
    for character_row, (kind, cels, groups) in enumerate(characters):
        for action_row, action in enumerate(("walk", "chop", "cleave")):
            top = 40+(character_row*3+action_row)*height
            draw.text((8, top), f"{kind.upper()} / {action.upper()}", font=font, fill="#34281e")
            original = cels[0].copy()
            original.thumbnail((135, 115), Image.Resampling.LANCZOS)
            canvas.paste(original, ((label_width-original.width)//2, top+135-original.height), original)
            poses, _ = groups["strikes"].get(action, ({}, None))
            sizes = []
            for index in groups[action]:
                size, _, _, _, dx, _ = poses.get(index, (PAINT_TO_WORLD, 0, 0, PAINT_TO_WORLD, 0, 0))
                sizes.append((size, dx, cels[index].width*size + 2*abs(dx), cels[index].height*size))
            zoom = min(120/max(s[3] for s in sizes), (width-6)/max(s[2] for s in sizes))
            for col, index in enumerate(groups[action]):
                size, dx, _, _ = sizes[col]
                cel = resize(cels[index], size*zoom)
                x, bottom = label_width+col*width+round((width-cel.width)/2+dx*zoom), top+135
                draw.text((label_width+col*width+4, top), f"{col:02d}" + (" HIT" if action != "walk" and col == 10 else ""), font=font, fill="#34281e")
                canvas.paste(cel, (x, bottom-cel.height), cel)
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output, "WEBP", quality=70, method=6)
    while output.stat().st_size > 120_000:
        canvas = canvas.resize((round(canvas.width*.9), round(canvas.height*.9)), Image.Resampling.LANCZOS)
        canvas.save(output, "WEBP", quality=70, method=6)


def bank_name(kind):
    return "pc_buddy_pigman" + ("_forest_foreman" if kind == "foreman" else "")


def symbol_images(cels):
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    return {"body": cels, **{name: [tiny] for name in (*SLOTS, *LEGACY)}}


def register_existing(output):
    """Replace just the two weapon takes, preserving BILD, KTEX and other ANIM records."""
    from zipfile import ZipFile
    from build_handdrawn_batch2 import archive_bytes, read_build
    from build_wave11b_sigs import animation_sections, assemble_animation
    from build_world import ident
    from petanim.encoder import _animation

    with tempfile.TemporaryDirectory(prefix="pc-pig-registration-", dir=output) as folder:
        pending = []
        for kind in KINDS:
            name = bank_name(kind)
            cels, groups, *_ = load_character(kind)
            clips, _ = tracks(cels, groups)
            takes = [c for c in clips if c[0] in STRIKES]
            anim, *_ = _animation(name, symbol_images(cels), takes, snap_bounds=True)
            updates, _ = animation_sections(anim)
            targets = {name: updates}
            if kind == "base":
                targets["pc_sig_pigman"] = {"sig_cleave": updates["sig_cleave"]}
            for pack, changes in targets.items():
                target = output / (pack + ".zip")
                with ZipFile(target) as archive:
                    payload = {key: archive.read(key) for key in archive.namelist()}
                if pack == name:
                    built, symbols, _ = read_build(payload["build.bin"])
                    frames = symbols[ident("body")]
                    if built != name or any((frames[i]["width"], frames[i]["height"]) != cels[i].size
                                            for action in CONTACTS[kind] for i in groups[action]):
                        raise ValueError(f"{name}: existing BILD does not match the painted cels")
                original, names = animation_sections(payload["anim.bin"])
                for key, section in changes.items():
                    if key not in original or original[key][1] != section[1]:
                        raise ValueError(f"{pack}/{key}: cannot replace a missing or retimed clip")
                    original[key] = section
                payload["anim.bin"] = assemble_animation(original, names)
                temporary = Path(folder) / target.name
                temporary.write_bytes(archive_bytes(payload.items()))
                pending.append((temporary, target))
        for temporary, target in pending:
            temporary.replace(target)
            print("Registered strikes:", target)


def compile_character(kind, output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    name = bank_name(kind)
    cels, groups, registration, original_hash = load_character(kind)
    images = symbol_images(cels)
    clips, timing = tracks(cels, groups)
    signature = None
    with tempfile.TemporaryDirectory(prefix="pc-handdrawn-build-", dir=output) as folder:
        temporary = Path(folder) / (name+".zip")
        stats = encode(name, images, clips, temporary, atlas_pixels=2048*2048, snap_bounds=True)
        if max(stats["width"], stats["height"]) > 2048:
            raise ValueError(f"{name}: atlas exceeds the 2048x2048 target")
        target = output / temporary.name
        temporary.replace(target)
        if kind == "base":
            # Either native asset load order must select the same painted cels.
            compatibility = Path(folder) / "pc_sig_pigman.zip"
            encode("pc_sig_pigman", images, [c for c in clips if c[0] == "sig_cleave"],
                   compatibility, package="anim_only", bank=name, snap_bounds=True)
            compatibility = compatibility.replace(output / compatibility.name)
            signature = dict(pack=compatibility.name, bank=name, frames=32, fps=40,
                             bytes=compatibility.stat().st_size,
                             sha256=sha256(compatibility.read_bytes()).hexdigest())
    report = dict(bank=name, pipeline="whole-body hand-drawn cels", facing=5,
        original_sha256=original_hash, bytes=target.stat().st_size,
        sha256=sha256(target.read_bytes()).hexdigest(), body_cels=len(cels),
        **stats, timing=timing, registration=registration)
    if signature:
        report["signature"] = signature
        print(signature["pack"], json.dumps(signature), flush=True)
    print(name, json.dumps({**stats, "bytes": report["bytes"], "sha256": report["sha256"]}), flush=True)
    return report, (kind, cels, groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sheet", type=Path, default=Path("/tmp/pigman-16cel-sheet.webp"))
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    parser.add_argument("--registration-only", action="store_true",
                        help="update weapon registration in the three existing Pigman packages")
    args = parser.parse_args()
    if args.registration_only:
        register_existing(args.output)
        return
    args.output.mkdir(parents=True, exist_ok=True)
    reports, characters = {}, []
    for kind in KINDS:
        reports[kind], character = compile_character(kind, args.output)
        characters.append(character)
    contact_sheet(characters, args.sheet)
    report = args.sheet.with_suffix(".json")
    report.write_text(json.dumps(reports, indent=2)+"\n")
    print("Contact sheet:", args.sheet, args.sheet.stat().st_size, "bytes", flush=True)


if __name__ == "__main__":
    main()
