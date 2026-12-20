#!/usr/bin/env python3
"""Generate Batch 4 walk anchors, then explicitly approved dual-reference sheets."""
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
MANIFEST = ROOT / "tools/art/batch4-handdrawn.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
KINDS = ("catcoon", "otter", "butterfly", "grassgekko", "rook")
MODEL = "gpt-image-2.6-flare"
LOCK = dict(model=MODEL, quality="high", style="dst-woodcut",
            background="transparent", trim=False, square=False)


def register_sheet(source, output, action, character, metadata):
    """Register intact painted cels with isotropic scaling and a fixed baseline."""
    rows = 2 if action == "states" else 4
    with Image.open(source) as image:
        if image.mode != "RGBA":
            raise ValueError("Image API did not return real RGBA transparency")
        sheet = image.copy()
    if sheet.size != (1024, rows*256):
        raise ValueError(f"Unexpected sheet dimensions: {sheet.size}")
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    occupied_x, occupied_y = sheet.getchannel("A").getprojection()
    columns, rowcuts = separation(occupied_x, 4), separation(occupied_y, rows)
    cells = []
    for index in range(rows*4):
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
    height = character["registration_height"]
    for index, cell in enumerate(cells):
        ratio = height/(cells[0].height if action == "states" and index >= 5 else cell.height)
        size = (max(1, round(cell.width*ratio)), max(1, round(cell.height*ratio)))
        if size[0] > 184 or size[1] > 180:
            raise ValueError(f"Cel {index} cannot retain anatomy and 14% margins: {size}")
        cell = cell.resize(size, Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        if (action != "states" or index < 5) and cell.height < .98*height:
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
                        help="Inspect walks and record approved_walk_sha256 before followup")
    parser.add_argument("--characters", nargs="+", choices=KINDS)
    parser.add_argument("--actions", nargs="+", choices=("skill", "states"))
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--extra-prompt", default="")
    parser.add_argument("--register-only", action="store_true",
                        help="Register retained /tmp raw sheets without an API call")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    defaults = manifest["defaults"]
    if any(defaults.get(key) != value for key, value in LOCK.items()):
        raise ValueError("Manifest violated model/quality/style/transparency lock")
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
                        pc_background="transparent", pc_trim="false", pc_square="false",
                        pc_master_sha256=master_hash, pc_action=action)
        if action != "walk":
            walk_hash = sha256(walk.read_bytes()).hexdigest()
            if character.get("approved_walk_sha256") != walk_hash:
                raise ValueError(f"{kind}: walk must pass visual approval before followup")
            with Image.open(walk) as anchor:
                if (anchor.info.get("pc_model") != MODEL
                        or anchor.info.get("pc_quality") != "high"
                        or anchor.info.get("pc_style") != "dst-woodcut"
                        or anchor.info.get("pc_master_sha256") != master_hash):
                    raise ValueError(f"{kind}: stale or differently modeled walk anchor")
            refs.append(walk)
            metadata["pc_walk_sha256"] = walk_hash
        output = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        raw = Path(f"/tmp/batch4-{kind}-{action}-raw.png")
        provenance = raw.with_suffix(".json")
        size = "1024x512" if action == "states" else "1024x1024"
        if args.register_only:
            saved = json.loads(provenance.read_text())
            if (any(saved.get(key) != value for key, value in metadata.items())
                    or saved.get("pc_raw_sha256") != sha256(raw.read_bytes()).hexdigest()):
                raise ValueError("Retained raw sheet does not match its reference hashes")
            metadata = saved
        else:
            prompt = " ".join((manifest["identity_lock"], character["identity"],
                               manifest["sheet_prompt"], manifest["actions"][action],
                               character.get(action, ""), character.get(f"{action}_prompt", ""),
                               args.extra_prompt))
            metadata["pc_prompt_sha256"] = sha256(prompt.encode()).hexdigest()
            with tempfile.TemporaryDirectory(prefix=f"pc-batch4-{kind}-{action}-") as folder:
                staged, request = Path(folder)/"sheet.png", Path(folder)/"request.json"
                item = dict(id=f"{kind}_{action}", out=str(staged), prompt=prompt,
                            refs=[str(ref) for ref in refs], model=MODEL, size=size, resize=size)
                request.write_text(json.dumps(dict(defaults=defaults, items=[item])))
                print(f"REQUEST {kind}/{action} {MODEL} high refs={len(refs)}", flush=True)
                log = Path(f"/tmp/batch4-{kind}-{action}.log")
                with log.open("w") as stream:
                    result = subprocess.run(["python3", "-u", str(CLI), "batch", "--manifest", str(request)],
                                            stdout=stream, stderr=subprocess.STDOUT)
                if result.returncode:
                    raise RuntimeError(f"Image API failed; inspect {log}")
                shutil.copyfile(staged, raw)
                metadata["pc_raw_sha256"] = sha256(raw.read_bytes()).hexdigest()
                provenance.write_text(json.dumps(metadata, indent=2)+"\n")
        register_sheet(raw, output, action, character, metadata)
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
