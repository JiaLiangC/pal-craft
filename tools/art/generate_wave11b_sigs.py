#!/usr/bin/env python3
"""Generate only Wave 11B signatures with canonical master + walk references."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from hashlib import sha256
import importlib.util
import json
from pathlib import Path
import tempfile

from PIL import Image
from PIL.PngImagePlugin import PngInfo

from generate_flagship import separation

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tools/art/wave11b-signatures.json"
CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
MODEL = "gpt-image-2.6-sunburst"


def register_sheet(source, output, metadata):
    """Register complete cels with ONE sheet-wide scale; never deform anatomy."""
    with Image.open(source) as image:
        if image.mode != "RGBA" or image.size != (1024, 1024):
            raise ValueError("Expected a transparent RGBA 1024x1024 sheet")
        sheet = image.copy()
    sheet.putalpha(sheet.getchannel("A").point(lambda a: a if a >= 12 else 0))
    if sheet.getchannel("A").histogram()[0] < sheet.width*sheet.height*.35:
        raise ValueError("Insufficient native transparency; regenerate")
    xs, ys = sheet.getchannel("A").getprojection()
    columns, rows = separation(xs, 4), separation(ys, 4)
    cels = []
    for index in range(16):
        col, row = index % 4, index // 4
        cel = sheet.crop((columns[col], rows[row], columns[col+1], rows[row+1]))
        box = cel.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cel.width-box[2], cel.height-box[3]) < 2:
            raise ValueError(f"Cel {index+1} is empty or clipped; regenerate")
        cels.append(cel.crop(box))
    if len({(cel.size, sha256(cel.tobytes()).digest()) for cel in cels}) != 16:
        raise ValueError("Sixteen independent whole-body drawings are required")
    ratio = min(176/max(c.width for c in cels), 176/max(c.height for c in cels))
    registered = Image.new("RGBA", (1024, 1024))
    for index, cel in enumerate(cels):
        cel = cel.resize(tuple(max(1, round(n*ratio)) for n in cel.size), Image.Resampling.LANCZOS)
        cel.putalpha(cel.getchannel("A").point(lambda a: a if a >= 12 else 0))
        cel = cel.crop(cel.getchannel("A").getbbox())
        registered.paste(cel, (index % 4*256+(256-cel.width)//2,
                              index // 4*256+216-cel.height))
    info = PngInfo()
    for key, value in {**metadata, "pc_registration_scale": str(ratio)}.items():
        info.add_text(key, value)
    registered.save(output, pnginfo=info)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", nargs="+", choices=("rook", "spider_warrior", "lightninggoat", "leif", "lavae"))
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--extra-prompt", default="")
    parser.add_argument("--register-only", action="store_true", help="Register raw sheets already at their allowed output paths")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    defaults = manifest["defaults"]
    required = dict(model=MODEL, quality="high", complexity="high", style="dst-woodcut",
                    background="transparent", trim=False, square=False)
    if any(defaults.get(k) != v for k, v in required.items()):
        raise ValueError("Manifest changed the locked generation contract")
    spec = importlib.util.spec_from_file_location("sub2api_image", CLI)
    api = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    credentials = None if args.register_only else api.load_env(api.DEFAULT_ENV_FILE)

    def generate(kind):
        character = manifest["characters"][kind]
        refs = [ROOT / "art_raw" / ref for ref in character["refs"]]
        expected_refs = [ROOT / "art_raw" / character["master"], ROOT / f"art_raw/pets_hd/{kind}_walk.png"]
        if refs != expected_refs or [sha256(p.read_bytes()).hexdigest() for p in refs] != [
                character["master_sha256"], character["walk_sha256"]]:
            raise ValueError(f"{kind}: canonical dual references changed")
        output = ROOT / "art_raw" / character["out"]
        prompt = " ".join((manifest["identity_lock"], character["identity"],
                           manifest["sheet_prompt"], character["action"],
                           args.extra_prompt or character.get("extra_prompt", "")))
        metadata = dict(pc_model=MODEL, pc_quality="high", pc_complexity="high", pc_style="dst-woodcut",
                        pc_background="transparent", pc_trim="false", pc_square="false",
                        pc_action=character["clip"], pc_master_sha256=character["master_sha256"],
                        pc_walk_sha256=character["walk_sha256"], pc_prompt_sha256=sha256(prompt.encode()).hexdigest(),
                        pc_facing="5", pc_cels="16")
        if args.skip_existing and output.exists():
            with Image.open(output) as image:
                if any(image.info.get(k) != v for k, v in metadata.items()):
                    raise ValueError(f"{kind}: existing output has stale provenance")
            print(f"SKIPPED {kind}", flush=True)
            return
        if args.register_only:
            with Image.open(output) as image:
                if image.info.get("pc_registration_scale"):
                    raise ValueError(f"{kind}: already registered; refusing a second rescale")
            metadata["pc_raw_sha256"] = sha256(output.read_bytes()).hexdigest()
            register_sheet(output, output, metadata)
        else:
            print(f"REQUEST {kind} {MODEL} high dual_refs=2", flush=True)
            with tempfile.TemporaryDirectory(prefix=f"pc-wave11b-{kind}-") as folder:
                raw = Path(folder) / "sheet.png"
                report = api.run_edit(*credentials, images=refs, mask=None, prompt=prompt, out=raw,
                    model=MODEL, size="1024x1024", quality="high", background="transparent",
                    output_format="png", complexity="high", style="dst-woodcut", trim=False,
                    pad_ratio=.08, square=False, pivot_y=.5, resize="1024x1024", meta_out=False)
                metadata["pc_raw_sha256"] = sha256(raw.read_bytes()).hexdigest()
                # Retain a rejected raw sheet only at its explicitly allowed path.
                output.write_bytes(raw.read_bytes())
                register_sheet(raw, output, metadata)
            print(f"GENERATED {kind} bytes={output.stat().st_size} transparent_pct={report['transparent_pct']}", flush=True)

    failures = []
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 5))) as pool:
        pending = {pool.submit(generate, k): k for k in args.only or manifest["characters"]}
        for future in as_completed(pending):
            try:
                future.result()
            except Exception as error:
                failures.append(pending[future])
                print(f"REJECTED {pending[future]}: {error}", flush=True)
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
