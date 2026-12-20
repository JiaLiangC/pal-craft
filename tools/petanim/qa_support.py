"""Projected weight, real sole patches and loaded leg geometry in bind texels."""

from functools import lru_cache
from math import atan2, degrees, hypot

from .catalog import speed, timing
from .core import FLOOR
from .support import _steps, contact_names


@lru_cache(maxsize=None)
def _schedule(kind, action):
    if action in ("walk", "run"):
        return _steps(kind, action)
    names = contact_names(kind)
    if kind == "shadow_monkey":
        names -= {"near_fingers", "far_fingers"}
    elif kind == "otter":
        names -= {"paw", "far"}
    elif kind == "mole" and action in ("mine", "dig", "work"):
        names.discard("fore")  # The rake is a tool, even when it hits dirt.
    return tuple(sorted(names))


def _patch(ink):
    """Only the strip touching the ground counts, not the heel or whole limb."""
    w, h = ink.mask.size
    band = min(h, max(2, min(6, round(h*.13))))
    left, _, right, _ = ink.mask.crop((0, h-band, w, h)).getbbox()
    return ink.x+left, ink.x+right, ink.y+h


def _ground(s, name, stride):
    """Ground Y in the camera's depth plane, not a common image scanline.

    Match the depth offsets in herd._legs/_feet and canine._side/_axial.
    The gait clock gives horizontal travel during stance, independent of the
    observed height. A lifted hoof cannot redefine the ground for itself.
    """
    side, back = s.rig.view == "side", s.rig.view == "back"
    if s.family == "herd":
        leg = int(name.split("_")[1])
        y = FLOOR - 12*(leg >= 2)
        if not side:
            y -= 25*(bool(leg % 2) == back)
            y += (.27 if back else -.27)*(stride or 0)
        return y
    if s.family == "canine":
        if side:
            return FLOOR - 9*name.endswith("_r_paw")
        facing = name.startswith("fore") != back
        floor = (360 if stride is not None else 378) if facing else 337
        return min(378, floor + (.178 if back else -.178)*(stride or 0)*(1 if facing else .73))
    return FLOOR


def _biped(s, feet, moving):
    """Measure the knee's perpendicular deflection from the hip-ankle chord."""
    if s.family != "biped" or s.rig.view != "side":
        return
    legs = []
    for side in ("near", "far"):
        upper, lower, foot = (side+"_"+n for n in ("thigh", "leg", "foot"))
        if upper not in s.mats:
            upper, lower = lower, side+"_ankle"
        if not all(n in s.mats for n in (upper, lower, foot)):
            continue
        hip, knee, ankle = (s.pivot(n) for n in (upper, lower, foot))
        dx, dy = ankle[0]-hip[0], ankle[1]-hip[1]
        length = hypot(dx, dy)
        if dy <= 1:
            continue
        sag = abs((knee[0]-hip[0])*dy - (knee[1]-hip[1])*dx)/length
        evidence = dict(hip=hip, knee=knee, ankle=ankle, reach_px=length,
                        bend_px=sag, loaded=foot in feet)
        legs.append((ankle[0], lower, foot, dx, dy, sag/length, evidence))
    if not legs:
        return
    if not moving:
        _, leg, foot, dx, dy, flex, data = max(legs)
        angle = degrees(atan2(dx, dy))
        hold = s.action in ("idle", "frozen", "haul") or .44 <= s.i/s.frame.count <= .72
        if foot in feet and hold and angle > 16 and flex < .065 and dy > 45:
            s.flag("strut", leg, foot, angle, 16, (angle-16)/16,
                   "Straight rear brace under load (degrees from vertical)",
                   severity="error" if angle >= 21 and flex < .05 else "warning", **data)
    elif s.action == "run":
        for _, leg, foot, dx, dy, flex, data in legs:
            # A long trailing leg at push-off is normal. A nearly vertical
            # locked knee propping the torso high above the ankle is not.
            limit = 132 if s.rig.species != "shadow_monkey" else 155
            if dy > limit and abs(dx) < .52*dy and flex < .035 and (not feet or foot in feet):
                s.flag("stiff_run", leg, foot, dy, limit, (dy-limit)/limit,
                       "Long straight shank with little knee deflection",
                       severity="error" if feet and dy > limit*1.18 else "warning", **data)


def check(s):
    """One observation only. Ballistic gaps are determined by the authored clock."""
    s.support = None
    kind, action = s.rig.species, s.action
    moving = action in ("walk", "run")
    if not moving and action not in ("idle", "frozen", "haul", "guard", "work", "chop",
                                     "mine", "dig", "pick", "tend", "fish_wait"):
        return
    schedule = _schedule(kind, action)
    if not schedule:
        return
    stride = {}
    reach = 0.
    if moving:
        source = getattr(s.frame, "source_frame", s.i)
        count, fps = timing(kind)[action]
        travel = speed(kind, action)*150*count/(fps*s.rig.scale)
        for p in schedule:
            if p.stance(source, s.frame.count) is None:
                continue
            phase = ((source/s.frame.count*p.cycles) % 1 + p.offset) % 1
            duty = p.duty/p.period if p.period else p.duty
            if p.period:
                phase = (source + p.offset) % p.period / p.period
            stride[p.name] = (phase-.5*duty)*travel/p.cycles
            reach = max(reach, .5*travel*duty/p.cycles)
        names = stride
    else:
        names = schedule
    patches = {n: _patch(s.masks[n]) for n in names if n in s.masks and s.masks[n].area}
    if not patches:
        _biped(s, {}, moving)
        return
    side = s.rig.view == "side"
    gaps = {n: _ground(s, n, stride.get(n))-p[2] for n, p in patches.items()}
    closest = min(gaps, key=gaps.get)
    gap = gaps[closest]
    clearance = (16 if side else 30) if moving else (12 if side else 19)
    if gap > clearance:
        s.flag("floating", closest, "", gap, clearance, (gap-clearance)/clearance,
               "Expected stance above floor (px)", soles=patches, clearance_px=gaps,
               severity="error" if gap > clearance*1.6 else "warning")
        return
    feet = {n: p for n, p in patches.items() if gaps[n] <= clearance}
    left = min(feet, key=lambda n: feet[n][0])
    right = max(feet, key=lambda n: feet[n][1])
    lo, hi = s.support = (feet[left][0], feet[right][1])
    _biped(s, feet, moving)
    if s.com is None:
        return
    cx, cy = s.com
    miss = max(lo-cx, cx-hi)
    # A running animal's projected centre can pass beyond a single support.
    # Account for the camera displacement during half a stance, not swing.
    margin = max(13., .23*abs(FLOOR-cy))
    if moving:
        # End-on, allow the lateral transfer over a single supporting limb.
        # Only the authored stance determines the interval shown on the overlay.
        width = s.masks["body"].mask.width if "body" in s.masks else 0
        margin += reach if side else max(14., .26*width)
    if miss > margin:
        firm = s.action in ("idle", "frozen", "haul") or (
            s.action in ("chop", "mine") and .46 <= s.i/s.frame.count <= .68)
        hard = miss > margin*(1.5 if firm else 2.2)
        s.flag("support", left, right, miss, margin, (miss-margin)/margin,
               "Ink centroid outside support interval (px)", com=s.com, soles=feet,
               severity="error" if hard else "warning")
