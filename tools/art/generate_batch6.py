#!/usr/bin/env python3
"""Generate sunburst walk anchors, then approved dual-reference Batch 6 sheets."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import importlib.util
import json
from pathlib import Path

from PIL import Image
from PIL.PngImagePlugin import PngInfo

from generate_flagship import separation

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tools/art/batch6-handdrawn.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
KINDS = ("crow", "lavae", "saladmander", "cave_bat")
MODEL = "gpt-image-2.6-sunburst"
LOCK = dict(model=MODEL, quality="high", complexity="high", style="dst-woodcut",
            background="transparent", trim=False, square=False, meta_out=False)


def register_sheet(output, action, character, metadata):
    """Register intact painted cels isotropically; never split or warp anatomy."""
    rows = 2 if action == "states" else 4
    with Image.open(output) as source:
        if source.mode != "RGBA" or source.size != (1024, rows*256):
            raise ValueError("Expected a fixed-size transparent RGBA grid")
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
            raise ValueError(f"Cel {index} empty or clipped; regenerate")
        cells.append(cell.crop(box))
    if len({(cell.size, sha256(cell.tobytes()).digest()) for cell in cells}) != len(cells):
        raise ValueError("Repeated static drawings; regenerate")
    registered = Image.new("RGBA", sheet.size)
    height, scales, boxes = character["registration_height"], [], []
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
        x, y = (256-cell.width)//2, 216-cell.height
        boxes.append([x, y, x+cell.width, y+cell.height])
        registered.paste(cell, (index % 4*256+x, index // 4*256+y))
        scales.append(ratio)
    info = PngInfo()
    for key, value in {**metadata, "pc_registration_scales": json.dumps(scales)}.items():
        info.add_text(key, value)
    registered.save(output, pnginfo=info)
    print(json.dumps(dict(action=action, bounds=boxes,
                          min_margin=min(min(l,t,256-r,256-b) for l,t,r,b in boxes))), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("walk", "followup"), required=True)
    parser.add_argument("--characters", nargs="+", choices=KINDS)
    parser.add_argument("--actions", nargs="+", choices=("skill", "states"))
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    if any(manifest["defaults"].get(key) != value for key, value in LOCK.items()):
        raise ValueError("Manifest violated sunburst/quality/style/grid lock")
    spec = importlib.util.spec_from_file_location("sub2api_image", CLI)
    api = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    base_url, api_key = api.load_env()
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
                raise ValueError(f"{kind}: visually approve walk before followup")
            with Image.open(walk) as anchor:
                if any(anchor.info.get(key) != value for key, value in metadata.items()
                       if key != "pc_action"):
                    raise ValueError(f"{kind}: stale or differently modeled walk")
            refs.append(walk)
            metadata["pc_walk_sha256"] = walk_hash
        prompt = " ".join((manifest["identity_lock"], character["identity"],
                           manifest["sheet_prompt"], manifest["actions"][action],
                           character.get(action, ""), character.get(f"{action}_prompt", ""),
                           args.extra_prompt))
        metadata["pc_prompt_sha256"] = sha256(prompt.encode()).hexdigest()
        output = ROOT / f"art_raw/pets_hd/{kind}_{action}.png"
        size = "1024x512" if action == "states" else "1024x1024"
        print(f"REQUEST {kind}/{action} {MODEL} high refs={len(refs)}", flush=True)
        report = api.run_edit(base_url, api_key, images=refs, mask=None, prompt=prompt,
            out=output, model=MODEL, size=size, quality="high", background="transparent",
            output_format="png", complexity="high", style="dst-woodcut", trim=False,
            pad_ratio=.08, square=False, pivot_y=.5, resize=size, meta_out=False)
        metadata["pc_raw_sha256"] = sha256(output.read_bytes()).hexdigest()
        register_sheet(output, action, character, metadata)
        print(f"GENERATED {kind}/{action} {output.stat().st_size} bytes "
              f"transparent_pct={report.get('transparent_pct')} elapsed={report.get('elapsed_s')}", flush=True)

    failures = []
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
        futures = [(task, pool.submit(generate, task)) for task in tasks]
        for task, future in futures:
            try:
                future.result()
            except (Exception, SystemExit) as error:
                failures.append((task, str(error)))
                print(f"REJECTED {task}: {error}", flush=True)
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
