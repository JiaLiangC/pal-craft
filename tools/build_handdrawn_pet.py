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


def load_character(kind):
    original_path = ROOT / f"art_raw/pets/pigman_{kind}.png"
    original, _ = opaque_crop(Image.open(original_path))
    original = resize(original, CEL_HEIGHT / original.height)
    cels, registration = [original], {}
    groups = {}
    for action in ("walk", "chop", "cleave", "states"):
        path = ROOT / f"art_raw/pets_hd/pigman_{kind}_{action}.png"
        cells, boxes = sheet_cells(path, 8 if action == "states" else 16)
        # Red-tier sheets face right. Only the legacy prone states face left.
        cells = [ImageOps.mirror(cell) if action == "states" and i >= 5 else cell
                 for i, cell in enumerate(cells)]
        # Use one scale for all low/supine states, preserving their lower height.
        scale = CEL_HEIGHT / median(c.height for c in cells[:3] if c.height)
        indices = []
        for i, cell in enumerate(cells):
            if action == "walk":
                ratio = CEL_HEIGHT / median(c.height for c in cells)
            elif action in ("chop", "cleave"):
                # Raised weapons extend the silhouette; crouches stay shorter.
                heights = ((1, 1.04, 1.09, 1.14, 1.18, 1.21, 1.22, 1.17,
                            1.08, .98, .88, .90, .94, .97, .99, 1)
                           if action == "chop" else
                           (.90, .97, 1.05, 1.14, 1.22, 1.27, 1.23, 1.15,
                            1.04, .93, .84, .88, .94, 1, 1.03, 1))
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
    return cels, groups, registration, sha256(original_path.read_bytes()).hexdigest()


def held(indices, durations):
    if len(indices) != len(durations) or any(d < 1 for d in durations):
        raise ValueError("Each painted cel needs a positive hold duration")
    return [index for index, duration in zip(indices, durations) for _ in range(duration)]


def tracks(cels, groups):
    walk, chop, cleave, states = (groups[k] for k in ("walk", "chop", "cleave", "states"))
    idle = held([0, states[0], states[1], states[0], 0, states[2]], [4]*6)
    work = held(chop, [2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 3])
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
        for frame, index in enumerate(indices):
            cel = cels[index]
            phase = frame / len(indices) * 2*pi
            sx = sy = 1.0
            if name in ("idle", "sleep_loop"):
                sy += .023 * (1-sin(phase+pi/2)) / 2
                sx -= (sy-1)*.3
            elif name in ("walk", "run", "haul", "secondary"):
                # The bounce changes body height about planted feet, never root Y.
                sy += .012*sin(2*phase)
                sx += .012 if name == "run" else 0
            elif name == "sig_cleave" and 16 <= frame <= 18:
                sx, sy = 1.025, .975
            a, d = PAINT_TO_WORLD*sx, PAINT_TO_WORLD*sy
            # Centre cropped alpha horizontally; bottom is exactly the ground.
            body = ("body", index, "body", (a, 0, 0, d, 0, -cel.height*d/2))
            positions = ((0, -160), (65, -145), (0, -WORLD_HEIGHT),
                         (65, -165), (105, -40))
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
            for col, index in enumerate(groups[action]):
                cel = cels[index].copy()
                # One review scale preserves crouch/raise height across the row.
                cel = resize(cel, min(120/max(cels[i].height for i in groups[action]),
                                      (width-6)/max(cels[i].width for i in groups[action])))
                x, bottom = label_width+col*width+(width-cel.width)//2, top+135
                draw.text((label_width+col*width+4, top), f"{col:02d}" + (" HIT" if action != "walk" and col == 10 else ""), font=font, fill="#34281e")
                canvas.paste(cel, (x, bottom-cel.height), cel)
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output, "WEBP", quality=70, method=6)


def compile_character(kind, output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    name = "pc_buddy_pigman" + ("_forest_foreman" if kind == "foreman" else "")
    cels, groups, registration, original_hash = load_character(kind)
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{name: [tiny] for name in (*SLOTS, *LEGACY)}}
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
    args = parser.parse_args()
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
