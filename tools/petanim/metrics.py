"""Numerical motion QA on the unquantized, bind-space output of the sampler."""

import csv
from dataclasses import asdict, dataclass
from io import StringIO
import json
from math import atan2, degrees, dist, hypot, isfinite
from pathlib import Path

from . import catalog
from .core import transform


AUDITED = {"idle", "attack", "walk", "run", "work", *catalog.SPELLS, *catalog.EXTRAS}
NOISE_DEG = .05
LOOPS = catalog.LOOPS


@dataclass(frozen=True)
class Peak:
    value: float
    part: str
    start: int
    end: int


@dataclass
class Sample:
    angles: dict
    feet: dict
    body_y: float | None
    ink_y: float | None
    marker: tuple | None
    scale_y: float | None = None
    source: str | None = None


def polar(matrix):
    """Rotation of the orthogonal polar factor, not the first (sheared) axis."""
    a, b, c, d, _, _ = matrix
    det = a*d-b*c
    if not all(map(isfinite, matrix)) or not isfinite(det) or abs(det) < 1e-9:
        raise ValueError("degenerate transform")
    # Factor out a fixed local reflection. A change in parity is not a turn.
    return degrees(atan2(b-c, a+d) if det > 0 else atan2(b+c, a-d)), det


def moment(part):
    """Alpha area and first moments, relative to the cropped sprite centre."""
    width, height = part.image.size
    alpha = part.image.getchannel("A").tobytes()
    rows = [sum(alpha[i:i+width]) for i in range(0, len(alpha), width)]
    area = sum(rows)
    if not area:
        raise ValueError(f"{part.name}: no ink")
    x = sum(i*sum(alpha[i::width]) for i in range(width))
    y = sum(j*value for j, value in enumerate(rows))
    return area / 255., (x/area + .5 - width/2, y/area + .5 - height/2)


def frame_pairs(n, cyclic):
    for i in range(n if cyclic and n > 1 else n-1):
        yield i, (i+1) % n


def rotation_peak(samples, fps, cyclic, warnings):
    peak = None
    for i, j in frame_pairs(len(samples), cyclic):
        old, new = samples[i].angles, samples[j].angles
        for key in sorted(old.keys() & new.keys()):
            a, flip = old[key]
            b, next_flip = new[key]
            if flip != next_flip:
                warnings.add(f"reflection {key}@{i}>{j}")
                continue
            speed = abs((b-a+180) % 360 - 180) * fps
            if peak is None or speed > peak.value:
                peak = Peak(speed, key, i, j)
    return peak


def extremes(series):
    values = [(v, i) for i, v in enumerate(series) if v is not None]
    if values:
        return min(values), max(values, key=lambda item: item[0])


def contact(samples, frame, fps):
    """Adjacent speeds, then reverse travel along the incoming direction."""
    if not 0 < frame < len(samples)-1:
        return None
    a, b, c = (samples[j].marker for j in (frame-1, frame, frame+1))
    if None in (a, b, c):
        return None
    dx, dy = b[0]-a[0], b[1]-a[1]
    length = hypot(dx, dy)
    after = hypot(c[0]-b[0], c[1]-b[1])
    reverse = None
    if length > 1e-7:
        reverse = 0.
        for record in samples[frame+1:frame+4]:
            if record.marker is None or record.source != samples[frame].source:
                break
            x, y = record.marker
            reverse = max(reverse, ((b[0]-x)*dx + (b[1]-y)*dy)/length)
    return frame, length*fps, after*fps, reverse


def geometry(elements, moments, number, warnings):
    angles = {}
    mass = weighted = 0.
    body_y = scale = None
    for part, matrix in elements:
        name = part.name
        slot = part.layer.startswith("slot_") or name.startswith("slot_")
        if slot and part.layer != "slot_tool":
            continue
        try:
            angle, det = polar(matrix)
        except ValueError:
            warnings.add(f"invalid matrix {name}@{number}")
            continue
        angles[name] = (angle, det > 0)
        if slot:
            continue
        if name not in moments:
            moments[name] = moment(part)
        area, centre = moments[name]
        weight = abs(det) * area
        mass += weight
        weighted += weight * transform(matrix, centre)[1]
        if name == "body":
            pivot = tuple(a-b for a, b in zip(part.pivot, part.center))
            body_y = transform(matrix, pivot)[1]
            scale = hypot(*matrix[2:4])
    if body_y is None:
        warnings.add(f"missing body@{number}")
    return Sample(angles, {}, body_y, weighted/mass if mass else None, None, scale)


def marker(rig, frame, elements):
    point = getattr(frame, "markers", {}).get("impact")
    if point is None or len(point) != 2 or not all(map(isfinite, point)):
        return None
    # Ground settling can translate a pose after the authored point is set.
    for part, matrix in elements:
        if part.name == "body" and hasattr(frame, "point"):
            raw = frame.point("body", part.center)
            return tuple(p+a-b for p, a, b in zip(point, matrix[4:], raw))
    return point


