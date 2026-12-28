"""Offline flipbook and onion-skin comparison of project skins on real playback tracks."""
import argparse
from base64 import b64encode
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw
from pilot_preview import Board, PILOTS, CHARGE, CHOP, CHOP_CLIPS, DEFAULT_DST, ROOT, export_boards, font, save_thumb


def reel(board, title, steps):
    frames = []
    for action, pack, skin, selection, contact in steps:
        track = board.clip(action, 1, pack)
        if not track:
            raise ValueError(f"{board.kind}: missing {pack or action}")
        fps, poses = track
        for f in range(len(poses))[selection]:
            tile = board.pose(action, action, f, skin=skin, pack=pack)
            if tile.image is None:
                raise ValueError(f"{title}: missing {skin or pack or board.skin}")
            bank = board.kind if not pack or pack == CHOP else pack
            info = dict(kind=board.kind, bank=bank, clip=action, source=skin or pack or board.skin,
                        f=f, fps=fps, contact=f == contact)
            if pack == CHARGE:
                info["cel"] = board.charge_cel(f)
            frames.append((tile, info))
    return title, frames


def chop_reels(board, *, optional_branch=False):
    for name, action, skin in zip(("猪人", board.form), CHOP_CLIPS, (board.skin, board.branch)):
        if optional_branch and skin == board.branch and not (board.folder / (skin + ".zip")).is_file():
            continue
        yield reel(board, name+" · 伐木", [
            (board.idle, None, skin, slice(-3, None), None),
            (action, CHOP, skin, slice(None), 15),
            (board.idle, None, skin, slice(3), None)])


def tracks(board):
    idle = board.idle
    yield reel(board, board.name+" · "+("飞行" if board.kind == "bee" else "行进"),
               [(board.walk, None, None, slice(None), None)])
    if board.kind == "pigman":
        yield from chop_reels(board)
    elif board.kind == "beefalo":
        yield reel(board, "皮弗娄牛 · 冲撞", [
            (idle, None, None, slice(-3, None), None),
            ("sig_charge", CHARGE, None, slice(None), 16),
            (idle, None, None, slice(3), None)])
        pre = len(board.clip("atk_pre", 1)[1])
        for title, clips in (
            ("待机", (idle,)),
            ("吃草", ("graze_loop",)),
            ("普攻", ("atk_pre", "atk")),
            ("奔跑", ("run_loop",)),
            ("睡眠", ("sleep_pre", "sleep_loop", "sleep_pst")),
        ):
            yield reel(board, board.name+" · "+title, [
                (clip, None, None, slice(None), 15-pre if clip == "atk" else None)
                for clip in clips])
    elif board.kind == "hound":
        pre = len(board.clip("atk_pre", 1)[1])
        yield reel(board, "猎犬 · 咬击", [
            ("atk_pre", None, None, slice(None), None),
            ("atk", None, None, slice(None), 16-pre)])
        yield reel(board, "猎犬 · 扑跃", [
            ("jump", None, None, slice(None), None),
            ("jump_pst", None, None, slice(None), None)])
    elif board.kind == "bee":
        yield reel(board, "蜜蜂 · 降落", [("land", None, None, slice(None), 16)])
        medic = "pc_buddy_bee_holy_honey_healer"
        if (board.folder / (medic+".zip")).is_file() and (board.folder / (board.branch+".zip")).is_file():
            yield reel(board, board.form + " · 急救姿态", [
                (idle, None, board.branch, slice(-3, None), None),
                ("guard", medic, None, slice(None), 12),
                (idle, None, board.branch, slice(3), None)])


NOTES = {
    "pc_pigman_chop": "同一猪人动作库。两端各保留三帧待机，F15 为斧刃接触标记。",
    "pc_pigman_foreman_chop": "领班使用自己的外观与锤击画格。两端各保留三帧待机，F15 为接触标记。",
    "sig_charge": "原生待机与手绘冲撞分别使用各自帧率。检查进出动作时的角根、头脸与蹄底。",
    "atk": "原生蓄力接咬击。合段 F16 为命中标记，片段内帧号自每段首帧重新计数。",
    "jump_pst": "原生起跳接落地，未模拟世界位移或碰撞。",
    "land": "F16 是劳作时钟的动作标记，不是对落地高度或作物产出的判定。",
    "guard": "蜂医支援共用姿态。未模拟受益者与治疗效果。",
}

