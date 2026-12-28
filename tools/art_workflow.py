"""Plan original companion art from native socket usage. Never uploads or installs art."""
import argparse
import csv
from collections import Counter, defaultdict
from hashlib import sha256
from itertools import groupby
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from native_catalog import DST, HIDDEN, artwork, species
from vanilla_skin import ROOT, Build, animations, ident

TASKS = ("Character Design", "Model Sheet", "Parts Sheet", "Key Pose Sheet")

# Inspection candidates, never a mapping for OverrideSymbol. Include secondary
# anchors when a body has no separate head or the head disappears on a turn.
HEAD_PROBES = {
    "rabbit": "head ear ear2", "grassgekko": "grassgecko_head grassgecko_body",
    "otter": "head ear", "penguin": "top body", "rocky": "skull hide_rock",
    "rook": "head hinge", "spider_warrior": "face body", "tallbird": "head eyewhite",
    "leif": "trunk eye", "lavae": "lavae_head lavae_face", "bunnyman": "manrabbit_head manrabbit_ear",
    "mole": "headbase ear", "crow": "crow_body crow_eye", "butterfly": "butterfly_head",
    "lightninggoat": "lightning_goat_headbase lightning_goat_horn", "catcoon": "catcoon_head",
    "moonmoth": "butterfly_head", "saladmander": "gecko_head", "shadow_monkey": "kiki_head",
    "cave_bat": "bat_brow bat_ear bat_body",
}
ALTERNATE_REFERENCES = {
    "rabbit": {"winter": {"build":"rabbit_winter_build"}, "insane": {"build":"beard_monster"}},
    "otter": {"water": {"bank":"otter_basics_water"}},
    "saladmander": {"ripe": {"build":"fruit_dragon_ripe_build"}},
}


def load_json(path):
    return json.loads(path.read_text(encoding="utf8"))


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf8")


def inventory(key, plan, dst, *, probes=(), reference=None):
    """Read layout metadata only. Report usage, not animation transforms or texture data."""
    native = {**species()[key], **(reference or {})}
    directory = dst / "data/anim"
    with ZipFile(directory / (native["build"] + ".zip")) as z:
        build = Build(z.read("build.bin"))
    addresses, areas, parts = {}, {}, []
    for symbol, rows in build.frames.items():
        for start, hold, x, y, w, h, offset, count in rows:
            # A shared print can be flipped or registered at a different pivot.
            # Do not merge equal-size frames that point at different atlas pages.
            region = tuple(sorted({v[3:] for v in build.vertices[offset:offset+count]}))
            group = areas.setdefault(region, len(areas)+1) if region else None
            row = dict(symbol=symbol, index=start, hold=hold, print_id=group,
                       label=plan.get("parts", {}).get(symbol, symbol),
                       registration=[round(v, 3) for v in (x, y, w, h)],
                       excluded=symbol in plan.get("exclude_symbols", []),
                       max_instances=0, usage=defaultdict(set))
            parts.append(row)
            for index in range(start, start+hold):
                addresses[ident(symbol), index] = row

    hidden = {ident(name) for name in HIDDEN.get(key, [])}
    probe_names = {ident(name): name for name in probes}
    attachments = {ident(s): s for s in plan.get("attachments", [])}
    external = defaultdict(set)
    tracks, sources = defaultdict(list), []
    for name in native["assets"]:
        path = directory / (name + ".zip")
        with ZipFile(path) as z:
            if "anim.bin" not in z.namelist():
                continue
        selected = animations(path, bank_name=native["bank"])
        if selected:
            sources.append(name)
        for clip, mask, fps, poses in selected:
            used = defaultdict(set)
            counts_by_slot = {name: Counter() for name in probes}
            indices = defaultdict(set)
            for _, layers in poses:
                counts = Counter()
                present, suppressed = set(), set()
                for symbol, index, layer, *_ in layers:
                    if symbol in probe_names:
                        slot = probe_names[symbol]
                        indices[slot].add(index)
                        (suppressed if layer in hidden else present).add(slot)
                    if layer in hidden:
                        continue
                    part = addresses.get((symbol, index))
                    if part is None:
                        other = attachments.get(symbol, build.names.get(symbol, f"external:{symbol}"))
                        external[other].add(index)
                        continue
                    part["usage"][clip].add(mask)
                    if part["excluded"]:
                        continue
                    used[part["symbol"]].add(part["index"])
                    counts[symbol, part["index"]] += 1
                    part["max_instances"] = max(part["max_instances"], counts[symbol, part["index"]])
                for slot in present:
                    counts_by_slot[slot]["referenced"] += 1
                for slot in suppressed - present:
                    counts_by_slot[slot]["hidden_only"] += 1
            view = plan.get("views_by_mask", {}).get(str(mask), f"mask {mask}")
            row = dict(mask=mask, view=view, fps=fps, frames=len(poses), archive=name,
                       slots={s: sorted(v) for s, v in used.items()})
            if probes:
                row["probes"] = {slot: dict(total=len(poses), indices=sorted(indices[slot]),
                                           referenced=counts["referenced"], hidden_only=counts["hidden_only"])
                                 for slot, counts in counts_by_slot.items()}
            tracks[clip].append(row)
    if not tracks:
        raise ValueError(f"No tracks for {key} on bank {native['bank']}")
    for part in parts:
        part["usage"] = {clip: sorted(masks) for clip, masks in part["usage"].items()}
    core = set(plan.get("core", [native["moves"].get(a) for a in ("idle","walk","run")])) - {None}
    common = core.union(plan.get("common", native["moves"].values()))
    for p in parts:
        usage = p["usage"]
        p["batch"] = ("excluded" if p["excluded"] else "core" if core.intersection(usage)
                      else "common" if common.intersection(usage) else "other" if usage else "unused")

    def estimate(clips=None, include_hidden=False):
        return len({p["print_id"] for p in parts if p["print_id"] is not None
                    and (include_hidden or not p["excluded"])
                    and (clips is None or clips.intersection(p["usage"]))})
    summary = dict(symbols=len(build.frames), records=len(parts), core=estimate(core),
                   common=estimate(common), referenced=estimate(set(tracks)),
                   library=estimate(), including_hidden=estimate(include_hidden=True))
    return dict(species=key, bank=native["bank"], reference_build=native["build"],
                archives=sources, summary=summary, core=sorted(core), common=sorted(common),
                missing_clips=sorted(common.difference(tracks)), tracks=tracks, parts=parts,
                external={name:sorted(v) for name,v in external.items()})


