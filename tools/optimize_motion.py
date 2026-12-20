"""Budgeted offline pattern search; never writes into the production motion scripts.

Example:
  python3 tools/optimize_motion.py pet_pigman_foreman --actions chop --budget 12 \
      --params handle.grip_x@8,chest.lean_deg@9,pelvis.x@8,preset.head_lag \
      --weights penetration=7,balance=4 --out /tmp/pc-trials

Inspect report.json. Re-bake a selected directory with --woodcut DIR/woodcut.json
--preset DIR/presets.json, then audit all shared skins and actions before adoption.
"""
import argparse
from copy import deepcopy
from dataclasses import dataclass
import json
from math import dist, isfinite, sqrt
from pathlib import Path

if __package__:
    from .petanim import qa_audit, woodcut
    from .petanim.catalog import FAMILY, FACING, author
    from .petanim.script import default_script, load_script
else:
    from petanim import qa_audit, woodcut
    from petanim.catalog import FAMILY, FACING, author
    from petanim.script import default_script, load_script


# Only pose controls. The bind model, key times, contact and QA rules are immutable.
PRESET = {
    "f": (.25, 12, .35), "z": (.05, 3, .08), "r": (-3, 3, .15),
    "head_lag": (0, 8, 1), "tail_lag": (0, 8, 1), "anticipation_frames": (6, 13, 1),
    "squash_factor": (0, 2, .1), "root_weight": (0, 1, .08), "overshoot_damping": (.1, 2, .08),
}


@dataclass(frozen=True)
class Axis:
    name: str
    path: tuple
    lo: float
    hi: float
    step: float

    def get(self, data):
        for k in self.path:
            data = data[k]
        return data

    def set(self, data, value):
        for k in self.path[:-1]:
            data = data[k]
        data[self.path[-1]] = value

    def move(self, x, step):
        value = max(self.lo, min(self.hi, x+step))
        return round(value) if isinstance(self.step, int) else round(value, 7)


def controls(data, species):
    family = FAMILY[species]
    axes = {}
    if species == "pigman":
        for name, track in data["woodcut"]["tracks"].items():
            for i, row in enumerate(track["keys"]):
                for j, channel in enumerate(track["channels"][1:], 1):
                    key = f"{name}.{channel}@{row[0]:g}"
                    lo, hi = woodcut._TRACKS[name][channel]
                    step = {"volume": .015, "shaft_depth": .015, "hand_spacing": 1.5}.get(channel, 2.)
                    path = ("woodcut", "tracks", name, "keys", i, j)
                    axes[key] = Axis(key, path, lo, hi, step)
    for group, base in (("preset", ("families", family)), ("idle", ("idle",)), ("follow", ("follow",))):
        for channel, spec in PRESET.items():
            if group != "preset" and channel not in ("f", "z", "r"):
                continue
            key = f"{group}.{channel}"
            axes[key] = Axis(key, ("presets", *base, channel), *spec)
    return axes


def choose_axes(available, params, actions):
    if not params:
        params = ["preset.f", "preset.z", "preset.r", "preset.head_lag", "preset.tail_lag"]
        if "chop" in actions and "handle.grip_x@8" in available:
            params = ["handle.grip_x@8", "chest.lean_deg@9", "pelvis.x@8", *params,
                      "handle.grip_y@11", "handle.angle_deg@13", "chest.yaw_deg@12"]
        if "idle" in actions:
            params = ["idle.f", "idle.z", "idle.r", *params]
    out = {}
    for selector in params:
        found = [k for k in available if k == selector or k.startswith(selector+".")]
        if not found:
            raise ValueError(f"unknown or frozen control: {selector}")
        for k in found:
            out[k] = available[k]
    return list(out.values())


def weights(overrides):
    result = dict(qa_audit.WEIGHTS)
    for pair in overrides:
        key, _, raw = pair.partition("=")
        if key not in result:
            raise ValueError(f"unknown objective: {key}")
        value = float(raw)
        if not isfinite(value) or not 0 < value <= 10000:
            raise ValueError(f"invalid objective weight: {pair}")
        result[key] = value
    return result


