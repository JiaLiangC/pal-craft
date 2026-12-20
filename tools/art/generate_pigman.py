#!/usr/bin/env python3
"""Run reference-locked sub2api image requests with bounded concurrency."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import tempfile

from PIL import Image


def transparent_cuts(occupied):
    cuts = [0]
    for nominal in (256, 512, 768):
        gaps, start = [], None
        for position in range(nominal-64, nominal+65):
            if not occupied[position] and start is None:
                start = position
            if occupied[position] and start is not None:
                gaps.append((start+position)//2)
                start = None
        if start is not None:
            gaps.append((start+nominal+65)//2)
        if not gaps:
            raise ValueError(f"No transparent separation near {nominal}; regenerate sheet")
        cuts.append(min(gaps, key=lambda p: abs(p-nominal)))
    return cuts+[1024]


def register_sheet(path):
    """Keep whole silhouettes and relative pose sizes, with a shared foot line."""
    sheet = Image.open(path).convert("RGBA")
    if sheet.size != (1024, 1024):
        raise ValueError(f"{path}: expected a 1024x1024 16-cel sheet")
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    # The relay may drift across nominal row lines. Cut only genuine empty gaps.
    columns, rows = (transparent_cuts(axis) for axis in sheet.getchannel("A").getprojection())
    cells = []
    for i in range(16):
        x, y = i % 4, i // 4
        cell = sheet.crop((columns[x], rows[y], columns[x+1], rows[y+1]))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"{path}: cel {i} is empty or clipped; regenerate, never crop it")
        cells.append(cell.crop(box))
    scale = min(1, 176/max(c.width for c in cells), 176/max(c.height for c in cells))
    result = Image.new("RGBA", (1024, 1024))
    for i, cell in enumerate(cells):
        size = (max(1, round(cell.width*scale)), max(1, round(cell.height*scale)))
        cell = cell.resize(size, Image.Resampling.LANCZOS)
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cell = cell.crop(cell.getchannel("A").getbbox())
        result.paste(cell, (i % 4 * 256+(256-cell.width)//2,
                            i // 4 * 256+216-cell.height))
    result.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--only", nargs="*")
    parser.add_argument("--register-only", action="store_true",
                        help="Register existing red-tier sheets without calling the image API")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    manifest = json.loads((root / "tools/art/pigman-handdrawn.json").read_text())
    cli = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")

    def generate(item):
        output = root / "art_raw" / item["out"]
        if args.register_only:
            register_sheet(output)
            return item["id"]
        item = dict(item)
        item["prompt"] = " ".join((manifest["sheet_prompt"],
            manifest["identities"][item["character"]], item["prompt"],
            "CRITICAL LAYOUT: SIXTEEN small separate figures, FOUR rows by FOUR columns. "
            "Each full silhouette including every weapon arc must fit within the central "
            "176x176 area of its 256x256 cell, leaving 40 EMPTY TRANSPARENT PIXELS "
            "(14-18 percent margin) on ALL four sides. Planted hooves share baseline y=216 in each cell. "
            "CRITICAL FACING: snout points RIGHT in EVERY cell, including recoil and follow-through."))
        with tempfile.TemporaryDirectory(prefix="pc-handdrawn-") as folder:
            path = Path(folder) / "request.json"
            staged = Path(folder) / "sheet.png"
            item["out"] = str(staged)
            item["refs"] = [str(root / "art_raw" / ref) for ref in item["refs"]]
            path.write_text(json.dumps({"defaults": manifest["defaults"], "items": [item]}))
            subprocess.run(["python3", "-u", str(cli), "batch", "--manifest", str(path),
                            "--out-dir", str(root / "art_raw")], check=True)
            register_sheet(staged)
            staged.replace(output)
        return item["id"]

    items = [item for item in manifest["items"]
             if not item["id"].endswith("_states")
             and (not args.only or item["id"] in args.only)]
    if args.only and set(args.only) - {item["id"] for item in items}:
        parser.error("Unknown or protected state-sheet id; only the six red-tier sheets may change")
    # Finish walk anchors before dependent dual-reference requests read them.
    for phase in ("walk", "actions"):
        selected = [item for item in items if item["id"].endswith("_walk") == (phase == "walk")]
        with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
            for name in pool.map(generate, selected):
                print("REGISTERED" if args.register_only else "GENERATED", name, flush=True)


if __name__ == "__main__":
    main()