def native_gaps(key, dst, preload, reference=None):
    probes = HEAD_PROBES[key].split() + ["swap_hat"]
    spec = inventory(key, {}, dst, probes=probes, reference=reference)
    moves = species()[key]["moves"]
    clips = spec["tracks"]
    attack = moves.get("attack")
    # The species table contains historical action hints, not proof that an
    # attack exists. The two innocuous poses must not become attacks by alias.
    attack_status = ("forbidden" if key == "butterfly" else "missing" if attack not in clips
                     else "reject" if attack in ("hit", "tail_off")
                     else "review" if attack in ("action", "peck") else "candidate")
    records = {slot: [[p["index"], p["hold"]] for p in spec["parts"] if p["symbol"] == slot]
               for slot in probes}
    rows = {clip: [{k: row[k] for k in ("archive","mask","frames","fps","probes")} for row in variants]
            for clip,variants in sorted(clips.items())}
    return dict(species=key, bank=spec["bank"], build=spec["reference_build"], preload=preload,
                native_preloaded=all(name in preload for name in [spec["reference_build"], *spec["archives"]]),
                actions=moves, missing=spec["missing_clips"], attack_status=attack_status,
                hidden=HIDDEN.get(key, []), records=records, tracks=rows,
                missing_indices={slot: sorted({idx for variants in rows.values() for track in variants
                                              for idx in track["probes"][slot]["indices"]
                                              if not any(start <= idx < start+hold for start,hold in spans)})
                                 for slot, spans in records.items() if spans})


