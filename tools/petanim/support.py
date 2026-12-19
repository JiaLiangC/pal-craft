"""Side-view foot slip, measured on the final unmirrored sampler matrices.

The support windows come from the authors' foot clocks, never from the observed
horizontal motion. In the left-facing reference camera a planted point moves
right by speed * 150 / (fps * rig.scale) texels per exposure. Only successive
exposures in the same stance count, including stances across the loop seam.
"""

from dataclasses import dataclass
from math import floor, fsum, isfinite

from .catalog import FAMILY, speed


@dataclass(frozen=True)
class _Step:
    name: str
    cycles: int
    duty: float
    offset: float
    period: int = 0

    def stance(self, source, count):
        # Spider runs use an exact six-exposure clock in heavy._SKITTER.
        if self.period:
            tick = source + self.offset
            return floor(tick / self.period) if tick % self.period <= self.duty else None
        t = source / count * self.cycles
        phase = (t % 1 + self.offset) % 1
        if phase <= self.duty:
            return floor(t) + floor(t % 1 + self.offset)
        return None


def _steps(kind, action):
    """Mirror the contact schedules, not the swing or body trajectories.

    Offsets are additive as in dynamics.Gait.step. A positive landing delay
    therefore becomes a negative offset. An empty schedule means N/A.
    """
    if action not in ("walk", "run"):
        return ()
    run = action == "run"

    def group(names, cycles, duty, offsets=(0, .5)):
        return tuple(_Step(n, cycles, duty, p) for n, p in zip(names, offsets, strict=True))

    if kind == "pigman":
        return group(("near_foot", "far_foot"), 2, .335 if run else .57)
    if kind == "bunnyman":
        return group(("near_foot", "far_foot"), 2, .318 if run else .54, (0, .057 if run else .5))
    if kind == "shadow_monkey":
        feet = group(("near_foot", "far_foot"), 2, .26 if run else .47, (0, .13 if run else .5))
        hands = group(("near_fingers", "far_fingers"), 2, .21 if run else .35,
                      (-.49, -.61) if run else (-.26, -.76))
        return feet + hands
    if FAMILY.get(kind) == "herd":
        bull = kind == "beefalo"
        duty = (.225 if bull else .17) if run else (.58 if bull else .48)
        land = (0, .46, .108, .328) if bull else (0, .411, .069, .327)
        return group((f"leg_{i}_hoof" for i in range(4)), 1, duty,
                     tuple(-p for p in land) if run else (0, -.25, -.5, -.75))
    if FAMILY.get(kind) == "canine":
        cat = kind == "catcoon"
        duty = (.214 if cat else .232) if run else (.49 if cat else .545)
        lag = .070 if cat else .106
        return group(("fore_l_paw", "fore_r_paw", "hind_l_paw", "hind_r_paw"),
                     2 if cat else 1, duty,
                     (-.115, -.115-lag, -.602, -.602-lag) if run else (-.5, 0, -.91, -.41))
    if kind == "tallbird":
        return group(("foot_far", "foot"), 1, .19 if run else .54)
    if kind == "penguin" and not run:
        return group(("foot_0", "foot_1"), 2, .56)
    if kind == "crow" and not run:
        return group(("foot_0", "foot_1"), 2, .22, (0, 0))
    if kind == "rocky":
        return group(("peg_0", "peg_1", "peg_2"), 2 if run else 3, .59, (0, 1/3, 2/3))
    if kind == "rook":
        return group(("rear", "fore"), 3 if run else 2, .57)
    if kind == "leif":
        return group(("root_0", "root_1"), 2, .56)
    if kind == "spider_warrior":
        if run:
            return tuple(_Step(f"shin_{i}", 3, 2, lag, period=6)
                         for i, lag in enumerate((0, 2, 5, 1, 3, 5, 8, 4)))
        offsets = (.415*i + .5*side for side in (0, 1) for i in range(4))
        return group((f"shin_{i}" for i in range(8)), 2, .57, offsets)
    if kind == "rabbit":
        duty = .124 if run else .283
        delay = duty - .04
        return group(("toes", "far_toes", "foot", "far_foot"), 2, duty,
                     (0, -.024, -delay, -delay-.024))
    if kind == "mole":
        from .burrow import MOLE_RUN, MOLE_WALK
        return group(("fore", "far", "rear", "back_foot"), *(MOLE_RUN if run else MOLE_WALK))
    if kind == "otter":
        return group(("paw", "far", "foot_0", "foot_1"), 2, .215 if run else .43,
                     (0, .13, .44, .54) if run else (0, .5, .52, 1.02))
    if kind in ("grassgekko", "saladmander"):
        return group(("paw0", "paw1", "paw2", "paw3"),
                     3 if run or kind == "grassgekko" else 2, .205 if run else .4,
                     (.05, .53, .55, .03))
    # Flying wings, the sliding penguin and the crawling lavae have no flat foot.
    return ()