def measure(draw, actions):
    """Measure the same baked poses as the audit, not the author's raw controls."""
    tracks = {a: {} for a in actions}

    def sample(s):
        points = tracks[s.action]
        for name, (a, b, c, d, x, y) in s.mats.items():
            if name.startswith("slot_") and name != "slot_tool":
                continue
            # A stationary centre can hide a rotating rigid part.
            w, h = s.rig.parts[name].image.size
            points.setdefault(name, []).append((x, y, a*w/2, b*w/2, c*h/2, d*h/2))
        if "impact" in s.frame.markers:
            points.setdefault("@impact", []).append(s.frame.markers["impact"])

    rows = qa_audit.audit_view(draw, actions=actions, visit=sample)
    for row in rows:
        points = tracks[row["action"]]
        spans = {k: sqrt(sum((max(v)-min(v))**2 for v in zip(*track)))
                 for k, track in points.items() if len(track) == row["count"]}
        row["motion"] = {"total": sum(spans.values()), "body": spans.get("body", 0),
                         "tool": spans.get("slot_tool", 0), "tip": spans.get("@impact", 0)}
        if row["action"] == "chop" and row["species"] == "pigman":
            row["blade"] = points["@impact"][row["impact"]]
        row.pop("events")
        row.pop("checks")
    return rows


def guard(baseline, trial):
    """Non-negotiable constraints cannot be traded for a lower weighted loss."""
    for base, row in zip(baseline, trial, strict=True):
        label = row["view"] + "/" + row["action"]
        for k in ("view", "action", "count", "fps", "impact", "hold"):
            if row[k] != base[k]:
                raise ValueError(f"{label}: changed {k}")
        if "blade" in base and dist(row["blade"], base["blade"]) > .1:
            raise ValueError(f"{label}: shifted blade contact")
        if row["components"]["clock"] > base["components"]["clock"]:
            raise ValueError(f"{label}: timing/contact regression")
        if row["turn"] > max(49., base["turn"]):
            raise ValueError(f"{label}: increased peak turn")
        for key, extent in base["motion"].items():
            if extent > 1 and row["motion"][key] < .85*extent:
                raise ValueError(f"{label}: lost {key} excursion")


class Evaluation:
    def __init__(self, draws, actions):
        self.draws, self.actions = draws, actions
        for draw in self.draws:
            draw.director.script = deepcopy(draw.director.script)
        self.baseline = None

    def __call__(self, data):
        stroke = woodcut.Stroke(data["woodcut"])
        rows = []
        for draw in self.draws:
            script = draw.director.script
            script.stroke, script.preset = stroke, data["presets"]
            draw.invalidate()
            rows.extend(measure(draw, self.actions))
        if self.baseline is None:
            self.baseline = rows
        else:
            guard(self.baseline, rows)
        components = {k: sum(row["components"][k] for row in rows)/len(rows)
                      for k in qa_audit.WEIGHTS}
        return {"components": components, "errors": sum(row["errors"] for row in rows),
                "clips": rows}


def rank(row):
    return row["errors"], row["score"], row["id"]


def pareto(rows):
    """Use only the least hard failures. Suppress duplicate objective vectors."""
    minimum = min(r["errors"] for r in rows)
    frontier = []
    for row in rows:
        if row["errors"] != minimum:
            continue
        def covers(a, b):
            return all(v <= b["components"][k] for k, v in a["components"].items())
        if any(covers(old, row) for old in frontier):
            continue
        frontier = [old for old in frontier if not covers(row, old)]
        frontier.append(row)
    return sorted(frontier, key=rank)


def candidate(source, axes, edits):
    trial = deepcopy(source)
    for axis in axes:
        if axis.name in edits:
            axis.set(trial, edits[axis.name])
    return trial


def search(source, axes, evaluate, objective, budget):
    """Deterministic axial polling. A rejection consumes one evaluation too."""
    if budget < 1 or not axes:
        raise ValueError("a positive budget and at least one parameter are required")
    rows, rejected, seen = [], [], set()
    initial = {axis.name: axis.get(source) for axis in axes}

    def poll(changes):
        key = tuple(sorted(changes.items()))
        if key in seen or len(seen) >= budget:
            return
        index = len(seen)
        seen.add(key)
        try:
            row = evaluate(candidate(source, axes, changes))
            score = sum(row["components"][k]*v for k, v in objective.items())
            if not isfinite(score):
                raise ValueError("non-finite score")
        except ValueError as error:
            if index == 0:
                raise
            rejected.append(dict(id=index, changes=changes, reason=str(error)))
            return
        rows.append(dict(row, id=index, changes=changes, score=score))

    poll({})
    radius = 1.
    while len(seen) < budget and radius >= .125:
        prior = min(rows, key=rank)
        for axis in axes:
            if len(seen) >= budget:
                break
            if radius < 1 and isinstance(axis.step, int):
                continue
            center = min(rows, key=rank)["changes"]
            origin = initial[axis.name]
            for sign in (-1, 1):
                value = axis.move(center.get(axis.name, origin), sign*radius*axis.step)
                if abs(value-origin) > 4*axis.step+1e-9:
                    continue
                changes = dict(center)
                if value == origin:
                    changes.pop(axis.name, None)
                else:
                    changes[axis.name] = value
                poll(changes)
        if min(rows, key=rank) is prior:
            radius *= .5
    front = pareto(rows)
    return dict(budget=budget, evaluations=len(seen), weights=objective, initial=initial,
                baseline=rows[0], winner=front[0], frontier=[r["id"] for r in front],
                trials=rows, rejected=rejected)


