"""CLI and shared, process-isolated Lua runner."""
import argparse
import difflib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

import extract_dst_vanilla as vanilla

HERE = Path(__file__).resolve().parent
ENGINES = ["combat", "economy", "montecarlo", "lint", "all", "catalog"]


def simulate(config):
    if config.get("engine", "combat") not in ENGINES:
        raise ValueError("unknown engine")
    proc = subprocess.run(["lua5.1", str(HERE / "sim_kernel.lua")],
                          input=json.dumps(config, ensure_ascii=False, allow_nan=False),
                          capture_output=True, text=True, timeout=60)
    if proc.returncode:
        raise ValueError(proc.stderr.splitlines()[0])
    return json.loads(proc.stdout)


def patch(overrides):
    """Produce contextual diffs for numeric literals. Never write game files."""
    changes = []
    for group, filename in {"tuning": "tuning", "species": "species", "gear": "pal_gear",
                            "skills": "pal_skills", "district": "pal_district"}.items():
        if not overrides.get(group):
            continue
        path = f"scripts/palcraft/{filename}.lua"
        source = (HERE.parents[1] / path).read_text()
        updated = source
        rows = {"": overrides[group]} if group == "tuning" else overrides[group]
        for key, fields in rows.items():
            if key:
                start = updated.index(f'{{ id = "{key}"' if group == "district" else f'add("{key}"')
                end = updated.find("\n", start)
                while end < len(updated) and updated[end+1:end+5] == "    ":
                    end = updated.find("\n", end+1)
                    if end < 0:
                        end = len(updated)
            else:
                start, end = 0, len(updated)
            block = updated[start:end]
            for field, value in fields.items():
                if type(value) not in (int, float):
                    raise ValueError("numeric changes only")
                if group == "species":
                    index = {"health": 3, "damage": 4}[field]
                    pattern = rf"^((?:[^,]*,\s*){{{index}}})[\d.]+"
                else:
                    pattern = rf"(\b{re.escape(field)}\s*=\s*)[\d.]+(?=\s*[,}}])"
                block, count = re.subn(pattern, lambda m: m[1]+str(value), block, count=1)
                if not count:
                    raise ValueError(f"Cannot locate literal for {group}.{key}.{field}")
            updated = updated[:start]+block+updated[end:]
        changes.extend(difflib.unified_diff(source.splitlines(True), updated.splitlines(True),
                                            "a/"+path, "b/"+path))
    return "".join(changes)


def report(data):
    combat, economy, mc, lint = (data[k] for k in ENGINES[:4])
    grid = lint["grid"]
    lines = [
        "# Pal-Craft / 平衡体检", "",
        "按独立阶段估计，不含状态机、地形、召唤物或完整联机战斗。预警需要结合实机复核。",
        f"默认队伍对 {combat['boss']} 胜率 {combat['winRate']:.1%}，胜场 TTK {combat.get('ttk', '无')} 秒。"
        f"60 秒总 DPS {combat['dps']:.2f}，前 6 秒 {combat['burstDps']:.2f}。",
        f"营地 100 天离屏 {economy['offTicks']} 个半日，毛产差 {economy['delta']:.1f}，腐败 {economy['wasteRate']:.1%}。",
        f"每个可捕格 {mc['samples']} 次，冰火犬平均 {mc['breeding']['hybrid']['attempts']:.3f} 次。",
        "", "## 蓝图 §16", "",
        " / ".join(f"{k} {lint['summary'][k]}" for k in ("FAIL", "WARN", "PASS")),
        f"共枚举 {grid['tested']:,} 格，角色兼容 {grid['legal']:,} 格，伤害技能实算 {grid['hits']:,} 格。",
        "满配三宠与同级同种无装备、技能、特性队比较，固定靶不还手。持续目标 1.8~2.3 倍，爆发上限 2.8 倍，工效 1.8~2.2 倍。",
        "讨伐各取一场，主角低于 35% 标红。分阶秒数为场景预警值，非蓝图定值。小型目标与单阶段的短 TTK 需单独解读。",
        "", "| 级别 | 项目 | 实测 |", "|---|---|---|"]
    for level in ("FAIL", "WARN", "PASS"):
        for row in lint["checks"]:
            if row["status"] == level:
                lines.append(f"| {level} | {row['name']} | {row['detail']} |")
    return "\n".join(lines)+"\n"


def build(data, dest):
    dest = dest.resolve()
    if not dest.is_relative_to(HERE) or dest in (HERE, HERE / "web"):
        raise ValueError("choose a build directory under tools/sim")
    dest.mkdir(parents=True, exist_ok=True)
    for path in (HERE / "web").iterdir():
        if path.is_file():
            shutil.copyfile(path, dest/path.name)
    (dest/"sim_data.json").write_text(json.dumps(data, ensure_ascii=False, sort_keys=True))
    (dest/"report.md").write_text(report(data))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("engine", choices=["extract", *ENGINES])
    parser.add_argument("--config", help="JSON file or inline object")
    parser.add_argument("--overrides", type=json.loads)
    parser.add_argument("--out", type=Path, default=HERE/"dist")
    parser.add_argument("--zip", type=Path, default=vanilla.DST)
    for key, kind in dict(boss=str, hero=str, weapon=str, armor=str, dodge=float, runs=int,
                          samples=int, hp=float, offline=float, level=int, seed=int, pets=json.loads).items():
        parser.add_argument("--"+key, type=kind)
    args = vars(parser.parse_args())
    archive, dest = args.pop("zip"), args.pop("out")
    if args["engine"] == "extract":
        return vanilla.main(archive)
    raw = args.pop("config") or "{}"
    cfg = json.loads(raw if raw.lstrip().startswith("{") else Path(raw).read_text())
    cfg.update({k: v for k, v in args.items() if v is not None})
    data = simulate(cfg)
    if cfg["engine"] == "all":
        build(data, dest)
        print(dest, data["lint"]["summary"])
    else:
        json.dump(data, sys.stdout, ensure_ascii=False, sort_keys=True)
        print()


if __name__ == "__main__":
    main()
