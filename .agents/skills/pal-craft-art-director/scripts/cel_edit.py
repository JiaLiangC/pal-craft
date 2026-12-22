"""Prepare one masked edit or assemble selected cells. Never install or publish art."""
import argparse
from hashlib import sha256
import json
from math import ceil
from pathlib import Path
from PIL import Image


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def boxes(size, order):
    w, h = size
    cols, rows = order["grid"]
    cells = order["cells_zero_based"]
    if (not all(type(n) is int and n > 0 for n in (cols, rows)) or w % cols or h % rows
            or not cells or len(set(cells)) != len(cells)
            or any(type(i) is not int or not 0 <= i < cols*rows for i in cells)):
        raise ValueError("Expected unique in-range indices on an even grid")
    for i in cells:
        x, y = i % cols * (w//cols), i//cols * (h//rows)
        yield i, (x, y, x + w//cols, y + h//rows)


def prepare(root, order, out):
    refs = [(root / name).resolve() for name in order["refs"]]
    if not refs or any(not p.is_relative_to(root / "art_raw") for p in refs):
        raise ValueError("References must be approved art_raw files, source sheet first")
    hashes = [digest(p) for p in refs]
    if hashes != order["sha256"]:
        raise ValueError("Reference change requires a new art review")
    with Image.open(refs[0]) as sheet:
        if sheet.mode != "RGBA" or list(sheet.size) != order["size"]:
            raise ValueError("Unexpected original sheet")
        mask = Image.new("RGBA", sheet.size, (255, 255, 255, 255))
        for _, box in boxes(sheet.size, order):
            mask.paste((0, 0, 0, 0), box)
    item = dict(id=order["id"], out="candidate.png", refs=list(map(str, refs)),
                mask="mask.png", prompt=order["prompt"], quality="high", complexity="high",
                size="%dx%d" % mask.size, model="gpt-image-2.6-sunburst",
                output_format="png", background="transparent", trim=False, square=False)
    out.mkdir(parents=True, exist_ok=False)
    mask.save(out / "mask.png")
    (out / "order.json").write_text(json.dumps(order, indent=2, ensure_ascii=False), encoding="utf8")
    (out / "manifest.json").write_text(json.dumps({"items":[item]}, indent=2, ensure_ascii=False), encoding="utf8")


def assemble(root, order, out, reviewed_size=None, margin=0):
    if order != json.loads((out / "order.json").read_text(encoding="utf8")):
        raise ValueError("Candidate and request belong to different revisions")
    refs = [(root / name).resolve() for name in order["refs"]]
    if any(not p.is_relative_to(root / "art_raw") for p in refs) or [digest(p) for p in refs] != order["sha256"]:
        raise ValueError("Review the original inputs before assembling")
    with Image.open(refs[0]) as original, Image.open(out / "candidate.png") as edit:
        if edit.mode != "RGBA" or list(original.size) != order["size"]:
            raise ValueError("Invalid sheet format")
        if original.size != edit.size and not reviewed_size:
            raise ValueError("Check grid alignment before accepting a different response size")
        if (list(edit.size) != (reviewed_size or order["size"])
                or edit.width*original.height != original.width*edit.height):
            raise ValueError("Response dimensions must match the reviewed aspect and grid")
        # Crop at the model's actual cell boundaries. A full-sheet resize can leak adjacent ink.
        ratio = edit.width / original.width
        cells, scale = [], 1 / ratio
        fraction = margin
        if not 0 <= fraction < .5:
            raise ValueError("Invalid cell margin")
        result = original.copy()
        for i, box in boxes(original.size, order):
            cell = edit.crop(tuple(round(v*ratio) for v in box))
            mask = cell.getchannel("A").point(lambda a: 255 if a >= 32 else 0)
            bounds = mask.getbbox()
            if not bounds or min(*bounds[:2], cell.width-bounds[2], cell.height-bounds[3]) < 2:
                raise ValueError(f"Cell {i}: empty, opaque background or clipped")
            w, h = box[2]-box[0], box[3]-box[1]
            if fraction:
                cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
                cell = cell.crop(cell.getchannel("A").getbbox())
                scale = min(scale, (w-2*ceil(w*fraction))/cell.width, (h-2*ceil(h*fraction))/cell.height)
            cells.append((cell, box, w, h))
        for cell, box, w, h in cells:
            # Apply a single texel scale across this entire take. The importer
            # restores the physical scale after it discards the storage margin.
            size = tuple(max(1, round(n*scale)) for n in cell.size)
            if fraction:
                patch = cell.resize(size, Image.Resampling.LANCZOS)
                tile = Image.new("RGBA", (w, h))
                tile.paste(patch, ((w-size[0])//2, h-ceil(h*fraction)-size[1]))
            else:
                tile = cell.resize((w,h), Image.Resampling.LANCZOS)
            result.paste(tile, box)
        with (out / "review.png").open("xb") as target:
            result.save(target, format="PNG")
        record = {"id":order["id"], "source":order["sha256"][0], "cells":order["cells_zero_based"],
                  "storage_scale":scale * ratio if fraction else 1, "sha256":digest(out / "review.png")}
        (out / "registration.json").write_text(json.dumps(record, indent=2)+"\n",encoding="utf8")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("step", choices=("prepare", "assemble"))
    cli.add_argument("order", type=Path)
    cli.add_argument("out", type=Path)
    cli.add_argument("--reviewed-size", nargs=2, type=int, metavar=("WIDTH", "HEIGHT"),
                     help="Only accept alternate dimensions after reviewing the entire grid")
    cli.add_argument("--margin", type=float, default=0, help="Shared storage margin for isolated, re-anchored parts")
    args = cli.parse_args()
    root, out = Path.cwd().resolve(), args.out.resolve()
    if not (root / "AGENTS.md").is_file() or not out.is_relative_to(root / ".tmp") or out == root / ".tmp":
        cli.error("Run at the project root and choose a fresh .tmp/ review directory")
    try:
        order = json.loads(args.order.read_text(encoding="utf8"))
        if args.step == "prepare":
            if args.reviewed_size or args.margin:
                cli.error("Registration is only available after reviewing the response")
            prepare(root, order, out)
        else:
            assemble(root, order, out, args.reviewed_size, args.margin)
    except (ValueError, OSError, KeyError) as error:
        cli.error(str(error))
    print(f"{args.step}: {out}")


if __name__ == "__main__":
    main()
