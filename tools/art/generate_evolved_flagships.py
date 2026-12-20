#!/usr/bin/env python3
"""Generate only the five evolved flagships, with explicit walk approval."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import sys

from PIL import Image
from PIL.PngImagePlugin import PngInfo

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, "/root/.agents/skills/sub2api-image/scripts")
from generate_flagship import separation
import sub2api_image as api

MANIFEST = ROOT / "tools/art/evolved-flagship-handdrawn.json"
MODEL = "gpt-image-2.6-sunburst"


def sheet_path(kind, action):
    return ROOT / f"art_raw/pets_hd/evo_{kind}_{action}.png"


def register(raw, metadata):
    """Register whole silhouettes only; never split anatomy into rig pieces."""
    image = Image.open(BytesIO(raw)).convert("RGBA")
    original_size = image.size
    image = image.resize((1024, 1024), Image.Resampling.LANCZOS)
    image.putalpha(image.getchannel("A").point(lambda a: a if a >= 12 else 0))
    xs, ys = image.getchannel("A").getprojection()
    columns, rows = separation(xs, 4), separation(ys, 4)
    cells = []
    for index in range(16):
        x, y = index % 4, index // 4
        cell = image.crop((columns[x], rows[y], columns[x+1], rows[y+1]))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"Cel {index} empty or clipped: regenerate")
        cells.append(cell.crop(box))
    if len({(c.size, sha256(c.tobytes()).digest()) for c in cells}) != 16:
        raise ValueError("Repeated static cels: regenerate")
    ratio = min(176 / max(c.width for c in cells), 176 / max(c.height for c in cells))
    output = Image.new("RGBA", (1024, 1024))
    for index, cell in enumerate(cells):
        cell = cell.resize((max(1, round(cell.width*ratio)), max(1, round(cell.height*ratio))),
                           Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        output.paste(cell, (index % 4*256+(256-cell.width)//2, index // 4*256+216-cell.height))
    info = PngInfo()
    for key, value in {**metadata, "pc_api_size": json.dumps(original_size)}.items():
        info.add_text(key, value)
    buffer = BytesIO()
    output.save(buffer, "PNG", pnginfo=info)
    return buffer.getvalue()


def generate(kind, action, manifest, extra):
    character = manifest["characters"][kind]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    refs = [master]
    metadata = dict(pc_model=MODEL, pc_quality="high", pc_complexity="high",
                    pc_background="transparent", pc_style="dst-woodcut", pc_trim="false",
                    pc_square="false", pc_action=action, pc_master_sha256=master_hash)
    if master_hash != character["master_sha256"]:
        raise ValueError(f"{kind}: original master changed")
    if action != "walk":
        walk = sheet_path(kind, "walk")
        walk_hash = sha256(walk.read_bytes()).hexdigest()
        with Image.open(walk) as source:
            if (source.info.get("pc_model") != MODEL
                    or source.info.get("pc_master_sha256") != master_hash):
                raise ValueError(f"{kind}: model/master walk lock violated")
        if walk_hash != character.get("approved_walk_sha256"):
            raise ValueError(f"{kind}: approve the exact walk visually before followup")
        refs.append(walk)
        metadata["pc_walk_sha256"] = walk_hash
    prompt = " ".join((manifest["identity_lock"], character["identity"],
                       manifest["sheet_prompt"], manifest["actions"][action], extra))
    metadata["pc_prompt_sha256"] = sha256(prompt.encode()).hexdigest()
    base_url, api_key = api.load_env()
    # Use the skill's request/response handling entirely in memory: no scratch
    # manifests, logs, sidecars, or writes outside the explicit Wave 11C set.
    import urllib.request
    import uuid
    boundary = "----EvolvedFlagship" + uuid.uuid4().hex
    parts = []
    fields = dict(model=MODEL, prompt=api.apply_style(prompt, "dst-woodcut"),
                  size="1024x1024", quality="high", complexity="high",
                  background="transparent", output_format="png")
    for name, value in fields.items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode())
    for ref in refs:
        parts.append((f'--{boundary}\r\nContent-Disposition: form-data; name="image[]"; '
                      f'filename="{ref.name}"\r\nContent-Type: image/png\r\n\r\n').encode()
                     + ref.read_bytes() + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    request = urllib.request.Request(base_url+"/images/edits", data=b"".join(parts),
        headers={"Authorization": "Bearer "+api_key,
                 "Content-Type": "multipart/form-data; boundary="+boundary,
                 "User-Agent": "sub2api-image/1.0"}, method="POST")
    print(f"REQUEST {kind}/{action} model={MODEL} refs={len(refs)}", flush=True)
    response = api.request_with_retry(request, timeout=240)
    raw, _ = api.extract_image_bytes(response)
    target = sheet_path(kind, action)
    try:
        encoded = register(raw, metadata)
    except ValueError:
        # Retain the rejected request in its allowed target for visual diagnosis;
        # without identity metadata the compiler will refuse to consume it.
        rejected = Image.open(BytesIO(raw)).convert("RGBA").resize((1024,1024))
        rejected.save(target, "PNG")
        raise
    target.write_bytes(encoded)
    print(f"GENERATED {kind}/{action} 16 cels {len(encoded)} bytes", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("walk", "followup"))
    parser.add_argument("--characters", nargs="+")
    parser.add_argument("--actions", nargs="+", choices=("skill", "states", "sig_pounce", "sig_charge"))
    parser.add_argument("--approve-walk", action="store_true")
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    kinds = args.characters or list(manifest["characters"])
    if set(kinds)-set(manifest["characters"]):
        parser.error("Unknown evolved flagship")
    if args.approve_walk:
        if args.phase:
            parser.error("Approval and generation must be separate operations")
        for kind in kinds:
            manifest["characters"][kind]["approved_walk_sha256"] = sha256(sheet_path(kind, "walk").read_bytes()).hexdigest()
        MANIFEST.write_text(json.dumps(manifest, indent=2)+"\n")
        return
    if not args.phase:
        parser.error("Choose --phase or --approve-walk")
    tasks = []
    for kind in kinds:
        actions = ["walk"] if args.phase == "walk" else ["skill", "states"] + (
            [manifest["characters"][kind]["signature"]] if manifest["characters"][kind].get("signature") else [])
        for action in actions:
            if args.actions and action not in args.actions:
                continue
            target = sheet_path(kind, action)
            if args.skip_existing and target.is_file():
                with Image.open(target) as source:
                    valid = (source.size == (1024,1024) and source.mode == "RGBA"
                             and source.info.get("pc_model") == MODEL
                             and source.info.get("pc_action") == action
                             and source.info.get("pc_master_sha256") == manifest["characters"][kind]["master_sha256"])
                    if action != "walk":
                        valid = valid and source.info.get("pc_walk_sha256") == sha256(sheet_path(kind,"walk").read_bytes()).hexdigest()
                if valid:
                    print(f"SKIP {kind}/{action}: existing locked sheet", flush=True)
                    continue
            tasks.append((kind, action))
    if not tasks:
        if args.skip_existing:
            return
        parser.error("No matching actions")
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
        futures = [pool.submit(generate, kind, action, manifest, args.extra_prompt) for kind, action in tasks]
        failures = []
        for task, future in zip(tasks, futures):
            try:
                future.result()
            except (Exception, SystemExit) as error:
                failures.append((task, str(error)))
        if failures:
            raise SystemExit(json.dumps(dict(failed=failures)))


if __name__ == "__main__":
    main()