def report_native_gaps(key, dst):
    # Read the actual resource declarations, not the historical compile list.
    query = """
package.path = "scripts/?.lua;./?.lua;" .. package.path
local species = require("palcraft/species")
local motion = require("palcraft/motion_assets")
local out = {}
for _,id in ipairs(species.Ordered) do out[id] = motion.ForSpecies(species.Get(id)) end
io.write(require("tools/sim/json").encode(out))
"""
    assets = json.loads(subprocess.check_output([os.environ.get("LUA","lua"),"-e",query], cwd=ROOT))
    if key:
        detail = native_gaps(key, dst, assets[key])
        detail["alternates"] = {name:native_gaps(key, dst, assets[key], reference)
                                for name,reference in ALTERNATE_REFERENCES.get(key,{}).items()}
        print(json.dumps(detail, ensure_ascii=False, indent=2))
        return
    print("species\tbank/build\tnative_preloaded\tidle/walk/run\tattack:status\tcore refs/hidden/total [indices]")
    for sid in HEAD_PROBES:
        data = native_gaps(sid, dst, assets[sid])
        moves = data["actions"]
        core = [moves[k] for k in ("idle", "walk", "run")]
        samples = [row for name in dict.fromkeys(core) for row in data["tracks"].get(name, [])]
        summary = []
        for slot in data["records"]:
            stats = [row["probes"][slot] for row in samples]
            ids = sorted({i for p in stats for i in p["indices"]})
            if ids or slot != "swap_hat":
                totals = "/".join(str(sum(p[field] for p in stats)) for field in ("referenced","hidden_only","total"))
                summary.append(f"{slot}={totals}{ids}")
        print(sid, data["bank"]+"/"+data["build"], data["native_preloaded"], "/".join(core),
              f'{moves.get("attack")}:{data["attack_status"]}', "; ".join(summary), sep="\t")


def register_orders(spec, plan):
    name = artwork(spec["species"]) + ".png"
    master = ROOT / "art_raw/pets" / name
    def task(title, status, work):
        return dict(task=title, status=status, work=work)

    orders = [
        task(TASKS[0], "待核对" if master.is_file() else "缺稿",
             plan.get("identity", "确认体型、比例、侧别、标志件和禁止混入的分支特征。")),
        task(TASKS[1], "待核对", "根据不同方向和相邻遮挡选择整身转面；共享动作不代表可镜像纹样。"),
        task(TASKS[2], "待核对", "按 parts.csv 的符号、索引和使用方向排单。复用候选不等于完稿数。"),
        task(TASKS[3], "按需", "仅 L2/L3 新运动需要，先说明原生动作与重组为何不足。")
    ]
    if master.is_file():
        orders[0].update(source="pets/"+name, sha256=sha256(master.read_bytes()).hexdigest())
    if spec["species"] == "beefalo":
        order = load_json(ROOT / "tools/art/beefalo-base-coat.json")
        refs = order["refs"]
        for asset in [*refs, order["approved"]]:
            path = ROOT / "art_raw" / (asset.get("file") or asset["out"])
            if sha256(path.read_bytes()).hexdigest() != asset["sha256"]:
                raise ValueError(f"Re-review changed art before using {path.name}")
        if refs[0]["file"] != orders[0]["source"]:
            raise ValueError("Coat order does not match this identity")
        orders[0].update(status="复用定稿")
        orders[1].update(status="缺已批转面稿", refs=refs, **plan["model_sheet"],
                         model=order["model"], size=order["size"], quality=order["quality"],
                         complexity=order["complexity"], background="transparent", grid=[2,2])
        orders[2].update(status="复用登记件，按索引核对", source=order["approved"]["out"],
                         sha256=order["approved"]["sha256"], cells=order["cells"])
        orders[3].update(status="复用冲撞；铁角增量待设计", source=refs[1]["file"],
                         sha256=refs[1]["sha256"])
    return orders


