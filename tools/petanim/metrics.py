"""Measurements from published ANIM matrices and BILD cels, never a reconstructed rig."""
from dataclasses import asdict, dataclass, field
from math import atan2, degrees, hypot, isfinite

from .catalog import LOOPS
from .core import transform

NOISE_DEG = .05


@dataclass(frozen=True)
class Peak:
    value: float
    part: str
    start: int
    end: int


@dataclass
class Sample:
    angles: dict
    variants: dict = field(default_factory=dict)
    body_y: float | None = None
    ink_y: float | None = None
    scale_y: float | None = None


def polar(matrix):
    """Rotation of the orthogonal polar factor, not the first (sheared) axis."""
    a, b, c, d, _, _ = matrix
    det = a*d-b*c
    if not all(map(isfinite, matrix)) or not isfinite(det) or abs(det) < 1e-9:
        raise ValueError("degenerate transform")
    # Factor out a fixed local reflection. A change in parity is not a turn.
    return degrees(atan2(b-c, a+d) if det > 0 else atan2(b+c, a-d)), det


def source_key(part):
    """A symbol may change BILD images without moving its ANIM matrix."""
    return part.name, part.variant


def moment(part, *, allow_empty=False):
    """Alpha area and first moments, relative to the cropped sprite centre."""
    width, height = part.image.size
    alpha = part.image.getchannel("A").tobytes()
    rows = [sum(alpha[i:i+width]) for i in range(0, len(alpha), width)]
    area = sum(rows)
    if not area:
        if allow_empty:  # Packed builds include intentionally invisible expression layers.
            return 0., (0., 0.)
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
            if samples[i].variants.get(key) != samples[j].variants.get(key):
                continue  # Different drawings do not share a local rotation axis.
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


def reversals(samples, noise=NOISE_DEG):
    """Count sign changes on a closed angular-velocity trace, including its seam."""
    counts = {}
    for key in sorted(set().union(*(s.angles for s in samples))):
        trace = [s.angles.get(key) for s in samples]
        if (None in trace or len({parity for _, parity in trace}) != 1
                or len({s.variants.get(key) for s in samples}) != 1):
            counts[key] = None  # No well-defined cycle through a visibility gap.
            continue
        signs = []
        for (a, _), (b, _) in zip(trace, trace[1:]+trace[:1]):
            delta = (b-a+180) % 360 - 180
            if abs(delta) > noise:
                signs.append(delta > 0)
        counts[key] = sum(a != b for a, b in zip(signs, signs[1:]+signs[:1]))
    return counts


def geometry(elements, moments, number, warnings):
    sample = Sample({})
    mass = weighted = 0.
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
        key = source_key(part)
        if key not in moments:
            moments[key] = moment(part, allow_empty=True)
        area, centre = moments[key]
        if not area:
            continue
        sample.angles[name] = (angle, det > 0)
        sample.variants[name] = part.variant
        if slot:
            continue
        y = transform(matrix, centre)[1]
        weight = area * abs(det)
        mass += weight
        weighted += weight * y
        if name == "body":
            sample.body_y = y
            sample.scale_y = hypot(*matrix[2:4])
    if mass:
        sample.ink_y = weighted / mass
    return sample


def measure_clip(draw, action, moments=None):
    bank = draw.bank
    count, fps = draw.clips[action]
    if moments is None:
        moments = {}
    samples, repeated, warnings = [], [], set()
    previous = None
    for i in range(count):
        elements = draw.frame(action, i).elements()
        sample = geometry(elements, moments, i, warnings)
        samples.append(sample)
        pose = tuple((source_key(p), m) for p, m in elements if p.name in sample.angles)
        if pose and pose == previous:
            repeated.append(i)
        previous = pose
    turn = rotation_peak(samples, fps, action in LOOPS, warnings)
    if turn and turn.value / fps > 49:
        warnings.add(f"turn {turn.part}@{turn.start}>{turn.end}")
    flips = reversals(samples) if action == "idle" else {}
    for part, changes in flips.items():
        if changes is not None and changes > 4:
            warnings.add(f"idle reversals {part}={changes}")
    variants = [sample.variants.get("body") for sample in samples]
    return dict(species=bank.species, key=bank.key, bank=bank.name, view=bank.view,
                action=action, count=count, fps=fps, painted=bank.painted,
                body_y=[sample.body_y for sample in samples],
                body_scale_y=[sample.scale_y for sample in samples],
                centroid_y=[sample.ink_y for sample in samples],
                body_variants=variants, body_cels=len(set(variants) - {None}),
                repeated_frames=repeated, impact_frame=bank.impacts.get(action),
                turn_peak_deg_s=asdict(turn) if turn else None,
                turn_peak_deg_frame=turn.value/fps if turn else None,
                joint_reversals=flips, warnings=sorted(warnings))
