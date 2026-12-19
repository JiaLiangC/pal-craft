"""Optional numeric side-view gestures. This reader never imports a model."""
import json
from math import hypot, isfinite
from pathlib import Path
import re

from . import catalog


ACTIONS = ("cast", "guard", "haul")
LIMIT = 160
_STRIP = re.compile(r"(.+)_strip[0-9]+_[01]")
_IDENTITY = (1, 0, 0, 1, 0, 0)


def timing(species, action):
    if not isinstance(species, str) or species not in catalog.FAMILY:
        raise ValueError(f"unknown species: {species!r}")
    clips = catalog.timing(species)
    if action not in ACTIONS or action not in clips:
        raise ValueError(f"{species}: unsupported special action {action!r}")
    frames, fps = clips[action]
    impact = (next(i for i, name in catalog.MARKERS if name == "impact")
              if action in catalog.SPELLS else frames // 2)
    if not 0 < impact < frames-1:
        raise ValueError(f"{action}: invalid catalog contact frame")
    return frames, fps, impact


def check_names(points):
    if not isinstance(points, dict) or not 4 <= len(points) <= 5:
        raise ValueError("expected 4 or 5 named points")
    for name in points:
        if (not isinstance(name, str) or not re.fullmatch("[a-z0-9_]+", name)
                or name.startswith("slot_") or _STRIP.fullmatch(name)):
            raise ValueError(f"invalid or reserved bone name: {name!r}")


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON field: {key!r}")
        result[key] = value
    return result


def _invalid_number(value):
    raise ValueError(f"invalid nonfinite JSON number: {value}")


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique,
                          parse_constant=_invalid_number)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error


def validate_take(data):
    if not isinstance(data, dict):
        raise ValueError("take must be a JSON object")
    fields = {"version", "species", "action", "fps", "frames", "impact", "tracks"}
    for field in sorted(fields ^ data.keys()):
        raise ValueError(f"$.{field}: {'unexpected' if field in data else 'missing'} field")
    frames, fps, impact = timing(data["species"], data["action"])
    for key, expected in (("version", 1), ("frames", frames), ("fps", fps), ("impact", impact)):
        if type(data[key]) is not int or data[key] != expected:
            raise ValueError(f"$.{key}: expected integer {expected}")
    check_names(data["tracks"])
    for bone, samples in data["tracks"].items():
        name = f"$.tracks.{bone}"
        if not isinstance(samples, list) or len(samples) != frames:
            raise ValueError(f"{name}: expected {frames} frames")
        for i, xy in enumerate(samples):
            if not isinstance(xy, list) or len(xy) != 2:
                raise ValueError(f"{name}[{i}]: expected [dx,dy]")
            for j, v in enumerate(xy):
                if type(v) not in (float, int) or not -LIMIT <= v <= LIMIT:
                    raise ValueError(f"{name}[{i}][{j}]: expected finite offset in [-{LIMIT},{LIMIT}]")
                if i == 0 and v != 0:
                    raise ValueError(f"{name}[0]: first frame must be [0,0]")
    return data


def load_take(path):
    if path is None:
        return None
    data = read_json(path)
    try:
        return validate_take(data)
    except ValueError as error:
        raise ValueError(f"{path}: {error}") from error


def apply_take(rig, frame, take, view):
    """Add one validated take after posing. No partial writes on a failed frame."""
    if (take is None or view != "side" or rig.view != "side"
            or rig.species != take["species"] or frame.action != take["action"]):
        return False
    i = frame.frame
    if frame.rig is not rig or frame.count != take["frames"] or type(i) is not int or not 0 <= i < frame.count:
        raise ValueError(f"{rig.key}/{frame.action}: take and frame clocks do not match")
    tracks = take["tracks"]
    check_names(tracks)
    offsets = {}
    for name, rows in tracks.items():
        part = rig.parts.get(name)
        key = f"{rig.key}/{frame.action} $.tracks.{name}[{i}]"
        if part is None or part.layer.startswith("slot_") or name in rig.sockets:
            raise ValueError(f"{key}: expected an existing, non-slot rig part")
        if not frame.visible.get(name, part.visible):
            raise ValueError(f"{key}: part is hidden on this frame")
        offsets[name] = rows[i]

    # Ribbon cells are independently placed roots but share mesh vertices.
    for name in rig.parts:
        strip = _STRIP.fullmatch(name)
        if strip and strip[1] in offsets:
            offsets[name] = offsets[strip[1]]

    # Parts are topological. Subtract the nearest tracked ancestor's displacement,
    # then invert only the parent's linear basis (rotation, scale and shear).
    # Original rotations and planted poses remain intact, including at zero delta.
    inherited = {None: (0, 0)}
    updates = {}
    body = offsets.get("body", (0, 0))
    for name, part in rig.parts.items():
        before = inherited[part.parent]
        after = inherited[name] = offsets.get(name, before)
        if name not in offsets:
            if (not part.parent and name != "body" and not part.layer.startswith("slot_")
                    and frame.visible.get(name, part.visible) and hypot(*body) > 64):
                raise ValueError(f"{rig.key}/{frame.action} $.tracks.body[{i}]: "
                                 f"would detach independent part {name}; reduce --scale")
            continue
        key = f"{rig.key}/{frame.action} $.tracks.{name}[{i}]"
        # Independent roots have no FK joint but still need to stay near the
        # body. Bound *relative* separation, not a shared whole-body translation.
        if name in tracks and name != "body":
            ref = before if part.parent else body
            gap = hypot(after[0]-ref[0], after[1]-ref[1])
            limit = min(64, max(18, .65 * min(part.image.size)))
            if gap > limit:
                raise ValueError(f"{key}: {gap:.1f} units from {part.parent or 'body'} "
                                 f"would detach the part (limit {limit:g}); reduce --scale")
        dx, dy = after[0]-before[0], after[1]-before[1]
        if dx == 0 and dy == 0:
            continue
        a,b,c,d,_,_ = frame.matrix(part.parent)
        det = a*d-b*c
        if not isfinite(det) or abs(det) < 1e-7:
            raise ValueError(f"{key}: singular parent transform")
        u,v,w,z,x,y = frame.local.get(name, _IDENTITY)
        updates[name] = (u,v,w,z,x+(d*dx-c*dy)/det,y+(a*dy-b*dx)/det)
        if not all(map(isfinite, updates[name])):
            raise ValueError(f"{key}: invalid transformed offset")
    frame.local.update(updates)
    return True