def contact_names(kind):
    """Bones that can carry weight, including hands used in a quadruped gait."""
    return {s.name for action in ("walk", "run") for s in _steps(kind, action)}


def _sole(rig, part):
    """One *fixed* point in the tile-centred coordinates used by elements()."""
    x, y = part.pivot
    cx, cy = part.center
    kind = rig.species
    if kind == "spider_warrior":
        sign = -1 if int(part.name.split("_")[1]) < 4 else 1
        reach = 24 if rig.key == "pet_spider_warrior" else 20
        return x + sign*reach - cx, y + 109 - cy
    if kind in ("pigman", "bunnyman"):
        return x - cx, y + 14 - cy
    if kind == "rabbit":
        return x - cx - (11 if "toes" in part.name else 32), y + (21 if "toes" in part.name else 22) - cy
    if FAMILY[kind] == "herd":
        return x - cx, y - cy
    # Rigid feet have constant orientation during contact. Sample the source
    # sole once, not a changing lowest pixel on each transformed silhouette.
    alpha = part.image.getchannel("A").point(lambda v: 255 if v > 96 else 0)
    w, h = alpha.size
    base = alpha.getbbox()[3]
    left, _, right, _ = alpha.crop((0, max(0, base-3), w, base)).getbbox()
    # heavy._rocky fits the peg to the pre-outline bottom, one texel above
    # the expanded ink. It is a rotating single bone, not a flat paw tile.
    return (left+right-w)/2, base - h/2 - (1 if kind == "rocky" else .5)


class SupportAudit:
    """Collect one walk/run clip, in sampler space before export reflection."""

    def __init__(self):
        self._clip = None
        self._steps = ()
        self._anchors = {}
        self._samples = {}

    def add(self, rig, frame, elements, fps):
        key = (rig, frame.action, frame.count, fps)
        if self._clip is None:
            self._clip = key
            if rig.view == "side":
                self._steps = _steps(rig.species, frame.action)
        elif key != self._clip:
            raise ValueError("SupportAudit expects a single clip")
        if not self._steps:
            return
        if frame.frame in self._samples:
            raise ValueError("Duplicate exposure in support audit")
        parts = {part.name: (part, matrix) for part, matrix in elements}
        sample = self._samples[frame.frame] = {}
        source = getattr(frame, "source_frame", frame.frame)
        for step in self._steps:
            stance = step.stance(source, frame.count)
            if stance is None:
                continue
            if step.name not in parts:
                raise ValueError(f"{rig.key}/{frame.action}/{frame.frame}: missing support {step.name}")
            part, (a, _, c, _, tx, _) = parts[step.name]
            if step.name not in self._anchors:
                self._anchors[step.name] = _sole(rig, part)
            x, y = self._anchors[step.name]
            at = a*x + c*y + tx
            if not isfinite(at):
                raise ValueError(f"{rig.key}/{frame.action}: non-finite support {step.name}")
            sample[step.name] = (stance, at)

    def report(self):
        if not self._steps:
            return None
        rig, action, count, fps = self._clip
        if len(self._samples) != count:
            raise ValueError("Missing exposure in support audit")
        world_per_px = rig.scale / 150
        expected = speed(rig.species, action) / (fps * world_per_px)
        contacts = {s.name: [] for s in self._steps}
        drift = []
        for start in range(count):
            end = (start + 1) % count
            for step in self._steps:
                first = self._samples[start].get(step.name)
                if first is None:
                    continue
                contacts[step.name].append(start)
                last = self._samples[end].get(step.name)
                if last is None or first[0] != last[0] + (step.cycles if not end else 0):
                    continue
                drift.append((abs(last[1]-first[1]-expected), step.name, start, end))
        peak, foot, start, end = max(drift, key=lambda p: p[0], default=(None,)*4)
        total = fsum(row[0] for row in drift) if drift else None
        mean = total / len(drift) if drift else None
        grounded = sum(bool(row) for row in self._samples.values())
        return {
            "source": "gait_phase", "contacts": contacts, "ground_frames": grounded,
            "airborne_frames": count-grounded, "pairs": len(drift), "expected_px": expected,
            "world_per_px": world_per_px, "foot": foot, "start": start, "end": end,
            "total_px": total, "mean_px": mean, "max_px": peak,
            "total_world": total*world_per_px if drift else None,
            "mean_world": mean*world_per_px if drift else None,
            "max_world": peak*world_per_px if drift else None,
        }