def _tip(part, leading):
    """Pick one physical ink point in bind space, never a changing AABB corner."""
    w, h = part.image.size
    mask = part.image.getchannel("A").point(lambda a: int(a >= 64)).tobytes()
    x, y = (a-b for a, b in zip(part.pivot, part.center))
    rim = []
    for j in range(h):
        row = mask[j*w:(j+1)*w]
        left = row.find(b"\x01")
        if left >= 0:
            rim.extend((i+.5-w/2, j+.5-h/2) for i in (left, row.rfind(b"\x01")))
    if not rim:
        return None
    if leading:
        return min(rim, key=lambda p: (p[0], abs(p[1])))
    return max(rim, key=lambda p: (p[0]-x)**2 + (p[1]-y)**2)


def _endpoint(rig, frame, elements, tips):
    point = marker(rig, frame, elements)
    if point is not None:
        return point, "marker:impact"
    by_name = {p.layer if p.layer == "slot_tool" else p.name: (p, m)
               for p, m in elements if p.layer == "slot_tool" or not p.layer.startswith("slot_")}
    for name in ("slot_tool", "near_wrist", "near_hand", "near_fingers", "jaw", "bill",
                 "ram", "horn", "fang", "fangs", "claw", "proboscis", "sting", "nose",
                 "head", "face", "feelers", "mask", "tip_0"):
        if name not in by_name:
            continue
        part, matrix = by_name[name]
        if part.name not in tips:
            leading = rig.view == "side" and name in ("head", "jaw", "bill", "ram", "face")
            tips[part.name] = _tip(part, leading)
        if tips[part.name] is not None:
            return transform(matrix, tips[part.name]), "ink:"+part.name
    return None, None


def endpoint(rig, frame, elements):
    """Public pose probe for compiler callers; returns (x, y) or None."""
    return _endpoint(rig, frame, elements, {})[0]


def reversals(samples, noise=NOISE_DEG):
    """Count sign changes on a closed angular-velocity trace, including its seam."""
    counts = {}
    for key in sorted(set().union(*(s.angles for s in samples))):
        trace = [s.angles.get(key) for s in samples]
        if None in trace or len({parity for _, parity in trace}) != 1:
            counts[key] = None  # No well-defined cycle through a visibility gap.
            continue
        signs = []
        for (a, _), (b, _) in zip(trace, trace[1:]+trace[:1]):
            delta = (b-a+180) % 360 - 180
            if abs(delta) > noise:
                signs.append(delta > 0)
        counts[key] = sum(a != b for a, b in zip(signs, signs[1:]+signs[:1]))
    return counts


def compression(samples, support):
    if not support:
        return None
    best = None
    n = len(samples)
    for name, numbers in support.get("contacts", {}).items():
        planted = set(numbers)
        for first in sorted(planted):
            start = samples[first].ink_y
            if (first-1) % n in planted or start is None:
                continue
            for dt in range(1, n):
                i = (first+dt) % n
                if i not in planted or samples[i].ink_y is None:
                    break
                value = max(0., samples[i].ink_y - start)
                if best is None or value > best.value:
                    best = Peak(value, name, first, i)
    return best


def _sweep(samples, fps, loop):
    speeds = [None] * len(samples)
    for i, j in frame_pairs(len(samples), loop):
        a, b = samples[i], samples[j]
        if a.marker is not None and b.marker is not None and a.source == b.source:
            speeds[j] = dist(a.marker, b.marker) * fps
    return speeds


def _clip(rig, action, fps, samples, holds, support, warnings):
    count = len(samples)
    loop = action in LOOPS
    turn = rotation_peak(samples, fps, loop, warnings)
    flips = reversals(samples) if action == "idle" else None
    if flips:
        for part, value in flips.items():
            if value is not None and value > 4:
                warnings.add(f"idle reversals {part}={value}")
    if turn and turn.value/fps > 49:
        warnings.add(f"turn {turn.part}@{turn.start}>{turn.end}")
    if support and (support.get("max_px") or 0.)*rig.scale/150 > .01:
        warnings.add(f"slip {support['foot']}@{support['start']}>{support['end']}")
    scheduled = catalog.has_contact(rig.species, action)
    k = count//2 if scheduled else None
    speeds = _sweep(samples, fps, loop)
    dip = compression(samples, support)
    strike = None
    if k is not None and 0 < k < count-1 and None not in speeds[k:k+2]:
        strike = contact(samples, k, fps)
    row = {
        "species": rig.species, "key": rig.key, "bank": rig.name, "view": rig.view,
        "action": action, "count": count, "fps": fps, "loop": loop,
        "endpoint_xy": [s.marker for s in samples], "endpoint_speed_px_s": speeds,
        "endpoint_source": [s.source for s in samples],
        "body_scale_y": [s.scale_y for s in samples], "body_y": [s.body_y for s in samples],
        "centroid_y": [s.ink_y for s in samples],
        "turn_peak_deg_s": asdict(turn) if turn else None, "joint_reversals": flips,
        "turn_peak_deg_frame": turn.value/fps if turn else None,
        "support": support, "compression_px": asdict(dip) if dip else None,
        "impact_frame": k, "hitstop_frames": holds if scheduled else None,
        "impact_in_px_s": strike[1] if strike else None,
        "impact_out_px_s": strike[2] if strike else None,
        "recoil_px": strike[3] if strike else None, "warnings": sorted(warnings),
    }
    for field in ("body_y", "centroid_y", "body_scale_y"):
        bounds = extremes(row[field])
        for label, pair in zip(("min", "max"), bounds or ((None, None),)*2):
            row[field+"_"+label], row[field+"_"+label+"_frame"] = pair
    return row


