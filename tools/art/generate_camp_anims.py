#!/usr/bin/env python3
"""Generate reference-locked local-part cels; never build assets or run tests.

API use is explicit: --allow-image-api. All persistent output is confined to
art_raw/buildings_hd. The canonical art_raw/buildings masters are read only.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from hashlib import sha256
import importlib.util
import json
from pathlib import Path
import sys

from PIL import Image
from PIL.PngImagePlugin import PngInfo

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from build_camp_anims import ART, canonical, load_manifest

CLI = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--allow-image-api", action="store_true")
    parser.add_argument("--prepare-only", action="store_true",
                        help="Offline: save registered references and exact request prompts only")
    parser.add_argument("--only", nargs="+")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = load_manifest()
    kinds = args.only or list(manifest["buildings"])
    if set(kinds) - set(manifest["buildings"]):
        parser.error("Unknown building selection")
    ART.mkdir(parents=True, exist_ok=True)
    requests = {}
    for kind in kinds:
        entry = manifest["buildings"][kind]
        master = ROOT / "art_raw" / entry["master"]
        reference = ART / f"{kind}_reference.png"
        canonical(entry).save(reference)
        requests[kind] = dict(model=manifest["model"], quality=manifest["quality"],
            references=[str(master.relative_to(ROOT)), str(reference.relative_to(ROOT))],
            master_sha256=sha256(master.read_bytes()).hexdigest(),
            prompt=" ".join((manifest["identity_lock"], manifest["sheet_prompt"],
                             entry["motion"], args.extra_prompt)))
    (ART / "generation-requests.json").write_text(json.dumps(requests, indent=2)+"\n")
    if args.prepare_only:
        print(f"PREPARED {len(requests)} canonical references and prompts; no API calls")
        return
    if not args.allow_image_api:
        parser.error("Generation needs explicit --allow-image-api; compilation is offline")
    spec = importlib.util.spec_from_file_location("sub2api_image", CLI)
    api = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    base_url, api_key = api.load_env()

    def generate(kind):
        entry = manifest["buildings"][kind]
        output = ART / f"{kind}_painted.png"
        master = ROOT / "art_raw" / entry["master"]
        prompt = requests[kind]["prompt"]
        metadata = dict(pc_model=manifest["model"], pc_quality=manifest["quality"],
                        pc_master_sha256=sha256(master.read_bytes()).hexdigest(),
                        pc_prompt_sha256=sha256(prompt.encode()).hexdigest(),
                        pc_grid="4x4", pc_building=kind)
        if args.skip_existing and output.exists():
            with Image.open(output) as existing:
                if all(existing.info.get(k) == v for k, v in metadata.items()):
                    print(f"SKIP {kind}: matching reference and prompt", flush=True)
                    return
            raise ValueError(f"{kind}: existing sheet has different provenance")
        reference = ART / f"{kind}_reference.png"
        print(f"REQUEST {kind}: sunburst high, original + registered reference", flush=True)
        report = api.run_edit(base_url, api_key, images=[master, reference], mask=None,
            prompt=prompt, out=output, model=manifest["model"], size="1024x1024",
            quality=manifest["quality"], background="transparent", output_format="png",
            complexity=manifest["complexity"], style=manifest["style"], trim=False,
            pad_ratio=0, square=False, pivot_y=.5, resize=None, meta_out=False)
        with Image.open(output) as source:
            image = source.convert("RGBA")
        if image.width < 768 or image.height < 768:
            raise ValueError(f"{kind}: insufficient source resolution {image.size}")
        info = PngInfo()
        for key, value in metadata.items():
            info.add_text(key, value)
        image.save(output, pnginfo=info)
        (ART / f"{kind}_generation.json").write_text(json.dumps(dict(
            **metadata, references=[str(master.relative_to(ROOT)), str(reference.relative_to(ROOT))],
            prompt=prompt, image_size=image.size, sha256=sha256(output.read_bytes()).hexdigest(),
            transparent_pct=report.get("transparent_pct")), indent=2) + "\n")
        print(f"GENERATED {kind}: {image.size}, {output.stat().st_size} bytes", flush=True)

    failures = []
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 3))) as pool:
        futures = {pool.submit(generate, kind): kind for kind in kinds}
        for future in as_completed(futures):
            try:
                future.result()
            except (Exception, SystemExit) as error:
                failures.append(futures[future])
                print(f"FAILED {futures[future]}: {error}", flush=True)
    if failures:
        raise SystemExit("Generation failed: " + ", ".join(failures))


if __name__ == "__main__":
    main()
