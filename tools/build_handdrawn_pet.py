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
CEL_HEIGHT = 184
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


def sheet_cells(path):
    sheet = Image.open(path).convert("RGBA")
    if sheet.size != (1024, 512):
        raise ValueError(f"{path}: expected 1024x512, got {sheet.size}")
    cells, boxes = [], []
    for index in range(8):
        x, y = index % 4 * 256, index // 4 * 256
        cel, box = opaque_crop(sheet.crop((x, y, x+256, y+256)))
        if min(box[0], box[1], 256-box[2], 256-box[3]) < 4:
            raise ValueError(f"{path}: cel {index} touches its edge: {box}")
        cells.append(cel)
        boxes.append(box)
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
        cells, boxes = sheet_cells(path)
        # Sheets are painted facing left; states 0..4 follow the right-facing
        # reference. Mirror complete cels into DST's right-facing side bank.
        cells = [cell if action == "states" and i < 5 else ImageOps.mirror(cell)
                 for i, cell in enumerate(cells)]
        # Use one scale for all low/supine states, preserving their lower height.
        scale = CEL_HEIGHT / median(c.height for c in cells[:3]) if action == "states" else None
        indices = []
        for i, cell in enumerate(cells):
            if action == "walk":
                ratio = CEL_HEIGHT / cell.height
            elif action in ("chop", "cleave"):
                # Raised weapons extend the silhouette; crouches stay shorter.
                heights = (1, 1.13, 1.18, 1.06, .88, .94, 1.01, 1)
                ratio = CEL_HEIGHT * heights[i] / cell.height
            else:
                ratio = scale
            indices.append(len(cels))
            cels.append(resize(cell, ratio))
        groups[action] = indices
        registration[action] = dict(source=str(path.relative_to(ROOT)),
            sha256=sha256(path.read_bytes()).hexdigest(), cell_alpha_bounds=boxes,
            registered_sizes=[cels[i].size for i in indices], baseline=0)
    return cels, groups, registration, sha256(original_path.read_bytes()).hexdigest()


def held(indices, durations):
    return [index for index, duration in zip(indices, durations) for _ in range(duration)]


def tracks(cels, groups):
    walk, chop, cleave, states = (groups[k] for k in ("walk", "chop", "cleave", "states"))
    idle = held([0, states[0], states[1], states[0], 0, states[2], 0], [7, 4, 4, 3, 2, 2, 2])
    work = held(chop, [5, 5, 3, 2, 2, 4, 5, 4])
    skill = held(cleave, [4, 4, 4, 4, 4, 4, 4, 4])
    attack = held(cleave, [4, 3, 3, 2, 2, 3, 3, 4])
    guard = held([states[3], states[4], states[3]], [12, 2, 10])
    definitions = {
        "idle": (30, idle), "walk": (30, held(walk, [3]*8)),
        "run": (30, held(walk, [2]*8)), "chop": (30, work), "work": (30, work),
        "haul": (30, held(walk, [4, 4, 3, 4, 4, 4, 3, 4])),
        "attack": (30, attack), "cast": (30, attack), "guard": (30, guard),
        "sig_cleave": (40, skill), "hit": (30, [states[4]]*8),
        "frozen": (30, [states[3]]),
        "sleep_pre": (30, held([0, states[5], states[6]], [3, 6, 3])),
        "sleep_loop": (30, [states[6]]*24),
        "sleep_pst": (30, held([states[6], states[5], 0], [3, 6, 3])),
        "death": (30, held([states[4], states[5], states[7]], [3, 4, 8])),
        "primary": (30, work), "secondary": (30, held(walk, [4, 4, 3, 4, 4, 4, 3, 4])),
    }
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
            elif name == "sig_cleave" and 16 <= frame <= 19:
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
                            cel_indices=indices)
    timing["chop"].update(impact=15, hitstop=[15, 16])
    timing["work"].update(impact=15, hitstop=[15, 16])
    for name in ("attack", "cast", "guard"):
        timing[name]["impact"] = 12
    for name in ("cast", "guard"):
        timing[name]["markers"] = [5, 12, 18]
    timing["sig_cleave"].update(impact=16, markers=[6, 16, 24], hitstop=[16,17,18,19])
    return clips, timing


def contact_sheet(characters, output):
    columns = ["ORIGINAL ART", "WALK 0", "WALK 4", "CHOP WINDUP", "CHOP IMPACT / 15",
               "CLEAVE SMEAR", "CLEAVE / 40 FPS", "SLEEP"]
    canvas = Image.new("RGB", (8*200, 2*260+75), "#e3d4b8")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 13)
    draw.text((16, 10), "PIGMAN / COMPLETE HAND-DRAWN CELS / ORIGINAL ART UNMODIFIED / NATIVE DST", font=font, fill="#34281e")
    for col, label in enumerate(columns):
        draw.text((col*200+8, 42), label, font=font, fill="#34281e")
    for row, (kind, cels, groups) in enumerate(characters):
        samples = [0, groups["walk"][0], groups["walk"][4], groups["chop"][2],
                   groups["chop"][4], groups["cleave"][3], groups["cleave"][4], groups["states"][6]]
        for col, index in enumerate(samples):
            cel = cels[index].copy()
            cel.thumbnail((190, 215), Image.Resampling.LANCZOS)
            x, bottom = col*200+(200-cel.width)//2, 75+row*260+225
            draw.line((col*200+8, bottom+1, col*200+192, bottom+1), fill="#bdac8c")
            canvas.paste(cel, (x, bottom-cel.height), cel)
        draw.text((12, 75+row*260+235), kind.upper(), font=font, fill="#34281e")
    output.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output, "WEBP", quality=88, method=6)
    preview = canvas.copy()
    preview.thumbnail((1200, 600))
    preview.save("/tmp/pigman-handdrawn-review.webp", quality=70, method=6)


def compile_character(kind, output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    name = "pc_buddy_pigman" + ("_forest_foreman" if kind == "foreman" else "")
    cels, groups, registration, original_hash = load_character(kind)
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{name: [tiny] for name in (*SLOTS, *LEGACY)}}
    clips, timing = tracks(cels, groups)
    with tempfile.TemporaryDirectory(prefix="pc-handdrawn-build-", dir=output) as folder:
        temporary = Path(folder) / (name+".zip")
        stats = encode(name, images, clips, temporary, atlas_pixels=2048*2048, snap_bounds=True)
        target = output / temporary.name
        temporary.replace(target)
        if kind == "base":
            # Either native asset load order must select the same painted cels.
            compatibility = Path(folder) / "pc_sig_pigman.zip"
            encode("pc_sig_pigman", images, [c for c in clips if c[0] == "sig_cleave"],
                   compatibility, package="anim_only", bank=name, snap_bounds=True)
            compatibility.replace(output / compatibility.name)
    report = dict(bank=name, pipeline="whole-body hand-drawn cels", facing=5,
        original_sha256=original_hash, bytes=target.stat().st_size,
        sha256=sha256(target.read_bytes()).hexdigest(), **stats, timing=timing, registration=registration)
    print(name, json.dumps({**stats, "bytes": target.stat().st_size}), flush=True)
    return report, (kind, cels, groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sheet", type=Path, default=Path("/srv/pal-craft-preview/game-review/motion/pigman-handdrawn-sheet.webp"))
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
