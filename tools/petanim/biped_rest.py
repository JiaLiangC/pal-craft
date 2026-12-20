"""Biped rest transitions and ground-supported terminal poses."""

from math import atan2, cos, degrees, hypot, radians, sin, tau

from .core import Frame, inverse, joint, pulse, smooth, transform
from .dynamics import ring


def _standing(f, a):
    from .biped import _pose
    if not hasattr(a, "stand"):
        rest = Frame(f.rig, "idle", 0, 1)
        _pose(rest, a)
        for name in ("slot_tool", "slot_sweep", "grip", "brace"):
            if name in f.rig.parts:
                rest.hide(name)
        a.stand = rest
    return a.stand


def _mix(a, b, amount):
    return a + (b-a)*amount


def _turn(start, target, amount):
    return start + ((target-start+180) % 360-180)*amount


def _pin(pose, name):
    return pose.point(name, pose.rig.parts[name].pivot)


def _hinge(f, base, name, point, angle, weight, scale=1):
    """Orient a rigid tip about its moving socket without inheriting shear."""
    a, b, c, d, _, _ = base.matrix(name)
    start = degrees(atan2(b-c, a+d))
    pivot = f.rig.parts[name].pivot
    f.place(name, joint(pivot, point[0]-pivot[0], point[1]-pivot[1],
                        _turn(start, angle, weight), scale, scale))


def _link(f, base, name, pin, end, start, axis, weight, size=1., width=1.):
    """Sweep a segment through an angle instead of lerping through its root."""
    x, y = base.point(name, pin)
    u, v = base.point(name, end)
    initial = degrees(atan2(v-y, u-x))
    angle = radians(_turn(initial, axis, weight))
    length = hypot(u-x, v-y) * size
    target = start[0]+length*cos(angle), start[1]+length*sin(angle)
    f.fit(name, pin, end, start, target, width)
    return target


def _legs(f, a, base, side, load, roll, fall):
    near = side == "near"
    chain = ("leg", "ankle") if a.monkey else ("thigh", "leg")
    upper, lower = (side+"_"+part for part in chain)
    foot = side+"_foot"
    root = "belt" if a.pig else "body"
    # The hip socket is hidden under the skirt, above the painted leg root.
    socket = transform(inverse(base.matrix(root)), _pin(base, upper))
    hip = f.point(root, socket)
    top = f.rig.parts[upper].pivot
    shin = f.rig.parts[lower].pivot
    axle = f.rig.parts[foot].pivot
    knee = axle if a.pig else shin
    bend = 1 if a.side or not near else -1
    thigh = 90 + bend*56
    calf = 90 - bend*53
    if fall:
        angles = (161, 208, 94) if near else (201, 112, 52)
    elif a.pig:
        angles = (56, 4, -61) if near else (94, -4, -63)
    elif a.monkey:
        angles = (96, -6 if a.side else -28, -39) if near else (27, -28, -62)
    else:
        angles = (108, 27, -44) if near else (45, -38, -65)
    # Preserve the winding selected at the crouch, also for the mirrored leg.
    upper_axis = _turn(thigh, angles[0], roll)
    lower_axis = _turn(calf, angles[1], roll)
    t = _link(f, base, upper, top, knee, hip, upper_axis, load,
              1-.08*roll, 1.05 if a.pig else 1.)
    thigh = f.matrix(upper)
    p = _link(f, base, lower, shin, axle, t, lower_axis, load, 1-.09*roll)
    if f.rig.parts[upper].parent == lower:
        # Rabbit thigh art is parented to the shin; restore its independent
        # hip-to-knee pose after solving the parent in world space.
        f.place(upper, thigh)
    _hinge(f, base, foot, p, angles[2], roll)


def _arms(f, a, base, side, brace, roll, fall):
    near = side == "near"
    upper, lower = side+"_arm", side+"_wrist"
    shoulder, elbow, hand = a.arms[side]
    socket = shoulder
    if a.monkey and a.side and not near:
        socket = max(shoulder[0], a.cx-52), shoulder[1]
    elif a.monkey and not (a.side or a.back or fall) and near:
        # Open the lead shoulder before the head dips onto the folded hands.
        open_arm = smooth(3.5*brace)
        socket = shoulder[0]+9*open_arm, shoulder[1]+6*open_arm
    elif a.pig and near:
        # The visible shoulder follows the chest into the roll. Slide its
        # projection down the rib cage as the near arm takes the weight.
        retreat = 27 if a.side else 49
        socket = shoulder[0]-14*roll, shoulder[1]+retreat*roll
    pin = f.point("body", socket)
    if fall:
        aim, palm = (135, 176) if near else (147, 92)
        if a.monkey and not near:
            aim, palm = (62, 152) if a.side else (136, 34)
    elif a.monkey:
        aim, palm = (53, 161) if near else (59, 184)
    else:
        aim, palm = (83 if a.side else 52, 133) if near else (156, 178)
    if not a.side and not near:
        aim = 137
        if a.monkey and not fall:
            palm = 24
    point = _link(f, base, upper, shoulder, elbow, pin, aim, brace, 1-.04*roll)
    paw = _link(f, base, lower, elbow, hand, point, palm, brace, 1-.08*roll)
    if a.monkey:
        curl = (-101 if near else -64) if fall else (73 if near or a.side else -76)
        _hinge(f, base, side+"_fingers", paw, curl, roll)
    if roll > .15 and not a.back:
        # The resting cheek sits on the hand, never behind the palm.
        f.z[lower] = 4.6 if near else -2
        if a.monkey:
            f.z[side+"_fingers"] = 4.8 if near else -1


