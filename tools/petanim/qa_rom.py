"""Projected joint range checks for bind-space QA, not runtime IK.

Angles are degrees in the unrotated parent frame (+Y down). For hinges
straight is zero and flexion is positive after correcting the bend side.
An optional rig.rom maps role or exact moving part name to (min, max).
"""
from math import atan2, degrees, hypot, isfinite


# Anatomical envelopes, not per-clip extrema. The soft edge below keeps
# marginal foreshortening distinct from an unequivocal backwards knee.
LIMITS = {
    "biped": dict(neck=(-60, 60), shoulder=(-112, 150), elbow=(-12, 158),
                  forearm=(-125, 132), hip=(-60, 85), knee=(-12, 153)),
    "herd": dict(neck=(-62, 60), hip=(-74, 74), knee=(-14, 142)),
    "canine": dict(neck=(-60, 60), jaw=(-40, 48), hip=(-85, 88), knee=(-15, 147)),
    "wings": dict(neck=(-66, 68), jaw=(-44, 48), wing=(-136, 136),
                  abdomen=(-58, 58), hip=(-80, 98)),
    "heavy": dict(neck=(-55, 55), jaw=(-55, 55), shoulder=(-113, 114),
                  forearm=(-115, 120), knee=(-14, 165), hip=(-90, 90)),
    "birds": dict(neck=(-78, 82), jaw=(-38, 28), wing=(-125, 125),
                  hip=(-98, 87), knee=(-12, 161)),
    "burrow": dict(neck=(-75, 69), shoulder=(-115, 115), hip=(-92, 92),
                   knee=(-18, 158), ear=(-103, 103)),
    "wild": dict(neck=(-75, 73), hip=(-90, 90), knee=(-12, 155),
                 tail=(-99, 99), spine=(-48, 48)),
}


def _relative(s, parent, child):
    """Polar angle of parent^-1 * child; shared shear/scale cancel exactly."""
    a,b,c,d = s.mats[parent][:4]
    e,f,g,h = s.mats[child][:4]
    det = a*d-b*c
    if abs(det) < 1e-9 or (e*h-f*g)*det <= 0:
        return None
    return degrees(atan2((a*f-b*e-d*g+c*h)/det, (d*e-c*f+a*h-b*g)/det))


def _limits(s, role, part):
    defaults = LIMITS[s.family][role]
    overrides = getattr(s.rig, "rom", None) or {}
    lo, hi = overrides.get(part, overrides.get(role, defaults))
    if not -180 <= lo < hi <= 180:
        raise ValueError(f"Invalid ROM for {s.rig.key}/{part}: {lo}, {hi}")
    return lo, hi


def _measure(s, role, parent, part, value, *, uncertain=False, **evidence):
    if value is None or not isfinite(value):
        return
    lo, hi = _limits(s, role, part)
    if lo <= value <= hi:
        return
    # A completely folded limb can round to either -180 or +180. Its
    # distance to the anatomical interval must not jump across this seam.
    excess = min(abs((value-bound+180) % 360-180) for bound in (lo, hi))
    if excess <= 1e-6:
        return
    resting = s.action.startswith("sleep") or s.action in ("death", "knockdown")
    soft = uncertain or resting or s.rig.view != "side" or excess < 8
    s.flag("rom_"+role, parent, part, round(value, 3), [lo, hi],
           excess / (hi-lo), f"{role} outside local range by {excess:.1f} degrees",
           severity="warning" if soft else "error", excess_deg=round(excess,3), **evidence)


def _joint(s, role, parent, part, uncertain=False):
    if parent in s.mats and part in s.mats:
        _measure(s, role, parent, part, _relative(s, parent, part),
                 uncertain=uncertain, basis="relative")