BEEFALO_NOTES = {
    "idle_loop": "原生六向待机的侧向片段。F71 为待机末帧，冲撞页可看切换前后的姿势。",
    "graze_loop": "原生吃草循环。观察低头时额带、下颌、胡须和前蹄的接合。",
    "atk_pre": "原生蓄力接顶撞。合段 F15 为接触标记；下方 F 号按各段单独计数。",
    "run_loop": "原生奔跑循环。保留各帧根坐标，不额外模拟前进位移。",
    "sleep_pre": "原生卧倒、熟睡、醒来依次播放。帧号在各段开头归零。",
}


def beefalo_before(old, current):
    # Only the native costume is compared. Even if the old directory also
    # holds a signature ZIP, reuse the very same current charge cels.
    for title, frames in current:
        previous = []
        for tile, info in frames:
            if info["source"] == old.skin:
                tile = old.pose(info["clip"], info["clip"], info["f"])
                if tile.image is None:
                    raise ValueError(f"Missing previous costume: {old.folder / (old.skin + '.zip')}")
            previous.append((tile, info))
        yield title, previous


def beefalo_review(old, current, path):
    samples = (
        ("待机", "idle_loop", 71, 1), ("行走", "walk_loop", 18, 1),
        ("奔跑", "run_loop", 5, 1), ("吃草", "graze_loop", 15, 1),
        ("普攻", "atk", 11, 1), ("背向行走", "walk_loop", 18, 16),
    )
    rows = []
    for board, title in ((old, "上版基础牛 · 独立 UV"), (current, "本版基础牛 · 分层装配")):
        poses = [board.pose(f"{label} · F{n:02}", clip, n, facing=face)
                 for label, clip, n, face in samples]
        rows.append((title, f"{board.skin} / idle_loop · walk_loop · run_loop · graze_loop · atk · walk_loop", poses))

    rows.append(current.charge_seam())
    # One union of all 18 root-relative bounds; never fit each coat separately.
    size = save_thumb(current.layout(rows, "L0 外观对照 · 同倍率同原点"), path)
    print(f"{path}: {size:,} bytes", flush=True)


def encode_reels(series, before, sources, boards):
    # One cropped bitmap per unique cel. Store placement outside the bitmap
    # so replaying a held tile cannot change the camera or its pivot.
    atlas, indices, reels = [], {}, []
    def encode_frames(frames):
        records = []
        for tile, info in frames:
            key = tile.image.size, sha256(tile.image.tobytes()).digest()
            if key not in indices:
                stream = BytesIO()
                tile.image.save(stream, "WEBP", lossless=True, method=2)
                indices[key] = len(atlas)
                atlas.append(b64encode(stream.getvalue()).decode("ascii"))
            records.append(dict(info, box=tile.box, sprite=indices[key]))
        return records

    for title, frames in series:
        kind = frames[0][1]["kind"]
        note = next((NOTES[info["clip"]] for _, info in frames if info["clip"] in NOTES),
                    "原生循环原地播放。保留根坐标，不添加移动或弹跳。")
        if kind == "beefalo" and not any(info["clip"] == "sig_charge" for _, info in frames):
            note = BEEFALO_NOTES.get(frames[0][1]["clip"], note)
        item = dict(title=title, kind=kind, name=PILOTS[kind][0], note=note, frames=encode_frames(frames))
        if before and title in before:
            old = before[title]
            def clock(rows):
                return [(r["clip"], r["f"], r["fps"]) for _, r in rows]
            if clock(old) != clock(frames):
                raise ValueError(f"{title}: before/after clocks do not match")
            item["before"] = encode_frames(old)
        reels.append(item)
    data = json.dumps({"images": atlas, "reels": reels, "sources": sources,
                       "boards": {path.name: sha256(path.read_bytes()).hexdigest() for path in boards}},
                      ensure_ascii=False, separators=(",", ":"))
    return data.replace("<", r"\u003c")


def stamp(tile, region, zoom):
    target = Image.new("RGBA", region)
    x0, y0, x1, y1 = tile.box
    x, y = round(region[0]/2 + x0*zoom), round(region[1]*.87 + y0*zoom)
    size = max(1, round((x1-x0)*zoom)), max(1, round((y1-y0)*zoom))
    target.alpha_composite(tile.image.resize(size, Image.Resampling.LANCZOS), (x,y))
    return target


def overlap(a, b):
    # Different colors expose local drift; actual unchanged coverage is brown.
    first, second = [im.getchannel("A").point(lambda a: 255 if a > 55 else 0) for im in (a,b)]
    result = Image.new("RGBA", a.size)
    result.paste("#067974", mask=first)
    result.paste("#d76932", mask=second)
    result.paste("#4e4437", mask=ImageChops.darker(first,second))
    return result


