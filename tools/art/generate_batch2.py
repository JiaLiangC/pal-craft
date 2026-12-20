#!/usr/bin/env python3
"""Generate Batch 2 walk anchors, then explicitly approved dual-reference followups."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import Image
from PIL.PngImagePlugin import PngInfo

from generate_flagship import separation

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tools/art/batch2-handdrawn.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
KINDS = ("bunnyman", "shadow_monkey", "bee", "lightninggoat")
MODEL = "gpt-image-2.6-flare"


def register_sheet(source, output, action, metadata):
    """Register intact whole-body drawings; never deform anatomy or slice limbs."""
    rows = 2 if action == "states" else 4
    with Image.open(source) as source_image:
        sheet = source_image.convert("RGBA")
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
    if len({(cell.size, sha256(cell.tobytes()).digest()) for cell in cells}) != len(cells):
        raise ValueError("Repeated static drawings; regenerate")
    registered = Image.new("RGBA", sheet.size)
    scales = []
    for index, cell in enumerate(cells):
        # Isotropic registration fixes full standing height without squashing poses.
        # Prone states retain their naturally folded height at the idle's scale.
        ratio = 176 / (cells[0].height if action == "states" and index >= 5 else cell.height)
        size = (max(1, round(cell.width * ratio)), max(1, round(cell.height * ratio)))
        if size[0] > 184 or size[1] > 180:
            raise ValueError(f"Cel {index} cannot preserve full height and margins: {size}")
        cell = cell.resize(size, Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        if (action != "states" or index < 5) and cell.height < 173:
            raise ValueError(f"Cel {index} shrank below 0.98x")
        registered.paste(cell, (index % 4*256+(256-cell.width)//2,
                                index // 4*256+216-cell.height))
        scales.append(ratio)
    info = PngInfo()
    for key, value in {**metadata, "pc_registration_scales": json.dumps(scales)}.items():
        info.add_text(key, value)
    output.parent.mkdir(parents=True, exist_ok=True)
    registered.save(output, pnginfo=info)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("walk", "followup"), required=True,
                        help="Inspect walk before explicitly starting followup")
    parser.add_argument("--characters", nargs="+", choices=KINDS)
    parser.add_argument("--actions", nargs="+", choices=("skill", "states"))
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    defaults = manifest["defaults"]
    required = dict(model=MODEL, quality="high", style="dst-woodcut",
                    background="transparent", trim=False, square=False)
    if any(defaults.get(key) != value for key, value in required.items()):
        raise ValueError("Manifest violated the single-model/high/transparent/untrimmed lock")
    tasks = [(kind, action) for kind in args.characters or KINDS
             for action in (("walk",) if args.phase == "walk" else ("skill", "states"))
             if not args.actions or action in args.actions]
    if not tasks:
        parser.error("No matching character/action requests")

    def generate(task):
        kind, action = task
        character = manifest["characters"][kind]
        master = ROOT / "art_raw" / character["master"]
        master_hash = sha256(master.read_bytes()).hexdigest()
        if master_hash != character["master_sha256"]:
            raise ValueError(f"{kind}: canonical original changed")
        walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
        refs = [master]
        metadata = dict(pc_model=MODEL, pc_quality="high", pc_style="dst-woodcut",
                        pc_master_sha256=master_hash, pc_action=action)
        if action != "walk":
            with Image.open(walk) as anchor:
                if anchor.info.get("pc_model") != MODEL or anchor.info.get("pc_master_sha256") != master_hash:
                    raise ValueError(f"{kind}: stale or differently modeled walk anchor")
            refs.append(walk)
            metadata["pc_walk_sha256"] = sha256(walk.read_bytes()).hexdigest()
        rows = 2 if action == "states" else 4
        size = f"1024x{rows * 256}"
        prompt = " ".join((manifest["identity_lock"], character["identity"],
                           manifest["sheet_prompt"], manifest["actions"][action],
                           character.get(action, ""), character.get("registration_prompt", ""),
                           args.extra_prompt))
        with tempfile.TemporaryDirectory(prefix=f"pc-batch2-{kind}-{action}-") as folder:
            folder = Path(folder)
            staged, request = folder / "sheet.png", folder / "request.json"
            item = dict(id=f"{kind}_{action}", out=str(staged), prompt=prompt,
                        refs=[str(ref) for ref in refs], model=MODEL, size=size, resize=size)
            request.write_text(json.dumps(dict(defaults=defaults, items=[item])))
            print(f"REQUEST {kind}/{action} {MODEL} high refs={len(refs)}", flush=True)
            log = Path(f"/tmp/batch2-{kind}-{action}.log")
            with log.open("w") as stream:
                result = subprocess.run(["python3", "-u", str(CLI), "batch", "--manifest", str(request)],
                                        stdout=stream, stderr=subprocess.STDOUT)
            if result.returncode:
                raise RuntimeError(f"Image API failed; inspect {log}")
            shutil.copyfile(staged, f"/tmp/batch2-{kind}-{action}-raw.png")
            output = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
            register_sheet(staged, output, action, metadata)
        print(f"GENERATED {kind}/{action} {size} {output.stat().st_size} bytes", flush=True)

    failures = []
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
        futures = [(task, pool.submit(generate, task)) for task in tasks]
        for task, future in futures:
            try:
                future.result()
            except Exception as error:
                failures.append((task, str(error)))
                print(f"REJECTED {task}: {error}", flush=True)
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
