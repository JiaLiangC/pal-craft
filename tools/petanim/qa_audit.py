"""Deterministic view-level evaluation; no renderer, model or external QA library."""
from collections import Counter, defaultdict
from math import dist

from . import qa_ink, qa_rom, qa_semantic, qa_support
from .metrics import Audit
from .qa_geometry import Snapshot, overlaps, required_parts, sockets


WEIGHTS = {"penetration":5., "joint":4., "balance":3., "anatomy":2.,
           "rom":2., "semantics":4., "arc":1., "rhythm":1., "clock":5.}


def category(kind):
    if kind=="overlap":
        return "penetration"
    if kind in ("socket","dislocation","collapse","grip","missing_part"):
        return "joint"
    if kind in ("floating","support","strut","stiff_run"):
        return "balance"
    if kind.startswith("ink_"):
        return "anatomy"
    if kind.startswith("rom"):
        return "rom"
    if kind.startswith(("semantic","silhouette")):
        return "semantics"
    return "clock"


def inspect(s):
    required_parts(s)
    overlaps(s)
    sockets(s)
    qa_ink.check(s)
    qa_support.check(s)
    qa_rom.check(s)
    return s


def _timing(samples, row, warning):
    # The metrics collector identifies the actual extrema. Keep their values
    # and units, rather than giving a 50 and a 175 degree snap equal loss.
    label, _, data = warning.partition(" ")
    name, _, where = data.partition("@")
    i = int(where.split(">")[-1]) if where else 0
    value, limit = 1, 0
    if label == "turn":
        value, limit = row["turn_peak_deg_frame"], 49
    elif label == "slip":
        value, limit = row["support"]["max_px"] * samples[i].rig.scale / 150, .01
    elif label == "idle":
        label = "idle_reversals"
        name, value = data.removeprefix("reversals ").rsplit("=", 1)
        value, limit = int(value), 4
    elif label == "invalid":
        name = name.removeprefix("matrix ")
    samples[i].flag("timing", name, "", value, limit, value/limit if limit else 1,
                    warning, metric=label)


def _contact(samples, row):
    impact, points = row["impact_frame"], row["endpoint_xy"]
    chop = row["species"] == "pigman" and row["action"] == "chop"
    if impact is None or not 0 <= impact < len(samples):
        if chop:
            samples[0].flag("contact", "slot_tool", "grip", 0, 1, 1,
                            "missing scheduled axe contact", metric="schedule")
        return

    # Don't invent a target for an unmarked action with no physical tip.
    # A woodcutter, however, must track the cutting edge, not a fallback jaw.
    sources = row.get("endpoint_source")
    if chop or any(p is not None for p in points):
        for i, s in enumerate(samples):
            present = i < len(points) and points[i] is not None
            if chop and sources is not None:
                present = present and i < len(sources) and sources[i] == "marker:impact"
            s.checks["contact_points"] = int(present)
            if not present:
                s.flag("contact", "slot_tool" if chop else "", "", 0, 1, 1,
                       "missing contact trajectory sample", metric="endpoint")
    if not chop:
        return
    # A missing point elsewhere in the clip must never mask broken hitstop.
    s = samples[impact]
    window = points[impact:impact+6]
    if len(window) == 6 and all(p is not None for p in window):
        deviation = max(dist(window[0], p) for p in window)
        s.checks["blade_lock"] = 1
        if deviation > .1:
            s.flag("contact", "slot_tool", "grip", deviation, .1, 1+deviation/5,
                   "blade lock broken", metric="blade_lock")
    elif len(window) < 6:
        s.flag("contact", "slot_tool", "grip", len(window), 6, 1,
               "incomplete blade lock window", metric="blade_lock")
    expected = [impact+1, impact+2]
    actual = row["hitstop_frames"] or []
    s.checks["hitstop"] = 1
    if actual != expected:
        delta = len(set(actual) ^ set(expected))
        s.flag("contact", "slot_tool", "grip", delta, 0, max(1, delta),
               "two-exposure hitstop broken", metric="hitstop", actual=actual, expected=expected)


def dynamics(samples,row):
    """A sharp impact is intentional. Measure path reversals away from the
    stop, not raw peak acceleration, and penalise a peak outside the snap."""
    impact = row["impact_frame"]
    points = row["endpoint_xy"]
    arc = rhythm = 0.
    _contact(samples,row)
    if impact is not None and 0 < impact < len(samples) and len(points) == len(samples) and all(points):
        speeds = row["endpoint_speed_px_s"]
        if all(v is not None for v in speeds[1:impact+1]) and max(speeds[1:impact+1])>0:
            peak = max(range(1,impact+1),key=speeds.__getitem__)
            rhythm = max(0.,impact-peak-1)/impact
        skip = {impact, *(row["hitstop_frames"] or [])}
        length = sum(dist(a,b) for a,b in zip(points,points[1:]))
        extra = sum(dist(a,b)+dist(b,c)-dist(a,c)
                    for i,(a,b,c) in enumerate(zip(points,points[1:],points[2:]),1)
                    if i not in skip)
        arc = extra/max(1.,length)
    for warning in row["warnings"]:
        _timing(samples,row,warning)
    return arc,rhythm


def summarize(samples,metrics):
    arc,rhythm = dynamics(samples,metrics)
    events = [e for s in samples for e in s.events]
    checks = Counter()
    for s in samples:
        checks.update(s.checks)
        checks["supports"] += s.support is not None
    count = len(samples)
    values = {k:[0.]*count for k in WEIGHTS}
    for e in events:
        code = category(e["kind"])
        cost = e["loss"] * (1 if e["severity"]=="error" else .25)
        values[code][e["frame"]] += cost
    # A single-frame tear must not disappear behind a long, quiet recovery.
    components = {k:round(.5*max(v)+.5*sum(v)/count,7) for k,v in values.items()}
    components.update(arc=round(arc,7),rhythm=round(rhythm,7))
    first = samples[0]
    return dict(family=first.family,species=first.rig.species,key=first.rig.key,
                view=first.rig.view,action=first.action,count=count,fps=metrics["fps"],
                checks=dict(checks),events=events,components=components,
                errors=sum(e["severity"]=="error" for e in events),
                score=round(sum(WEIGHTS[k]*v for k,v in components.items()),6),
                turn=metrics["turn_peak_deg_frame"],impact=metrics["impact_frame"],
                hold=metrics["hitstop_frames"])


def audit_view(draw, actions=None, visit=None):
    """Run a whole rig in catalogue order. Release all masks after each frame.
    visit(s) can export evidence before release; it must not modify the pose."""
    cache = {}
    audit = Audit(actions=None)
    semantics = qa_semantic.Semantics(draw.rig)
    clips = []
    standing = actions is not None and {"sleep","sleep_pre","sleep_loop","death","knockdown"}.intersection(actions)
    for action,(count,fps) in draw.clips.items():
        reference = action=="idle" and standing and "idle" not in actions
        if actions is not None and action not in actions and not reference:
            continue
        samples = []
        for i in range(count):
            f = draw.frame(action,i)
            elements = draw(action,i,attachments=True)
            audit.add(draw.rig,f,elements,fps)
            s = inspect(Snapshot(draw.rig,f,elements,cache))
            semantics.add(s)
            if visit and not reference:
                visit(s)
            s.masks.clear()
            s.frame = None
            samples.append(s)
        clips.append(samples)
    semantics.finish()
    return [summarize(samples,row) for samples,row in zip(clips,audit.rows,strict=True)
            if actions is None or row["action"] in actions]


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