def _neck(s, head):
    _joint(s, "neck", "body", head)
    if head != "head" or "body" not in s.mats or s.rig.view != "side":
        return
    # A translated skull can be buried in the chest with zero local rotation.
    # Don't use this proxy for a view whose bind centres already coincide.
    skull, chest = s.rig.parts[head], s.rig.parts["body"]
    bind = hypot(skull.center[0]-chest.center[0], skull.center[1]-chest.center[1])
    if bind < max(2, .25*skull.image.height):
        return
    a,b,c,d,x,y = s.mats["body"]
    det = a*d-b*c
    if abs(det) < 1e-9:
        return
    u,v = s.mats[head][4]-x, s.mats[head][5]-y
    ratio = hypot(d*u-c*v, a*v-b*u) / (abs(det)*bind)
    if ratio < .33:
        resting = s.action.startswith("sleep") or s.action in ("death", "knockdown")
        s.flag("rom_neck_fold", "body", head, round(ratio,4), .33, (.33-ratio)/.33,
               "skull to chest separation relative to bind pose",
               severity="warning" if resting or ratio >= .2 else "error",
               basis="separation", points=[(x,y),(x+u,y+v)], bind_length=round(bind,3))


def _axis(s, role, parent, part, end):
    """Protraction from the parent's down axis, not from screen vertical."""
    # In a head-on view, sagittal extension is depth, not lateral abduction.
    if s.rig.view != "side" or parent not in s.mats or part not in s.mats or end not in s.mats:
        return
    a,b,c,d = s.mats[parent][:4]
    det = a*d-b*c
    p, q = s.pivot(part), s.pivot(end)
    x, y = q[0]-p[0], q[1]-p[1]
    if abs(det) < 1e-9 or hypot(x,y) < 2:
        return
    angle = degrees(atan2((c*y-d*x)/det, (a*y-b*x)/det))
    _measure(s, role, parent, part, angle, basis="axis", points=[p,q])


def _chain(s, root, middle, end, sign, *, role="knee", projected=False, tip=None):
    if root not in s.mats or middle not in s.mats or end not in s.mats:
        return
    a,b = s.pivot(root), s.pivot(middle)
    c = s.pivot(end) if tip is None else s.point(end,tip)
    u,v = b[0]-a[0], b[1]-a[1]
    x,y = c[0]-b[0], c[1]-b[1]
    first, second = hypot(u,v), hypot(x,y)
    if min(first,second) < 2:
        return  # no reliable direction; socket coverage handles collapsed parts
    if "body" in s.mats:
        xx,yx,xy,yy = s.mats["body"][:4]
        if xx*yy < xy*yx:
            sign = -sign
    angle = sign*degrees(atan2(u*y-v*x, u*x+v*y))
    # The sign of a sagittal fold is not observable looking along the limb.
    if s.rig.view != "side" or projected:
        angle = abs(angle)
    _measure(s, role, root, middle, angle, uncertain=projected or min(first,second) < max(first,second)*.19,
             basis="hinge", endpoint=end, points=[a,b,c])


def _leg(s, root, middle, end, sign, parent="body"):
    _axis(s, "hip", parent, root, middle)
    _chain(s, root, middle, end, sign)


def _biped(s):
    for side in ("near", "far"):
        arm, wrist = side+"_arm", side+"_wrist"
        _axis(s, "shoulder", "body", arm, wrist)
        grip = "grip" if side == "near" else "brace"
        end = next((n for n in (side+"_hand", side+"_fingers", grip) if n in s.mats), None)
        if end:
            _chain(s, arm, wrist, end, 1, role="elbow", projected=end == grip)
        else:
            _joint(s, "forearm", arm, wrist, True)
        thigh, leg, foot = side+"_thigh", side+"_leg", side+"_foot"
        if thigh in s.mats:
            _leg(s, thigh, leg, foot, -1, "belt" if "belt" in s.mats else "body")
        elif side+"_ankle" in s.mats:
            _leg(s, leg, side+"_ankle", foot, -1)
        else:
            _axis(s, "hip", "body", leg, foot)


