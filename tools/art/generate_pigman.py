#!/usr/bin/env python3
"""Run reference-locked sub2api image requests with bounded concurrency."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--only", nargs="*")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    manifest = json.loads((root / "tools/art/pigman-handdrawn.json").read_text())
    cli = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")

    def generate(item):
        item = dict(item)
        item["prompt"] = " ".join((manifest["sheet_prompt"],
            manifest["identities"][item["character"]], item["prompt"],
            "CRITICAL LAYOUT: draw SMALLER figures. Each full silhouette including every weapon arc "
            "must fit inside the central 176x176 area of its 256x256 cell, leaving 40 EMPTY TRANSPARENT "
            "PIXELS on ALL four sides. Do not fill the cell. Eight small separate figures, never touching. "
            "CRITICAL FACING: snout points LEFT in EVERY cell, including idle and follow-through."))
        with tempfile.TemporaryDirectory(prefix="pc-handdrawn-") as folder:
            path = Path(folder) / "request.json"
            path.write_text(json.dumps({"defaults": manifest["defaults"], "items": [item]}))
            subprocess.run(["python3", "-u", str(cli), "batch", "--manifest", str(path),
                            "--out-dir", str(root / "art_raw")], check=True)
        return item["id"]

    items = [item for item in manifest["items"] if not args.only or item["id"] in args.only]
    if args.only and set(args.only) - {item["id"] for item in items}:
        parser.error("Unknown sheet id")
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 4))) as pool:
        for name in pool.map(generate, items):
            print("GENERATED", name, flush=True)


if __name__ == "__main__":
    main()
