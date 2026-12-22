#!/usr/bin/env python3
"""Stage the medic bee sheets and the caravan Beefalo's signature charge."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path

from PIL import Image

from generate_flagship import MODEL, ROOT, approved_walk, request_sheet, staging_directory

MANIFEST = ROOT / "tools/art/evolved-flagship-handdrawn.json"
MEDIC = "bee_holy_honey_healer"
CARAVAN = "beefalo_caravan_leader"
FOLLOWUPS = {MEDIC: ("skill", "states"), CARAVAN: ("sig_charge",)}
MEDIC_WALK = ROOT / f"art_raw/pets_hd/evo_{MEDIC}_walk.png"


def master_for(character):
    master = ROOT / "art_raw" / character["master"]
    if sha256(master.read_bytes()).hexdigest() != character["master_sha256"]:
        raise ValueError(f"{master}: original master changed")
    return master


def approve_medic(manifest):
    """Record only a manually reviewed, already promoted medic walk."""
    character = manifest["characters"][MEDIC]
    master_for(character)
    digest = sha256(MEDIC_WALK.read_bytes()).hexdigest()
    approved_walk(MEDIC_WALK, digest, character["master_sha256"])
    if character.get("approved_walk_sha256") != digest:
        character["approved_walk_sha256"] = digest
        MANIFEST.write_text(json.dumps(manifest, indent=2)+"\n")


def plan(manifest, kind, action, args):
    character = manifest["characters"][kind]
    refs = [master_for(character)]
    master_hash = character["master_sha256"]
    metadata = dict(pc_model=MODEL, pc_quality="high", pc_complexity="high",
                    pc_background="transparent", pc_style="dst-woodcut", pc_trim="false",
                    pc_square="false", pc_action=action, pc_master_sha256=master_hash)
    if kind == CARAVAN:
        metadata["pc_walk_sha256"] = approved_walk(
            args.approved_walk, args.approved_walk_sha256, master_hash, external=True)
        refs.append(args.approved_walk)
    elif action != "walk":
        metadata["pc_walk_sha256"] = approved_walk(
            MEDIC_WALK, character.get("approved_walk_sha256"), master_hash)
        refs.append(MEDIC_WALK)
    prompt = " ".join((manifest["identity_lock"], character["identity"],
                       manifest["sheet_prompt"], manifest["actions"][action], args.extra_prompt))
    metadata["pc_prompt_sha256"] = sha256(prompt.encode()).hexdigest()
    identifier = f"evo_{kind}_{action}"
    target = args.output / (identifier + ".png")
    if args.skip_existing and target.is_file():
        with Image.open(target) as image:
            if (image.size == (1024, 1024) and image.mode == "RGBA"
                    and all(image.info.get(k) == v for k, v in metadata.items())):
                print(f"SKIP {kind}/{action}: existing locked sheet", flush=True)
                return None
    return manifest, identifier, prompt, refs, target, metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    stage = parser.add_mutually_exclusive_group(required=True)
    stage.add_argument("--phase", choices=("walk", "followup"))
    stage.add_argument("--approve-walk", action="store_true", help="approve only the promoted medic bee walk")
    parser.add_argument("--characters", nargs="+", choices=tuple(FOLLOWUPS))
    parser.add_argument("--actions", nargs="+", choices=("skill", "states", "sig_charge"))
    parser.add_argument("--output", type=Path, help="review directory outside assets")
    parser.add_argument("--approved-walk", type=Path, help="external caravan identity reference only")
    parser.add_argument("--approved-walk-sha256")
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--extra-prompt", default="")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    caravan_ref = args.approved_walk or args.approved_walk_sha256
    if args.approve_walk:
        if args.characters not in (None, [MEDIC]) or args.actions or caravan_ref or args.output:
            parser.error("Only the reviewed medic bee walk can be approved")
        approve_medic(manifest)
        return
    if not args.output:
        parser.error("Generation requires --output")
    if args.phase == "walk" and (args.actions or args.characters not in (None, [MEDIC])):
        parser.error("Only the medic bee has a walk sheet")
    if args.phase == "walk":
        pairs = [(MEDIC, "walk")]
    else:
        kinds = args.characters or (tuple(FOLLOWUPS) if args.actions else (MEDIC,))
        pairs = [(kind, action) for kind in dict.fromkeys(kinds) for action in FOLLOWUPS[kind]
                 if not args.actions or action in args.actions]
        if (set(args.actions or ()) - {action for _, action in pairs}
                or set(args.characters or ()) - {kind for kind, _ in pairs}):
            parser.error("The medic has skill/states; the caravan only has sig_charge")
    if caravan_ref and not any(kind == CARAVAN for kind, _ in pairs):
        parser.error("External walk references are only for the caravan charge")
    try:
        args.output = staging_directory(args.output)
        tasks = [plan(manifest, kind, action, args) for kind, action in pairs]
    except (OSError, ValueError) as error:
        parser.error(str(error))
    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, 3))) as pool:
        futures = [pool.submit(request_sheet, *task) for task in tasks if task]
        for future in futures:
            future.result()


if __name__ == "__main__":
    main()