def _timing(f):
    t = f.phase
    if f.action == "death":
        return (smooth((t-.04)/.41), smooth((t-.18)/.61),
                smooth((t-.11)/.57), smooth((t-.24)/.57))
    if f.action == "sleep_pst":
        return (1-smooth((t-.5)/.5), 1-smooth((t-.17)/.64),
                1-smooth((t-.29)/.62), 1-smooth((t-.03)/.56))
    t = f.sleep
    return (smooth(t/.48), smooth((t-.16)/.69), smooth((t-.1)/.66),
            smooth((t-.24)/.72))


def _settle(f, a, roll):
    """Don't balance a sleeping body on a crest, a tuft or a single ear."""
    if roll <= .52:
        return
    from .biped import _bottom
    weight = smooth((roll-.52)/.48)
    cranial = {"head", "ear", "ear_tip", "other_ear", "other_ear_tip"}
    floor = max(_bottom(f, a, n) for n in a.edge if n not in cranial | {"tail", "tail_tip"})

    def support(name, y):
        adjustment = min(0, floor-y)
        m = f.matrix(name)
        f.place(name, (*m[:5], m[5]+weight*adjustment))

    support("head", max(_bottom(f, a, n) for n in cranial if n in a.edge))
    if a.rabbit:
        support("tail", _bottom(f, a, "tail"))


def pose(f, a):
    base = _standing(f, a)
    f.local.update(base.local)
    f.visible.update(base.visible)
    f.z.update(base.z)
    f.ground_lock = True
    fall = f.action == "death"
    load, roll, brace, nod = _timing(f)
    wave = sin(tau*f.phase) if f.action == "sleep_loop" else 0.
    shock = ring(f.frame, 10, 1.1, .64) if fall else 0.
    crouch = load * (1-roll)
    bank = 77 if fall else (-26 if a.monkey else -73)
    lean = _mix(-12*crouch, bank, roll) - 7*shock
    x, y = _pin(base, "body")
    shift = 77 if a.pig else 53 if a.rabbit else 18
    x += (-1 if fall else 1)*shift*roll - 10*crouch
    f.set("body", x-a.cx, y-a.waist, lean, 1-.09*roll+.014*wave,
          1-.075*crouch-.04*roll+.012*wave)
    if a.pig:
        f.set("belt", angle=-.24*lean)
    neck = f.point("body", a.neck)
    if a.pig and fall:
        # Roll onto the far shoulder. The skull slides to its visible edge
        # rather than remaining suspended over the original upright neck.
        neck = neck[0]+(56 if a.side else 35)*nod, neck[1]+(83 if a.side else 33)*nod
    elif a.pig and not a.side:
        neck = neck[0]-25*nod, neck[1]+47*nod
    elif a.rabbit:
        neck = neck[0]+(10 if fall else -4)*nod, neck[1]+(43 if fall else 14)*nod
    if a.monkey:
        if fall:
            neck = neck[0]+(40 if a.side else 20)*nod, neck[1]+(88 if a.side else 47)*nod
        elif not a.side:
            neck = neck[0]-12*nod, neck[1]+24*nod
    _hinge(f, base, "head", neck, (58 if fall else -32)+wave+4*shock, nod)
    if "lids" in f.rig.parts and nod > .48:
        f.show("lids")
    if a.pig and a.side:
        f.set("ear", angle=17*nod - 15*shock + wave)
    if a.rabbit:
        f.offset("tail", angle=22*roll)
        for i, name in enumerate(("ear", "other_ear")):
            f.offset(name, angle=(31-8*i)*(1 if fall else -1)*nod + 6*shock + wave)
            f.offset(name+"_tip", angle=(13+8*i)*nod - 11*shock)
    if a.monkey:
        _hinge(f, base, "tail", f.point("body", f.rig.parts["tail"].pivot),
               (-33 if fall else 16) + 2*wave, roll)
        f.offset("tail_tip", angle=(-28 if fall else 44)*roll+11*shock)
    for side in ("far", "near"):
        _legs(f, a, base, side, load, roll, fall)
        _arms(f, a, base, side, brace, roll, fall)
    _settle(f, a, roll)
