"""Pose envelopes and translation-invariant, ink-only action fingerprints."""

from collections import defaultdict
from dataclasses import dataclass
from itertools import combinations
from math import atan2, degrees, hypot

from PIL import Image

from .core import compose, inverse


_REST = {"sleep", "sleep_loop", "sleep_pre"}
_FALL = {"death", "knockdown"}
_TRANSITIONS = {"sleep_pre", "sleep_pst", "slide_in", "slide_out"}
_QUIET = {"idle", "sleep", "sleep_loop", "fish_wait", "frozen"}
_ACCESSORIES = {"lid", "lids", "eyelids", "eyes", "gaze", "pupil", "grip",
                "brace", "ear", "crest", "grit"}
_SIZE = 48


def _angle(m):
    return degrees(atan2(m[1]-m[2], m[0]+m[3]))


def _delta(a, b):
    return abs((a-b+180) % 360-180)


def _signature(inks):
    """A 288-byte silhouette; align bounding centres, retaining aspect ratio."""
    left = min(ink.x for ink in inks)
    top = min(ink.y for ink in inks)
    right = max(ink.box[2] for ink in inks)
    bottom = max(ink.box[3] for ink in inks)
    w, h = right-left, bottom-top
    # Rasterize the union before shrinking. Tiny occluded strips must not
    # count as independent silhouette changes when they move under the torso.
    image = Image.new("L", (w, h))
    for ink in inks:
        image.paste(255, (ink.x-left, ink.y-top), ink.mask)
    scale = _SIZE/max(w, h)
    size = max(1, round(w*scale)), max(1, round(h*scale))
    normalized = Image.new("1", (_SIZE, _SIZE))
    small = image.resize(size, Image.Resampling.BOX)
    normalized.paste(small.point([0]*96 + [255]*160, "1"),
                     ((_SIZE-size[0])//2, (_SIZE-size[1])//2))
    return int.from_bytes(normalized.tobytes(), "little"), h, bottom


def _distance(a, b):
    return (a ^ b).bit_count() / max(1, (a | b).bit_count())


@dataclass
class _Pose:
    i: int
    flag: object
    bits: int
    height: int
    clearance: float
    floor: int
    root: float
    joints: dict


def _capture(s):
    inks = [ink for name, ink in s.masks.items() if ink.area and not name.startswith("slot_")]
    if not inks or "body" not in s.mats:
        return None
    bits, height, floor = _signature(inks)
    root = s.mats["body"]
    undo = inverse(root)
    joints = {}
    for name, m in s.mats.items():
        if (name == "body" or name.startswith("slot_") or name not in s.masks
                or not s.masks[name].area or _ACCESSORIES.intersection(name.split("_"))):
            continue
        relative = compose(undo, m)
        joints[name] = _angle(relative), *relative[4:]
    return _Pose(s.i, s.flag, bits, height, floor-s.com[1], floor, _angle(root), joints)


def _fold(base, end):
    # Independent world-space IK segments do not always share a declared
    # parent. Compare every major segment in the same unrotated torso space.
    values = {}
    for name in sorted(base.joints.keys() & end.joints.keys()):
        a, x, y = base.joints[name]
        b, u, v = end.joints[name]
        turn = _delta(a, b)
        travel = hypot(x-u, y-v) / base.height
        values[name] = max(turn/18, travel/.09), turn, travel
    return values


def _terminal(family, species, base, end, falling):
    height = end.height/base.height
    com = end.clearance/max(1, base.clearance)
    turn = _delta(base.root, end.root)
    changes = _fold(base, end)
    legs = {name: value for name, value in changes.items()
            if any(k in name for k in ("leg", "shin", "thigh", "ankle", "knee"))}
    strict = family == "biped"
    evidence = dict(height_ratio=round(height, 4), com_ratio=round(com, 4),
                    body_turn_deg=round(turn, 2), reference_frame=base.i)
    # A head nod, moving sleeve or twitching ear cannot rescue two extended
    # legs. A foreshortened extremity may fold by translation instead of yaw.
    region = legs if strict and legs else changes
    name = max(region, key=region.get, default="")
    score, angle, offset = region.get(name, (0., 0., 0.))
    evidence.update(joint_turn_deg=round(angle, 2), joint_shift_ratio=round(offset, 4))
    if falling and turn >= 50 and score < (1 if strict else .42):
        threshold = 1. if strict else .42
        end.flag("semantic_rigid_fall", "body", name, score, threshold,
                 (threshold-score)/threshold, "whole-body roll without relative limb fold",
                 **evidence)
    elif strict and score < .78:
        end.flag("semantic_missing_fold", "body", name, score, .78, 1-score/.78,
                 "standing limb configuration retained at rest", **evidence)

    # A flying creature can settle without losing height; a shell or crawler
    # may already lie low when awake. Only an unchanged pose is suspect there.
    if strict:
        h_limit, c_limit = (.8, .78) if falling else (.84, .8)
    elif family in ("herd", "canine") or species == "tallbird":
        h_limit, c_limit = .9, .89
    else:
        if end.floor-base.floor > .08*base.height or score >= .6:
            return
        h_limit, c_limit = .96, .94
    ratio = min(height/h_limit, com/c_limit)
    if ratio > 1:
        end.flag("semantic_upright_fall" if falling else "semantic_standing_sleep",
                 "body", "head" if "head" in end.joints else "", ratio, 1.,
                 (ratio-1)*3, "silhouette and ink centre both retain standing height",
                 severity="error" if strict or score < .4 else "warning", **evidence)


class Semantics:
    """Accumulate sparse key poses across one native view, then compare clips."""

    def __init__(self, rig):
        self.rig = rig
        self.clips = defaultdict(list)
        self.family = None

    def add(self, s):
        self.family = s.family
        count = s.frame.count
        if s.i != count-1 and s.i not in (k*count//8 for k in range(8)):
            return
        pose = _capture(s)
        if pose is not None:
            self.clips[s.action].append(pose)

    def finish(self):
        clips = self.clips
        for poses in clips.values():
            poses.sort(key=lambda p: p.i)
        idle = clips.get("idle")
        standing = sorted(idle, key=lambda p: p.height)[len(idle)//2] if idle else None
        for action in sorted(_REST | _FALL):
            poses = clips.get(action)
            if not poses:
                continue
            if action == "sleep_pre" and clips.get("sleep_loop"):
                if _distance(poses[-1].bits, clips["sleep_loop"][0].bits) < .035:
                    continue  # Do not duplicate the same settled pose.
            falling = action in _FALL
            end = poses[-1]
            if action == "sleep_loop" and standing:
                # Catch a loop that starts curled but drifts back upright.
                end = max(poses, key=lambda p: min(p.height/standing.height,
                                                   p.clearance/max(1, standing.clearance)))
            base = standing or (poses[0] if end is not poses[0] else None)
            if base:
                _terminal(self.family, self.rig.species, base, end, falling)
        active = {"idle": idle} if idle else {}
        for action, poses in sorted(clips.items()):
            if len(poses) < 2 or action in _QUIET:
                continue
            peak = max(_distance(poses[0].bits, p.bits) for p in poses[1:])
            mid = poses[len(poses)//2]
            if peak < .065:
                mid.flag("silhouette_static", "body", "", peak, .065, 1-peak/.065,
                         "low maximum key-pose silhouette change",
                         severity="error" if peak < .025 else "warning",
                         reference_frame=poses[0].i)
            if action not in _TRANSITIONS | _FALL and action != "hit":
                active[action] = poses
        for a, b in combinations(active, 2):
            first, second = active[a], active[b]
            if min(len(first), len(second)) < 4:
                continue
            diffs = [_distance(first[i*(len(first)-1)//8].bits,
                               second[i*(len(second)-1)//8].bits) for i in range(9)]
            mean = sum(diffs)/len(diffs)
            if mean < .035 and max(diffs) < .085:
                second[len(second)//2].flag(
                    "silhouette_duplicate", "body", "", mean, .035, 1-mean/.035,
                    "matching phase silhouettes across actions", severity="warning",
                    other_action=a, other_frame=first[len(first)//2].i,
                    peak_distance=round(max(diffs), 4))
        clips.clear()
