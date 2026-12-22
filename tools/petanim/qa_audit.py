"""Grade only evidence present in published ANIM/BILD frames."""
from collections import Counter, defaultdict

from . import qa_semantic
from .metrics import measure_clip
from .qa_geometry import Snapshot, overlaps, required_parts

WEIGHTS = {"penetration": 5., "missing": 5., "semantics": 4., "clock": 5.}


def _moving(action):
    return action in {"walk", "run", "attack", "chop"} or action.startswith("sig_")


def category(kind):
    if kind == "overlap":
        return "penetration"
    if kind == "missing_part":
        return "missing"
    if kind.startswith(("semantic", "silhouette")):
        return "semantics"
    return "clock"


def _timing(samples, row, warning):
    # The metrics collector identifies the actual extrema. Keep their values
    # and units, rather than giving a 50 and a 175 degree snap equal loss.
    label, _, data = warning.partition(" ")
    name, _, where = data.partition("@")
    i = int(where.split(">")[-1]) if where else 0
    value, limit = 1, 0
    if label == "turn":
        value, limit = row["turn_peak_deg_frame"], 49
    elif label == "idle":
        label = "idle_reversals"
        name, value = data.removeprefix("reversals ").rsplit("=", 1)
        value, limit = int(value), 4
    elif label == "invalid":
        name = name.removeprefix("matrix ")
    samples[i].flag("timing", name, "", value, limit, value/limit if limit else 1,
                    warning, metric=label)


def _check_clip(samples, row):
    """Check exposures, not authored contacts or IK constraints absent in ANIM."""
    s = samples[0]
    impact = row["impact_frame"]
    if impact is not None:
        s.checks["impact_times"] = 1
        if type(impact) is not int or not 0 <= impact < len(samples):
            s.flag("timing", "slot_impact", "", impact, len(samples)-1, 1,
                   "contact frame outside clip", metric="schedule")
    if not _moving(s.action):
        return
    s.checks["moving_clips"] = 1
    if row["painted"] and row["body_cels"] < 2:
        s.flag("semantic_static", "body", "", row["body_cels"], 2, 1,
               "moving painted clip has no change of body drawing", metric="body_cels")
    elif len(row["repeated_frames"]) == len(samples)-1:
        s.flag("semantic_static", "body", "", 1, 2, 1,
               "all actor exposures are identical", metric="exposures")
    elif s.silhouette is not None:
        # Distinct cels can contain the same outline. This is evidence for
        # review, not proof of a frozen actor (interior ink may still move).
        peak = max(qa_semantic.distance(s.silhouette, other.silhouette)
                   for other in samples if other.silhouette is not None)
        if peak < .025:
            s.flag("silhouette_static", "body", "", peak, .025, 1-peak/.025,
                   "low silhouette change across actual exposures", severity="warning")


def summarize(samples, metrics):
    _check_clip(samples, metrics)
    for warning in metrics["warnings"]:
        _timing(samples, metrics, warning)
    events = [e for s in samples for e in s.events]
    checks = Counter()
    for s in samples:
        checks.update(s.checks)
    count = len(samples)
    values = {k:[0.]*count for k in WEIGHTS}
    for e in events:
        code = category(e["kind"])
        cost = e["loss"] * (1 if e["severity"]=="error" else .25)
        values[code][e["frame"]] += cost
    # A single-frame tear must not disappear behind a long, quiet recovery.
    components = {k:round(.5*max(v)+.5*sum(v)/count,7) for k,v in values.items()}
    first = samples[0]
    result = dict(family=first.family,species=first.bank.species,key=first.bank.key,
                view=first.bank.view,action=first.action,count=count,fps=metrics["fps"],
                checks=dict(checks),events=events,components=components,
                errors=sum(e["severity"]=="error" for e in events),
                score=round(sum(WEIGHTS[k]*v for k,v in components.items()),6),
                turn=metrics["turn_peak_deg_frame"],impact=metrics["impact_frame"],
                painted=metrics["painted"], body_cels=metrics["body_cels"],
                repeated_frames=metrics["repeated_frames"])
    return result


def audit_view(draw, actions=None, visit=None):
    """One view at a time. Retain scalar evidence, not full-resolution masks."""
    cache, rows = {}, []
    for action, (count, _) in draw.clips.items():
        if actions is not None and action not in actions:
            continue
        samples = []
        metrics = measure_clip(draw, action, cache.setdefault("ink_centroid", {}))
        for i in range(count):
            frame = draw.frame(action, i)
            s = Snapshot(draw.bank, frame, frame.elements(), cache)
            required_parts(s)
            overlaps(s)
            if _moving(action):
                inks = [v for k, v in s.masks.items() if v.area and not k.startswith("slot_")]
                s.silhouette = qa_semantic.signature(inks) if inks else None
            if visit:
                visit(s)
            s.masks.clear()
            samples.append(s)
        rows.append(summarize(samples, metrics))
    return rows


def signature(event):
    evidence = event.get("evidence", {})
    return (event["kind"], event["part_a"], event["part_b"],
            evidence.get("metric", ""), evidence.get("other_action", ""))


def compact(row):
    """Keep the worst frame plus all affected frame numbers per defect pair."""
    groups = defaultdict(list)
    for e in row["events"]:
        groups[signature(e),e["severity"]].append(e)
    worst = []
    for entries in groups.values():
        peak = max(entries,key=lambda e:e["loss"])
        by_frame = defaultdict(float)
        for e in entries:
            by_frame[e["frame"]] = max(by_frame[e["frame"]], e["loss"])
        frames = sorted(by_frame)
        worst.append(dict(peak,frames=frames,occurrences=len(entries),
                          frame_losses=[by_frame[i] for i in frames]))
    worst.sort(key=lambda e:(e["severity"]!="error",-e["loss"],e["frame"]))
    return {**row,"events":worst,"findings":len(row["events"])}