def export_beefalo(dst, folder, out, orders, spec):
    """Four review boards using project pixels only, including actual frame holds."""
    from pilot_preview import Board, Tile, CHARGE, master, save_thumb
    board = Board("beefalo", dst, folder, None if folder.resolve() == (ROOT/"anim").resolve() else ROOT/"anim")
    def emit(i, filename, rows):
        if any(cell.image is None for _,_,cells in rows for cell in cells):
            raise ValueError(f"Incomplete review for {filename}: {board.missing}")
        save_thumb(board.layout(rows, TASKS[i]), out / filename)
        orders[i]["preview"] = filename

    board.digest.update(bytes.fromhex(orders[0]["sha256"]))
    emit(0, "01-character.webp", [("身份母版", "仅基础牛是本工单的身份，右两张只用于排除串装", [
        Tile("基础牛", master("beefalo_base")), Tile("商队头牛", master("beefalo_caravan")),
        Tile("铁角护卫", master("evo_beefalo_iron_horn_guard"))])])
    faces = [("正向",64), ("侧向",1), ("背向",16)]
    views = []
    for label, clip, frame in (("待机","idle_loop",71),("行走","walk_loop",18),("奔跑","run_loop",5)):
        note = "正侧共用同一姿势" if clip == "idle_loop" else "原生朝向样本"
        views.append((label, f"{clip}  F{frame:02}   /   {note}，非手绘定稿", [
            board.pose(title, clip, frame, facing=mask) for title,mask in faces]))
    emit(1, "02-views.webp", views)

    asset, tex = board.build(board.skin)
    groups = defaultdict(list)
    for part in spec["parts"]:
        if part["batch"] == "core" and part["print_id"] is not None:
            groups[part["print_id"]].append(part)
    # Group by stock UV for planning, but show actual project pixels. An
    # asymmetric costume can legitimately diverge from a shared stock print.
    samples = []
    for members in groups.values():
        first = members[0]
        frame = next(f for f in asset.frames[first["symbol"]] if f[0] == first["index"])
        indices = "/".join(str(p["index"]) for p in members)
        samples.append(Tile(f"{first['label']} [{indices}]", asset.sprite(frame,tex)))
    if not samples:
        raise ValueError("No native core parts found")
    rows = [(f"首批 {i+1:02}–{min(i+6,len(samples)):02}",
             "原生共用组各取一件项目图 · 各格独立缩放，不作定位依据", samples[i:i+6])
            for i in range(0,len(samples),6)]
    orders[2]["core_groups"] = [[f"{p['symbol']}[{p['index']}]" for p in group] for group in groups.values()]
    emit(2, "03-parts.webp", rows)

    fps, frames = board.clip("sig_charge", 1, CHARGE)
    seq = [board.charge_cel(i) for i in range(len(frames))]
    # Use the project's event clock. Do not infer contacts from the sheet grid.
    lua = """package.path = "scripts/?.lua;./?.lua;" .. package.path
              local m=require("palcraft/motion_catalog").beefalo.sig_charge
              io.write(require("tools/sim/json").encode(m))"""
    clock = json.loads(subprocess.check_output([os.environ.get("LUA","lua"), "-e", lua], cwd=ROOT))
    if clock["frames"] != len(seq) or clock["fps"] != fps or seq[3] != orders[1]["refs"][1]["cell"]+1:
        raise ValueError("Charge playback or approved F03 reference changed; review the order")
    orders[3].update(fps=fps, frame_to_cell_1based=seq, markers=clock["markers"])
    exposure = []
    start = 0
    for cel, hold in groupby(seq):
        end = start + len(list(hold))
        shown = f"F{start:02}" if start+1 == end else f"F{start:02}–{end-1:02}"
        exposure.append(board.pose(f"{cel:02} · {shown}", "sig_charge", start, pack=CHARGE,
                                   accent=start <= clock["impact"] < end))
        start = end
    rows = [(f"画格 {i+1:02}–{min(i+4,len(exposure)):02}", f"原有冲撞 · {fps:g} FPS   /   F 从 0 数，画格从 1 数",
             exposure[i:i+4]) for i in range(0, len(exposure), 4)]
    emit(3, "04-poses.webp", rows)
    return board.zip_sha256


