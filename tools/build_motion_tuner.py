"""Build a standalone, offline browser tuner from the exact baker input."""
import argparse
from base64 import b64encode
from io import BytesIO
import json
from pathlib import Path

from PIL import features

from build_pets import check_take
from petanim.playback import data_for, solve, source_clip
from petanim.script import load_script
from pose_preview import prepare

TOOLS = Path(__file__).resolve().parent
PILOT = "pet_pigman_foreman"
LABELS = {
    "chop":"伐木", "walk":"行走", "run":"疾跑", "idle":"待机呼吸", "attack":"普攻",
    "work":"工作", "guard":"防护", "cast":"战技", "haul":"搬运", "hit":"受击",
    "sleep_pre":"入睡", "sleep_loop":"熟睡", "sleep_pst":"苏醒", "death":"倒地",
    "frozen":"冻结", "pick":"采集", "dig":"挖掘", "mine":"采矿", "tend":"照料",
    "fish":"钓鱼", "fish_wait":"候鱼", "slide_in":"滑行起步", "slide_out":"滑行停步",
}


def encode(data):
    return json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def build(out, *, key=PILOT, label=None, directory=None, script=None, data_out=None, overlay=False):
    if data_out and data_out.resolve() == out.resolve():
        raise ValueError("--out and --data-out must differ")
    if script and script.take:
        check_take(script.take, [key])
    draw = prepare(key, directory=directory, script=script)
    clips = []
    for action in dict.fromkeys((*LABELS, *draw.clips)):
        if draw.rig.species == "butterfly" and action == "attack":
            continue
        if action in draw.clips:
            clip, _ = source_clip(draw, action)
            clip["label"] = LABELS.get(action, action)
            clips.append(clip)
    data = data_for(draw, clips)
    data["overlay"] = key == PILOT and (overlay or out.with_name("overlay.html").is_file())
    data["comparisons"] = key == PILOT and out.with_name("motion-qa.html").is_file()
    data["actor"]["label"] = label or ("猪人 · 林场领班" if key == PILOT else key)
    # Verify every clip before replacing a published page. The optional JSON
    # contains only rig inputs, never encoded images or a file-system path.
    solve(data)
    if data_out:
        data_out.parent.mkdir(parents=True, exist_ok=True)
        data_out.write_text(encode(data)+"\n", encoding="utf8")
    fmt = "WEBP" if features.check("webp") else "PNG"
    for part in data["parts"]:
        buf = BytesIO()
        draw.rig.parts[part["id"]].image.save(buf, format=fmt, lossless=True, exact=True)
        part["src"] = f"data:image/{fmt.lower()};base64," + b64encode(buf.getvalue()).decode("ascii")
    js = "\n".join((TOOLS/"petanim"/file).read_text(encoding="utf8")
                   for file in ("second_order.js","solver.js"))
    template = (TOOLS/"game_review_tuner.html").read_text(encoding="utf8")
    if any(template.count(tag) != 1 for tag in
           ("/*__SOLVER__*/", "/*__POINT_PICKER__*/", "/*__DATA__*/null")):
        raise ValueError("Missing or duplicated motion tuner insertion point")
    page = template.replace("/*__SOLVER__*/", js)
    picker = (TOOLS/"petanim/point_picker.js").read_text(encoding="utf8")
    page = page.replace("/*__POINT_PICKER__*/", picker)
    page = page.replace("/*__DATA__*/null", encode(data).replace("<", "\\u003c"))
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(page, encoding="utf8")
    return len(clips), len(data["parts"])


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("key", nargs="?", default=PILOT)
    cli.add_argument("--label")
    cli.add_argument("--inputs", type=Path, help="cached authoring PNGs")
    cli.add_argument("--script", type=Path)
    cli.add_argument("--preset", type=Path)
    cli.add_argument("--woodcut", type=Path)
    cli.add_argument("--take", type=Path)
    cli.add_argument("--data-out", type=Path, help="optional motion-only JSON")
    cli.add_argument("--out", type=Path, required=True)
    a = cli.parse_args()
    try:
        script = load_script(a.script, preset=a.preset, take=a.take, woodcut=a.woodcut)
        clips, parts = build(a.out, key=a.key, label=a.label, directory=a.inputs,
                             script=script, data_out=a.data_out)
    except (ValueError, OSError) as error:
        cli.error(str(error))
    print(f"{a.out}: {clips} clips, {parts} parts, {a.out.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
