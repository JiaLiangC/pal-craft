#!/usr/bin/env python3
"""Generate Batch 5 walk anchors, then approved dual-reference whole-body cels."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

from PIL import Image
from PIL.PngImagePlugin import PngInfo

from generate_flagship import separation

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tools/art/batch5-handdrawn.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
KINDS = ("rocky", "tallbird", "penguin", "rabbit", "mole")
MODEL = "gpt-image-2.6-sunburst"
LOCK = dict(model=MODEL, quality="high", complexity="high", style="dst-woodcut",
            background="transparent", trim=False, square=False)


def cel_height(character, action, index):
    height = character["registration_height"]
    if "prone_registration_height" in character:
        if action == "skill":
            return character["prone_registration_height"]
        if action == "states" and index in (1, 2):
            return (145, 116)[index-1]
    return height


def register_sheet(path, action, character, metadata):
    """Move intact drawings into fixed cells; never cut limbs or warp anatomy."""
    rows = 2 if action == "states" else 4
    with Image.open(path) as source:
        if source.mode != "RGBA" or source.size != (1024, rows*256):
            raise ValueError("Expected fixed-size real RGBA sheet")
        sheet = source.copy()
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    occupied_x, occupied_y = sheet.getchannel("A").getprojection()
    columns, rowcuts = separation(occupied_x, 4), separation(occupied_y, rows)
    cells = []
    for index in range(rows*4):
        col, row = index % 4, index // 4
        cell = sheet.crop((columns[col], rowcuts[row], columns[col+1], rowcuts[row+1]))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"Cel {index} empty/clipped; regenerate")
        cells.append(cell.crop(box))
    if len({(c.size, sha256(c.tobytes()).digest()) for c in cells}) != len(cells):
        raise ValueError("Repeated static drawings; regenerate")
    registered, scales = Image.new("RGBA", sheet.size), []
    for index, cell in enumerate(cells):
        reference = cells[0].height if action == "states" and index >= 5 else cell.height
        ratio = cel_height(character, action, index)/reference
        size = (max(1, round(cell.width*ratio)), max(1, round(cell.height*ratio)))
        if size[0] > 184 or size[1] > 180:
            raise ValueError(f"Cel {index} cannot preserve anatomy and 14% margins: {size}")
        cell = cell.resize(size, Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        registered.paste(cell, (index % 4*256+(256-cell.width)//2,
                                index // 4*256+216-cell.height))
        scales.append(ratio)
    info = PngInfo()
    for key, value in {**metadata, "pc_registration_scales": json.dumps(scales)}.items():
        info.add_text(key, value)
    registered.save(path, pnginfo=info)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("walk", "followup"), required=True)
    parser.add_argument("--characters", nargs="+", choices=KINDS)
    parser.add_argument("--actions", nargs="+", choices=("skill", "states"))
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    defaults = manifest["defaults"]
    if any(defaults.get(key) != value for key, value in LOCK.items()):
        raise ValueError("Manifest violated single-model/quality/transparency lock")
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
            raise ValueError(f"{kind}: original changed")
        refs = [master]
        metadata = dict(pc_model=MODEL, pc_quality="high", pc_style="dst-woodcut",
                        pc_background="transparent", pc_trim="false", pc_square="false",
                        pc_master_sha256=master_hash, pc_action=action)
        walk = ROOT / f"art_raw/pets_hd/{kind}_walk.png"
        if action != "walk":
            walk_hash = sha256(walk.read_bytes()).hexdigest()
            if character.get("approved_walk_sha256") != walk_hash:
                raise ValueError(f"{kind}: inspect and approve walk before followup")
            with Image.open(walk) as anchor:
                if any(anchor.info.get(key) != metadata[key] for key in
                       ("pc_model", "pc_quality", "pc_style", "pc_master_sha256")):
                    raise ValueError(f"{kind}: stale or differently modeled walk")
            refs.append(walk)
            metadata["pc_walk_sha256"] = walk_hash
        prompt = " ".join((manifest["identity_lock"], character["identity"],
                           manifest["sheet_prompt"], manifest["actions"][action],
                           character.get(action, ""), character.get(f"{action}_prompt", ""),
                           args.extra_prompt))
        metadata["pc_prompt_sha256"] = sha256(prompt.encode()).hexdigest()
        size = "1024x512" if action == "states" else "1024x1024"
        output = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        output.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=f"pc-batch5-{kind}-{action}-") as folder:
            request = Path(folder)/"request.json"
            item = dict(id=f"{kind}_{action}", out=str(output), prompt=prompt,
                        refs=[str(ref) for ref in refs], model=MODEL, size=size, resize=size)
            request.write_text(json.dumps(dict(defaults=defaults, items=[item])))
            print(f"REQUEST {kind}/{action} {MODEL} high refs={len(refs)}", flush=True)
            result = subprocess.run(["python3", "-B", "-u", str(CLI), "batch", "--manifest", str(request)],
                                    capture_output=True, text=True)
            if result.returncode:
                raise RuntimeError(result.stderr[-2000:] or result.stdout[-2000:])
        metadata["pc_raw_sha256"] = sha256(output.read_bytes()).hexdigest()
        register_sheet(output, action, character, metadata)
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