def save(directory, source, axes, report):
    def write(path, value):
        path.write_text(json.dumps(value, indent=2, ensure_ascii=False, allow_nan=False)+"\n",
                        encoding="utf-8")

    directory.mkdir(parents=True, exist_ok=True)
    for row in report["trials"]:
        if row["id"] in report["frontier"]:
            dirname = "winner" if row is report["winner"] else f"frontier/{row['id']:04d}"
            row["directory"] = dirname
            target = directory / dirname
            target.mkdir(parents=True)
            for name, value in candidate(source, axes, row["changes"]).items():
                write(target/(name+".json"), value)
    write(directory/"report.json", report)


def csv(text):
    names = [s.strip() for s in text.split(",")]
    if not all(names) or len(names) != len(set(names)):
        raise argparse.ArgumentTypeError("expected unique nonempty comma-separated entries")
    return names


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("key", help="e.g. pet_pigman_foreman")
    cli.add_argument("--out", type=Path, required=True, help="new or empty directory")
    cli.add_argument("--budget", type=int, default=12, help="total evaluations including baseline")
    cli.add_argument("--actions", type=csv, help="default: chop if present, otherwise attack")
    cli.add_argument("--views", type=csv, help="default: all native views")
    cli.add_argument("--params", type=csv, help="track.channel@frame or preset.f, follow.z, idle.r etc.")
    cli.add_argument("--weights", type=csv, default=[], help="override objective weights: name=value,...")
    cli.add_argument("--woodcut", type=Path, help="seed validated woodcut JSON")
    cli.add_argument("--preset", type=Path, help="seed validated presets JSON")
    cli.add_argument("--inputs", type=Path, help="optional prepared 400px source directory")
    args = cli.parse_args()

    if __package__:
        # pose_preview shares the direct-script imports used by the production baker.
        import sys
        sys.path.insert(0, str(Path(__file__).resolve().parent))
    from pose_preview import prepare
    try:
        if args.out.exists() and (not args.out.is_dir() or any(args.out.iterdir())):
            cli.error("--out must be a new or empty directory")
        if args.budget < 1:
            cli.error("--budget must include at least the baseline")
        objective = weights(args.weights)
        base = load_script(preset=args.preset, woodcut=args.woodcut) if args.preset or args.woodcut else default_script()
        first = prepare(args.key, "side", args.inputs, script=deepcopy(base))
        species = first.rig.species
        native = FACING[author(species).facings(species)]
        views = args.views or list(native)
        actions = args.actions or ["chop" if "chop" in first.clips else "attack"]
        if set(views)-set(native) or set(actions)-set(first.clips):
            cli.error(f"{species}: views {list(native)}, actions {list(first.clips)}")
        source = {"woodcut": json.loads((args.woodcut or woodcut.SCRIPT_PATH).read_text(encoding="utf-8")),
                  "presets": deepcopy(base.preset)}
        axes = choose_axes(controls(source, species), args.params, actions)
        draws = [first if v == "side" else prepare(args.key, v, args.inputs, script=deepcopy(base))
                 for v in views]
        report = search(source, axes, Evaluation(draws, actions), objective, args.budget)
        report.update(key=first.rig.key, views=views, actions=actions)
        save(args.out, source, axes, report)
    except (ValueError, OSError) as error:
        cli.error(str(error))
    old, best = report["baseline"], report["winner"]
    print(f"{report['evaluations']} trials ({len(report['rejected'])} rejected); "
          f"errors {old['errors']} -> {best['errors']}; score {old['score']:.6f} -> {best['score']:.6f}")
    print(f"Frontier: {report['frontier']}; winner: {args.out/'winner'}")


if __name__ == "__main__":
    main()