def save_report(spec, plan, orders, out):
    write_json(out/"spec.json", spec)
    write_json(out/"orders.json", dict(species=spec["species"], form=plan.get("form","base"),
               actions=plan.get("actions", []), tasks=orders))
    with (out/"parts.csv").open("w", encoding="utf-8-sig", newline="") as fp:
        writer = csv.writer(fp)
        writer.writerow(["symbol","label","index","hold","print_id","cx","cy","w","h","batch",
                         "max_instances","clips_and_masks"])
        for p in spec["parts"]:
            uses = " ".join(f"{k}:{'/'.join(map(str,v))}" for k,v in p["usage"].items())
            writer.writerow([p["symbol"],p["label"],p["index"],p["hold"],p["print_id"],
                             *p["registration"], p["batch"], p["max_instances"], uses])
    n = spec["summary"]
    lines = [f"# {spec['species']} · 角色美术工单", "",
             f"Bank: {spec['bank']} · 参考 Build: {spec['reference_build']} · 动作包: {', '.join(spec['archives'])} · {len(spec['tracks'])} 个片段名",
             f"原生 {n['symbols']} 类符号、{n['records']} 条记录。排除指定隐藏项后，首批 {n['core']}、"
             f"常用 {n['common']}、全部引用 {n['referenced']}、全库 {n['library']}；含隐藏项全库 {n['including_hidden']}。",
             "以上按原版共享 UV 去重，只是造型复用候选数；不表示要生成同样多张图，也不是完成率。各板独立取景，不跨板量身高。",
             "", "首批：" + "、".join(spec["core"]), "常用：" + "、".join(spec["common"])]
    if spec["missing_clips"]:
        lines += ["缺少片段，不能视为已覆盖：" + "、".join(spec["missing_clips"])]
    if spec["external"]:
        lines += ["", "外部或未匹配挂点（不计入身体，需分开核对）：" + "、".join(spec["external"])]
    lines.extend(["", "## 首批部件与朝向", "",
                  "同一行中的编号均指原生部件索引。朝向按实际共享轨道列出，非正交设定稿。",
                  "", "| 动作 | 方向 | 帧数 / FPS | 部件与索引 |", "|---|---|---|---|"])
    labels = plan.get("parts", {})
    for clip in spec["core"]:
        for track in spec["tracks"].get(clip, ()):
            slots = "、".join(f"{labels.get(s,s)}[{','.join(map(str,idx))}]" for s,idx in track["slots"].items())
            lines.append(f"| {clip} | {track['view']} | {track['frames']} / {track['fps']:g} | {slots} |")
    lines.append("")
    lines.extend("- " + tip for tip in plan.get("review", []))
    for task in orders:
        lines.extend(["", f"## {task['task']} · {task['status']}", task["work"]])
        if "preview" in task:
            lines.append(f"\n![{task['task']}]({task['preview']})")
        if "prompt" in task:
            lines.extend(["", "待审批提示词（不自动发送）：", "", task["prompt"], ""])
        for cue in task.get("markers", []):
            f = cue["frame"]
            lines.append(f"- {cue['id']}：F{f:02}，原画第 {task['frame_to_cell_1based'][f]} 格")
    if plan.get("actions"):
        lines += ["", "## 按动作选择路线", ""]
        for action in plan["actions"]:
            status = "目标，未实装" if action.get("planned_only") else "设计"
            lines.append(f"- {action['intent']} · {action['target']}（{status}）：{action['use']}")
    lines += ["", "详见 parts.csv（索引、持帧、复用组和方向）、spec.json（动作引用与外部挂点）、orders.json（工单和哈希）。"]
    (out/"brief.md").write_text("\n".join(lines)+"\n", encoding="utf8")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--species", choices=sorted(species()))
    cli.add_argument("--native-gaps", action="store_true",
                     help="Read-only deployment and head-slot metadata; add --species for clip details")
    cli.add_argument("--dst", type=Path, default=DST)
    cli.add_argument("--anim-dir", type=Path, default=ROOT/"anim")
    cli.add_argument("--out", type=Path)
    args = cli.parse_args()
    if args.native_gaps:
        if args.out or (args.species and args.species not in HEAD_PROBES):
            cli.error("--native-gaps writes only stdout and accepts only the 20 migration candidates")
        return report_native_gaps(args.species, args.dst)
    if not args.species or not args.out:
        cli.error("art orders require both --species and --out")
    out = args.out.resolve()
    if out.exists() or (out.is_relative_to(ROOT) and not out.is_relative_to(ROOT/".tmp")):
        cli.error("Use a new directory under .tmp/ or outside the checkout")
    path = ROOT / "tools/art" / (args.species+"-workflow.json")
    plan = load_json(path) if path.is_file() else {}
    spec = inventory(args.species, plan, args.dst)
    orders = register_orders(spec, plan)
    out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=out.parent, prefix=".art-brief-") as temp:
        stage = Path(temp) / "order"
        stage.mkdir()
        if args.species == "beefalo":
            spec["project_archives"] = export_beefalo(args.dst, args.anim_dir, stage, orders, spec)
        save_report(spec, plan, orders, stage)
        stage.rename(out)
    print(out/"brief.md", spec["summary"])


if __name__ == "__main__":
    main()
