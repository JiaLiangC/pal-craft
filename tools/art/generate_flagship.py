#!/usr/bin/env python3
"""Stage only the original Beefalo charge; locomotion belongs to the native bank."""
import argparse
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
MODEL = "gpt-image-2.6-sunburst"


def staging_directory(path):
    path = path.expanduser().resolve()
    if path.is_relative_to(ROOT) and not path.is_relative_to(ROOT / ".tmp"):
        raise ValueError("Use a review directory outside the project or under .tmp")
    if path.exists() and not path.is_dir():
        raise ValueError(f"Not a review directory: {path}")
    return path


def save_sheet(image, output, metadata):
    directory = staging_directory(output.parent)
    directory.mkdir(parents=True, exist_ok=True)
    info = PngInfo()
    for key, value in metadata.items():
        info.add_text(key, value)
    # Do not truncate a previous review candidate if PNG encoding fails.
    with tempfile.TemporaryDirectory(dir=directory) as temp:
        staged = Path(temp) / "sheet.png"
        image.save(staged, pnginfo=info)
        staged.replace(directory / output.name)


def approved_walk(path, expected, master_hash, *, external=False):
    if not path or not expected:
        raise ValueError("An approved walk reference and its SHA-256 are required")
    if external and path.resolve().is_relative_to(ROOT / "art_raw"):
        raise ValueError("Beefalo requires an external reference, not a production walk sheet")
    digest = sha256(path.read_bytes()).hexdigest()
    if digest != expected:
        raise ValueError(f"{path}: walk approval does not match this exact sheet")
    with Image.open(path) as anchor:
        if anchor.size != (1024, 1024) or anchor.mode != "RGBA":
            raise ValueError(f"{path}: expected a 4x4 transparent walk reference")
        tags = {"pc_model": MODEL, "pc_master_sha256": master_hash, "pc_action": "walk",
                "pc_quality": "high", "pc_style": "dst-woodcut"}
        if any(anchor.info.get(k) != v for k, v in tags.items() if not external or k in anchor.info):
            raise ValueError(f"{path}: stale walk reference or model mismatch")
        checked_cels(anchor.copy())
    return digest


def request_sheet(manifest, identifier, prompt, refs, output, metadata):
    defaults = manifest["defaults"]
    if defaults["model"] != MODEL:
        raise ValueError("New hand-drawn sheets require sunburst")
    with tempfile.TemporaryDirectory(prefix="pc-flagship-") as folder:
        staged, request = Path(folder)/"sheet.png", Path(folder)/"request.json"
        item = dict(id=identifier, out=str(staged), prompt=prompt, refs=[str(p.resolve()) for p in refs],
                    model=MODEL, quality="high", complexity="high", size="1024x1024",
                    background="transparent", style="dst-woodcut", trim=False, square=False)
        request.write_text(json.dumps(dict(defaults=defaults, items=[item])))
        print(f"REQUEST {identifier} {MODEL} refs={len(refs)}", flush=True)
        subprocess.run(["python3", "-u", str(CLI), "batch", "--manifest", str(request)], check=True)
        register_sheet(staged, output, metadata)
    print(f"STAGED {identifier} {output}", flush=True)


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


def checked_cels(sheet):
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    occupied_x, occupied_y = sheet.getchannel("A").getprojection()
    columns, rowcuts = separation(occupied_x, 4), separation(occupied_y, 4)
    cells = []
    for index in range(16):
        col, row = index % 4, index // 4
        cell = sheet.crop((columns[col], rowcuts[row], columns[col+1], rowcuts[row+1]))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"Cel {index} empty or clipped; regenerate")
        cells.append(cell.crop(box))
    if len({(cell.size, sha256(cell.tobytes()).digest()) for cell in cells}) != len(cells):
        raise ValueError("Repeated static cels; regenerate")
    return cells


def register_sheet(source, output, metadata):
    """Move intact cels into equal cells; one uniform scale preserves pose anatomy."""
    with Image.open(source) as image:
        if image.mode != "RGBA" or image.width != image.height:
            raise ValueError(f"Expected a square RGBA sheet, got {image.mode} {image.size}")
        metadata = {**metadata, "pc_api_size": json.dumps(image.size)}
        sheet = image.resize((1024, 1024), Image.Resampling.LANCZOS)
    cells = checked_cels(sheet)
    ratio = min(176 / max(c.width for c in cells), 176 / max(c.height for c in cells))
    registered = Image.new("RGBA", sheet.size)
    for index, cell in enumerate(cells):
        cell = cell.resize((max(1, round(cell.width*ratio)), max(1, round(cell.height*ratio))),
                           Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        registered.paste(cell, (index % 4*256+(256-cell.width)//2,
                                index // 4*256+216-cell.height))
    save_sheet(registered, output, metadata)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="review directory outside assets")
    parser.add_argument("--approved-walk", type=Path, required=True, help="external identity reference only")
    parser.add_argument("--approved-walk-sha256", required=True)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    character = manifest["characters"]["beefalo"]
    master = ROOT / "art_raw" / character["master"]
    master_hash = sha256(master.read_bytes()).hexdigest()
    try:
        output = staging_directory(args.output) / "beefalo_charge.png"
        walk_hash = approved_walk(args.approved_walk, args.approved_walk_sha256, master_hash, external=True)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    prompt = " ".join((manifest["identity_lock"], character["identity"],
                       manifest["sheet_prompt"], manifest["actions"]["charge"], args.extra_prompt))
    metadata = dict(pc_model=MODEL, pc_master_sha256=master_hash, pc_walk_sha256=walk_hash,
                    pc_quality="high", pc_style="dst-woodcut", pc_action="charge",
                    pc_prompt_sha256=sha256(prompt.encode()).hexdigest())
    request_sheet(manifest, "beefalo_charge", prompt, [master, args.approved_walk], output, metadata)


if __name__ == "__main__":
    main()