def check(s):
    """Append ROM findings for one Snapshot; invisible alternates are ignored."""
    family = s.family
    for head in ("head", "face", "mask", "ram"):
        if head in s.mats:
            _neck(s, head)
            break
    if "jaw" in LIMITS[family]:
        for name in ("jaw", "bill", "fang", "fangs"):
            if name in s.mats:
                _joint(s, "jaw", s.rig.parts[name].parent or "body", name)
    if family == "biped":
        _biped(s)
    elif family == "herd":
        for i in range(4):
            p = f"leg_{i}_"
            _leg(s, p+"upper", p+"shin", p+"hoof", -1 if i % 2 else 1)
    elif family == "canine":
        for prefix in ("fore_l_", "fore_r_", "hind_l_", "hind_r_"):
            _leg(s, prefix+"arm", prefix+"shin", prefix+"paw", 1 if prefix.startswith("fore") else -1)
    elif family == "birds":
        for suffix in ("", "_far"):
            _leg(s, "thigh"+suffix, "shin"+suffix, "foot"+suffix, 1)
            _joint(s, "wing", "body", "wing"+suffix)
        for i in range(2):
            _axis(s, "hip", "body", f"ankle_{i}", f"foot_{i}")
    elif family == "wings":
        for wing in ("wing", "wing_far", "wing_0", "wing_1", "hind", "hind_far"):
            if wing in s.mats:
                _joint(s, "wing", s.rig.parts[wing].parent or "body", wing, True)
        _joint(s, "abdomen", "body", "abdomen")
        for i in range(2):
            _axis(s, "hip", "body", f"leg_{i}", f"foot_{i}")
    elif family == "heavy":
        # Spider thighs are mirrored donors. Measure their IK endpoint from
        # heavy._spider's bind triangle instead of the rotated texture axis.
        for i in range(8):
            shin = f"shin_{i}"
            if shin in s.mats:
                x,y = s.rig.parts[shin].pivot
                reach = 24 if s.rig.key == "pet_spider_warrior" else 20
                toe = (x + (-reach if i < 4 else reach), y + 109)
                _chain(s, f"leg_{i}", shin, shin, -1 if i % 4 < 2 else 1, tip=toe)
        for i in range(2):
            _joint(s, "shoulder", "body", f"arm_{i}")
            _joint(s, "forearm", f"arm_{i}", f"tip_{i}")
        for name in ("claw", "far_claw", "upper"):
            _joint(s, "shoulder", "body", name)
        for name in ("piston", "far_piston", "peg_0", "peg_1", "peg_2"):
            _joint(s, "hip", "body", name)
    elif family == "burrow":
        for prefix in ("", "far_"):
            # Rabbit hocks slide across the haunch as the hind foot overtakes
            # the forefoot. Their projected bend has no fixed sign.
            _axis(s, "hip", "body", prefix+"thigh", prefix+"hock")
            _chain(s, prefix+"thigh", prefix+"hock", prefix+"foot", 1, projected=True)
        for ear in ("near", "far"):
            if ear in s.mats and s.rig.parts[ear].parent == "head":
                _joint(s, "ear", "head", ear)
        for upper, lower in (("fore_arm","fore"), ("paw_arm","paw"), ("far_arm","far"),
                             ("paw","toes"), ("far_paw","far_toes")):
            _axis(s, "shoulder", "body", upper, lower)
        for leg, foot in (("rear_leg","rear"), ("back_foot_leg","back_foot"),
                          ("hip_0","foot_0"), ("hip_1","foot_1")):
            _axis(s, "hip", "body", leg, foot)
    elif family == "wild":
        for i in range(4):
            _leg(s, f"thigh{i}", f"shin{i}", f"paw{i}", 1 if i % 2 else -1)
        _joint(s, "tail", "body", "tail")
        _joint(s, "tail", "tail", "tail_tip")
        for i in range(1, 6):
            _joint(s, "spine", "body" if i == 1 else f"body_strip{i-1}_0", f"body_strip{i}_0")
