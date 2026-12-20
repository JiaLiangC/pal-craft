"""Stage a self-contained A/B board viewer without touching the rest of the gallery."""

import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import re
from tempfile import TemporaryDirectory


TOOLS = Path(__file__).resolve().parent
TAG = "/*__BOARDS__*/null"
LAYERS = ("thumb", "heat", "clean")
ALIASES = {
    "pigman_foreman": "forest_foreman", "beefalo_caravan": "caravan_leader",
    "hound_alpha": "pack_leader", "firehound_chef": "hearth_chef",
    "icehound_warden": "frost_inspector", "bee_medic": "holy_honey_healer",
}


def appearances():
    # Read the display names from the roster without importing the game or baker.
    names = {}
    text = (TOOLS.parent / "scripts/palcraft/species.lua").read_text(encoding="utf8")
    for kind, key, label in re.findall(r'^\s*(add|form)\("([\w]+)",\s*"([^"]+)"', text, re.M):
        if kind == "add":
            species = key
            names["pet_"+key] = names["pet_"+key+"_base"] = label
            names["pet_"+key+"_shiny"] = label+" · 异色"
        else:
            names[f"pet_evo_{species}_{key}"] = label
            for alias, branch in ALIASES.items():
                if key == branch:
                    names["pet_"+alias] = label
    names["pet_frostfire_hound"] = names.get("pet_frostfirehound", "冰火变种猎犬")
    return names


def validate(row):
    if not isinstance(row, dict):
        raise ValueError("a board must be a JSON object")
    identity = tuple(row.get(k) for k in ("key", "view", "action"))
    if not all(isinstance(v, str) and re.fullmatch(r"[a-zA-Z0-9_-]+", v) for v in identity):
        raise ValueError(f"bad board identity: {identity}")
    frames = row.get("frames")
    if not isinstance(frames, list) or not frames or any(type(i) is not int or i < 0 for i in frames):
        raise ValueError(f"{identity}: expected a nonempty list of frame numbers")
    for prefix in ("", "previous_"):
        if prefix and "previous_score" not in row and "previous_errors" not in row:
            continue
        count, loss = row.get(prefix+"errors"), row.get(prefix+"score")
        if (type(count) is not int or count < 0 or type(loss) not in (int, float)
                or not math.isfinite(loss) or loss < 0):
            raise ValueError(f"{identity}: invalid {prefix}errors / {prefix}score")
    return identity


def publish(boards, dest):
    boards = boards.resolve()
    rows = json.loads((boards / "index.json").read_text(encoding="utf8"))
    if not isinstance(rows, list) or not rows:
        raise ValueError("boards/index.json must be a nonempty list")
    template = (TOOLS / "game_review_motion_qa.html").read_text(encoding="utf8")
    if template.count(TAG) != 1:
        raise ValueError("missing or duplicate board template marker")
    labels = appearances()
    seen = set()
    manifest = []
    dest.mkdir(parents=True, exist_ok=True)
    assets = dest / "motion-qa"
    target = dest / "motion-qa.html"
    # Stage on the destination filesystem; expose the new index only after every
    # immutable asset exists. Earlier hashes can still be in use by open tabs.
    with TemporaryDirectory(dir=dest, prefix=".motion-qa-") as folder:
        staging = Path(folder)
        for row in rows:
            identity = validate(row)
            if identity in seen:
                raise ValueError(f"duplicate board: {identity}")
            seen.add(identity)
            record = {k:row[k] for k in ("key", "view", "action", "frames", "errors", "score",
                                        "previous_errors", "previous_score","new_unshown_hard") if k in row}
            record["label"] = labels.get(row["key"], row["key"])
            for layer in LAYERS:
                file = row.get(layer)
                if not isinstance(file, str) or Path(file).name != file or not file.endswith(".webp"):
                    raise ValueError(f"{identity}: invalid {layer} file")
                source = boards / file
                if source.is_symlink() or not source.is_file():
                    raise ValueError(f"{identity}: missing or linked board {file}")
                content = source.read_bytes()
                if content[:4] != b"RIFF" or content[8:12] != b"WEBP":
                    raise ValueError(f"{identity}: invalid WebP container {file}")
                name = f"{layer}-{sha256(content).hexdigest()[:16]}.webp"
                (staging / name).write_bytes(content)
                record[layer] = "motion-qa/" + name
            manifest.append(record)
        payload = json.dumps(manifest, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
        page = staging / target.name
        page.write_text(template.replace(TAG, payload.replace("<", r"\u003c")), encoding="utf8")
        assets.mkdir(exist_ok=True)
        for image in staging.glob("*.webp"):
            image.replace(assets / image.name)
        page.replace(target)
    return target, len(manifest)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--boards", required=True, type=Path, help="motion_sheet.py boards folder")
    cli.add_argument("--dest", required=True, type=Path, help="local game-review directory")
    args = cli.parse_args()
    try:
        target, total = publish(args.boards, args.dest)
    except (ValueError, OSError) as exc:
        cli.error(str(exc))
    print(f"{target}: {total} boards")


if __name__ == "__main__":
    main()