def compare(old, new, path):
    frames = (6, 11, 12, 13, 14, 15, 16)
    rows = []
    for board in old, new:
        rows.append([board.pose("", CHOP_CLIPS[0], i, skin=board.skin, pack=CHOP) for i in frames])
    if any(tile.image is None for row in rows for tile in row):
        raise ValueError("Both A and B must contain the base outfit and the chop insert")
    w, h = 165, 155
    zoom = min(.95, *(min(.48*w/max(abs(x0),abs(x1),1), .85*h/max(-y0,1),
                            .12*h/max(y1,1)) for x0,y0,x1,y1 in (t.box for row in rows for t in row)))
    sheet = Image.new("RGB", (w*len(frames), 3*(h+31)+63), "#f3ecd9")
    pen = ImageDraw.Draw(sheet)
    pen.rectangle((0,0,sheet.width,59),fill="#1b312f")
    pen.text((15,7), "猪人伐木   /   向右下劈", font=font(20,True),fill="#fff4db")
    pen.text((15,34), "同倍率 · 同脚底原点     青绿 = 原姿势     橙色 = 新姿势     深褐 = 重合轮廓",
             font=font(14),fill="#e1d1af")
    for j, number in enumerate(frames):
        a,b = [stamp(row[j],(w,h),zoom) for row in rows]
        for i, (label, image) in enumerate((("修前",a),("修后",b),("叠图",overlap(a,b)))):
            x,y = w*j,63+(h+31)*i
            pen.rectangle((x+1,y,x+w-1,y+26),fill="#a45230" if number==15 else "#32605a")
            pen.text((x+10,y+4),f"{label}    F{number:02d}"+(" · 接触" if number==15 else ""),
                     font=font(14,True),fill="#fff4db")
            pen.line((x,y+27+h*.87,x+w-1,y+27+h*.87),fill="#b9ae96")
            sheet.paste(image,(x,y+27),image)
    save_thumb(sheet,path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--anim-dir",type=Path,default=ROOT/"anim")
    parser.add_argument("--aux-dir",type=Path,help="existing signature and accessory packs for a partial staging directory")
    parser.add_argument("--before",type=Path,help="earlier pigman anim directory for the L2 splice board only")
    parser.add_argument("--beefalo-before",type=Path,help="earlier anim directory containing pc_beefalo_skin.zip only")
    parser.add_argument("--gallery", action="store_true", help="also export ten gallery boards with source hashes")
    parser.add_argument("--only",nargs="+",choices=tuple(PILOTS),default=["pigman","beefalo","hound","bee"])
    parser.add_argument("--dst",type=Path,default=Path(os.environ.get("DST_DIR",DEFAULT_DST)))
    args = parser.parse_args()
    if args.gallery and (not args.before or not args.beefalo_before or set(args.only) != PILOTS.keys()):
        parser.error("--gallery requires all four pilots, --before and --beefalo-before")
    args.out.mkdir(parents=True,exist_ok=True)
    series, previous = [], {}
    sources, boards = {}, []
    for key in args.only:
        board = Board(key, args.dst, args.anim_dir, args.aux_dir)
        current = list(tracks(board))
        series.extend(current)
        if key == "pigman" and args.before:
            old = Board(key, args.dst, args.before)
            boards.append(args.out/"pigman-chop-ab.webp")
            compare(old, board, boards[-1])
            previous.update(chop_reels(old, optional_branch=True))
        if key == "beefalo" and args.beefalo_before:
            old = Board(key, args.dst, args.beefalo_before, previous_coat=True)
            previous.update(beefalo_before(old, current))
            boards.append(args.out/"beefalo-l0-review.webp")
            beefalo_review(old, board, boards[-1])
        if args.gallery:
            boards.extend(export_boards(board, args.out, include_layers=True))
            if board.missing:
                raise ValueError(f"{key}: incomplete gallery assets {sorted(board.missing)}")
        # Historical references must never be matched against today's ZIPs.
        sources.update(board.zip_sha256)
    template = Path(__file__).with_suffix(".html").read_text(encoding="utf8")
    if template.count("/*__REELS__*/null") != 1:
        raise ValueError("Missing or duplicated flipbook data slot")
    target = args.out/"on-model.html"
    target.write_text(template.replace("/*__REELS__*/null",encode_reels(series, previous, sources, boards)),encoding="utf8")
    print(f"{target}: {len(series)} sequences, {sum(len(r) for _,r in series)} exposures")


if __name__ == "__main__":
    main()