class Audit:
    """Stream one ordered clip at a time. Keep scalars, never rigs from old banks."""

    def __init__(self, actions=AUDITED):
        self.actions = actions
        self.rows = []
        self._rig = self._active = None

    def add(self, rig, frame, elements, fps):
        if self.actions is not None and frame.action not in self.actions:
            return
        index = frame.frame
        key = (id(rig), frame.action, frame.count, fps)
        if self._active is None:
            if index or frame.count < 1 or not isfinite(fps) or fps <= 0:
                raise ValueError(f"{frame.action}: invalid first sample or clock")
            self._active = key
            if self._rig is not rig:
                self._rig, self._moments, self._tips = rig, {}, {}
            self._samples, self._warnings, self._holds = [], set(), []
            self._support = self._last = None
            if frame.action in ("walk", "run") and rig.view == "side":
                from .support import SupportAudit
                self._support = SupportAudit()
        if key != self._active or index != len(self._samples):
            raise ValueError(f"{frame.action}[{index}]: out-of-order or incomplete clip")
        if self._support is not None:
            self._support.add(rig, frame, elements, fps)
        row = geometry(elements, self._moments, index, self._warnings)
        row.marker, row.source = _endpoint(rig, frame, elements, self._tips)
        self._samples.append(row)
        # The contact point may stay put while the chest settles. Only count
        # hitstop if the complete actor, including a rigid tool, is frozen.
        contact_index = frame.count//2
        if index == contact_index:
            self._last = {p.name: m for p, m in elements if p.name in row.angles}
        elif index > contact_index and self._last:
            pose = {p.name: m for p, m in elements if p.name in row.angles}
            if pose == self._last:
                self._holds.append(index)
            else:
                self._last = None
        if index+1 == frame.count:
            support = self._support.report() if self._support is not None else None
            self.rows.append(_clip(rig, frame.action, fps, self._samples, self._holds,
                                   support, self._warnings))
            self._active = self._last = self._support = None

    def _complete(self):
        if self._active:
            raise ValueError(f"incomplete clip: {self._active[1]}")

    def json(self):
        self._complete()
        return json.dumps({"schema": 1, "clips": self.rows,
                           "units": {"frame": "zero-based, speed indexed by arrival",
                                     "px": "bind canvas, +Y down", "speed": "px/s",
                                     "centroid": "non-slot alpha area x absolute determinant",
                                     "body_scale_y": "length of transformed local Y axis",
                                     "support": "absolute horizontal drift per supported foot pair; "
                                                "world_per_px=rig.scale/150",
                                     "idle_noise_deg": NOISE_DEG}},
                          allow_nan=False, separators=(",", ":")) + "\n"

    def write(self, folder):
        self._complete()
        folder = Path(folder)
        folder.mkdir(parents=True, exist_ok=True)
        reports = folder/"motion_metrics.json", folder/"motion_metrics.csv"
        if any(path.is_symlink() for path in reports):
            raise ValueError("motion reports cannot overwrite symbolic links")
        reports[0].write_text(self.json(), encoding="utf-8")
        reports[1].write_text(self.csv(), encoding="utf-8")

    def csv(self):
        self._complete()
        stream = StringIO()
        writer = csv.writer(stream, lineterminator="\n")
        identity = ("species", "key", "bank", "view", "action", "fps", "count")
        columns = ("endpoint_speed_px_s", "body_scale_y", "body_y", "centroid_y")
        support_columns = ("total_px", "max_px", "foot", "start", "end")
        writer.writerow((*identity, "frame", "endpoint_source", "endpoint_x", "endpoint_y",
                         *columns, "impact", "hitstop", "support_feet",
                         *("drift_"+key for key in support_columns), "ground_frames", "support_pairs",
                         "compression_px", "peak_deg_s", "turn_part", "turn_start", "turn_end",
                         "impact_in_px_s", "impact_out_px_s", "recoil_px", "joint_reversals", "warnings"))
        for clip in self.rows:
            shared = [clip[key] for key in identity]
            support = clip["support"] or {}
            contacts = support.get("contacts", {})
            drift = [support.get(key) for key in support_columns]
            turn = clip["turn_peak_deg_s"] or {}
            metrics = (support.get("ground_frames"), support.get("pairs"),
                       (clip["compression_px"] or {}).get("value"),
                       *(turn.get(key) for key in ("value", "part", "start", "end")),
                       clip["impact_in_px_s"], clip["impact_out_px_s"], clip["recoil_px"])
            flips = json.dumps(clip["joint_reversals"], sort_keys=True, separators=(",", ":"))
            flags = "; ".join(clip["warnings"])
            for i, point in enumerate(clip["endpoint_xy"]):
                stance = ";".join(k for k in sorted(contacts) if i in contacts[k]) if support else None
                impact = clip["impact_frame"]
                hold = clip["hitstop_frames"]
                values = (*shared, i, clip["endpoint_source"][i], *(point or (None, None)),
                          *(clip[key][i] for key in columns),
                          int(i == impact) if impact is not None else None,
                          int(i in hold) if hold is not None else None, stance, *drift, *metrics,
                          flips if i == 0 else None, flags if i == 0 else "")
                writer.writerow("null" if x is None else x for x in values)
        return stream.getvalue()

    def summary(self):
        self._complete()
        flagged = sum(bool(r["warnings"]) for r in self.rows)
        lines = [f"Motion: {len(self.rows)} clips / {sum(r['count'] for r in self.rows)} frames; "
                 f"{flagged} review. Idle reversals >4; turn >49 deg/f; slip >0.01 wu/f."]

        def flips(r):
            return max((v or 0 for v in (r["joint_reversals"] or {}).values()),default=0)

        idle = [r for r in self.rows if r["action"] == "idle"]
        if idle:
            scale = [v for r in idle for v in r["body_scale_y"] if v is not None]
            limits = f"; scale_y={min(scale):.3f}..{max(scale):.3f}" if scale else ""
            lines.append(f"Idle: {len(idle)} clips; max reversals={max(map(flips,idle))}{limits}")
        gait = [r for r in self.rows if r["action"] in ("walk","run") and r["view"]=="side"]
        if gait:
            measured = [r["support"] for r in gait if (r["support"] or {}).get("max_px") is not None]
            worst = max((s["max_px"] for s in measured),default=None)
            drift = f"{worst:.3g}px" if worst is not None else "N/A"
            lines.append(f"Gait: {len(measured)} measured; {len(gait)-len(measured)} N/A; "
                         f"{sum(s['pairs'] for s in measured)} pairs; max drift={drift}")

        def priority(r):
            drift = (r["support"] or {}).get("max_px") or 0
            return bool(r["warnings"]), flips(r)>4, drift>.01, r["turn_peak_deg_frame"] or 0

        # Show warnings first, then one worst-case representative per action.
        # Suppress repeated palette variants; keep every row in JSON and CSV.
        selected, seen = [], set()
        for row in sorted(self.rows, key=priority, reverse=True):
            if row["warnings"] or row["action"] not in seen:
                selected.append(row)
                seen.add(row["action"])
        shown = selected[:28-len(lines)]
        for row in shown:
            metrics = []
            if row["joint_reversals"]:
                changes = [(n, k) for k, n in row["joint_reversals"].items() if n is not None]
                if changes:
                    n, name = max(changes)
                    metrics.append(f"idle-max={n}/{name}")
            if row["turn_peak_deg_frame"] is not None:
                metrics.append(f"turn={row['turn_peak_deg_frame']:.2f}deg/f")
            support = row["support"]
            if support and support.get("max_px") is not None:
                metrics.append(f"drift={support['total_px']:.2f}/{support['max_px']:.2f}px "
                               f"{support['foot']}@{support['start']}>{support['end']}")
            if row["impact_in_px_s"] is not None:
                metrics.append(f"impact={row['impact_in_px_s']:.0f}>{row['impact_out_px_s']:.0f}px/s "
                               f"hold={row['hitstop_frames']}")
            if row["centroid_y_min"] is not None:
                metrics.append(f"Y={row['centroid_y_min']:.1f}..{row['centroid_y_max']:.1f}")
            metrics.extend(row["warnings"][:2])
            lines.append(f"{row['key']}/{row['view']}/{row['action']}: " + "; ".join(metrics))
        if len(self.rows) > len(shown):
            lines.append(f"... {len(self.rows)-len(shown)} more clips in JSON/CSV")
        return "\n".join(lines)
