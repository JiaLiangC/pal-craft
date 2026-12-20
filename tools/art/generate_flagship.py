#!/usr/bin/env python3
"""Generate flagship whole-body sheets: inspect walk before dual-reference followups."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

from PIL import Image
from PIL.PngImagePlugin import PngInfo

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tools/art/flagship-handdrawn.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")


def separation(occupied, count):
    cuts = [0]
    for nominal in range(256, count * 256, 256):
        gaps, start = [], None
        for position in range(nominal - 64, nominal + 65):
            if not occupied[position] and start is None:
                start = position
            if occupied[position] and start is not None:
                gaps.append((start + position) // 2)
                start = None
        if start is not None:
            gaps.append((start + nominal + 65) // 2)
        if not gaps:
            raise ValueError(f"No transparent gap near {nominal}; regenerate")
        cuts.append(min(gaps, key=lambda value: abs(value - nominal)))
    return cuts + [count * 256]


def register_sheet(source, output, rows, metadata):
    """Move intact cels into equal cells; one uniform scale preserves pose anatomy."""
    sheet = Image.open(source).convert("RGBA")
    if sheet.size != (1024, rows * 256):
        raise ValueError(f"Unexpected sheet dimensions: {sheet.size}")
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    occupied_x, occupied_y = sheet.getchannel("A").getprojection()
    columns, rowcuts = separation(occupied_x, 4), separation(occupied_y, rows)
    cells = []
    for index in range(rows * 4):
        col, row = index % 4, index // 4
        cell = sheet.crop((columns[col], rowcuts[row], columns[col+1], rowcuts[row+1]))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"Cel {index} empty or clipped; regenerate")
        cells.append(cell.crop(box))
    if len({sha256(cell.tobytes()).digest() for cell in cells}) != len(cells):
        raise ValueError("Repeated static cels; regenerate")
    ratio = min(176 / max(c.width for c in cells), 176 / max(c.height for c in cells))
    registered = Image.new("RGBA", sheet.size)
    for index, cell in enumerate(cells):
        cell = cell.resize((max(1, round(cell.width*ratio)), max(1, round(cell.height*ratio))),
                           Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        registered.paste(cell, (index % 4*256+(256-cell.width)//2,
                                index // 4*256+216-cell.height))
    info = PngInfo()
    for key, value in metadata.items():
        info.add_text(key, value)
    output.parent.mkdir(parents=True, exist_ok=True)
    registered.save(output, pnginfo=info)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("walk", "followup"), required=True,
                        help="Inspect walk visually before explicitly starting followup")
    parser.add_argument("--characters", nargs="+", choices=("hound", "firehound", "icehound", "beefalo"))
    parser.add_argument("--actions", nargs="+", choices=("pounce", "charge", "states"))
    parser.add_argument("--model", choices=("gpt-image-2.6-flare", "gpt-image-2.6-sunburst"),
                        default="gpt-image-2.6-flare")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--extra-prompt", default="", help="Additional direction for a rejected sheet")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    tasks = []
    for kind in args.characters or manifest["characters"]:
        character = manifest["characters"][kind]
        actions = ("walk",) if args.phase == "walk" else (character["skill"], "states")
        tasks.extend((kind, action) for action in actions if not args.actions or action in args.actions)
    if not tasks:
        parser.error("No matching character/action requests")

    def generate(task):
        kind, action = task
        character = manifest["characters"][kind]
        master = ROOT / "art_raw" / character["master"]
        walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
        refs = [master]
        metadata = {"pc_model": args.model, "pc_master_sha256": sha256(master.read_bytes()).hexdigest()}
        if action != "walk":
            with Image.open(walk) as anchor:
                if anchor.info.get("pc_model") != args.model:
                    raise ValueError(f"{kind}: regenerate ALL sheets when changing models")
                if anchor.info.get("pc_master_sha256") != metadata["pc_master_sha256"]:
                    raise ValueError(f"{kind}: stale original anchor")
            refs.append(walk)
            metadata["pc_walk_sha256"] = sha256(walk.read_bytes()).hexdigest()
        rows = 2 if action == "states" else 4
        size = f"1024x{rows*256}"
        prompt = " ".join((manifest["identity_lock"], character["identity"],
                           manifest["sheet_prompt"], manifest["actions"][action],
                           character.get("states_prompt", "") if action == "states" else "",
                           args.extra_prompt))
        with tempfile.TemporaryDirectory(prefix=f"pc-flagship-{kind}-{action}-") as folder:
            folder = Path(folder)
            staged, request = folder / "sheet.png", folder / "request.json"
            item = dict(id=f"{kind}_{action}", out=str(staged), prompt=prompt,
                        refs=[str(ref) for ref in refs], model=args.model, size=size, resize=size)
            request.write_text(json.dumps(dict(defaults=manifest["defaults"], items=[item])))
            print(f"REQUEST {item['id']} {args.model} refs={len(refs)}", flush=True)
            log = Path(f"/tmp/flagship-{kind}-{action}.log")
            with log.open("w") as stream:
                subprocess.run(["python3", "-u", str(CLI), "batch", "--manifest", str(request)],
                               stdout=stream, stderr=subprocess.STDOUT, check=True)
            output = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
            try:
                register_sheet(staged, output, rows, metadata)
            except ValueError:
                rejected = Path(f"/tmp/flagship-rejected-{kind}-{action}.png")
                staged.replace(rejected)
                print(f"REJECTED {kind}/{action}: retained at {rejected}", flush=True)
                raise
        print("GENERATED", kind, action, size, output.stat().st_size, "bytes", flush=True)

    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
        for _ in pool.map(generate, tasks):
            pass


if __name__ == "__main__":
    main()
