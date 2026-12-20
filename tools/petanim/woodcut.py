"""Three-dimensional, double-handed power stroke for the woodcutter.

The script's 30 local exposures describe one power stroke; the caller maps
its own clip duration onto that interval. Loading and solving need no Pillow
or Blender modules. The two adapters at the end project a pose onto the art.
"""
from bisect import bisect_right
from functools import cached_property
import json
from math import atan2, cos, degrees, dist, radians, sin, tau
from pathlib import Path as FilePath
from types import SimpleNamespace

from .mechanics import Path, add, elbow, mul, sub, view
from .continuity import pole_track, swivel

SCRIPT_PATH = FilePath(__file__).resolve().parent / "scripts" / "woodcut.json"
PERIOD = 30

# Safety envelopes in the 400-unit bind canvas, not editable game parameters.
_GUIDE = {"x": (-200, 500), "y": (-150, 510), "z": (-280, 280)}
_TRACKS = {
    "pelvis": {"x": (110, 290), "y": (245, 360), "belt_deg": (-60, 60)},
    "chest": {"lean_deg": (-70, 70), "yaw_deg": (-85, 85), "lift": (-40, 75),
              "volume": (.6, 1.4), "gaze_deg": (-75, 75)},
    "handle": {"grip_x": (-120, 390), "grip_y": (-80, 395), "grip_z": (-180, 205),
               "angle_deg": (-360, 360), "hand_spacing": (5, 148), "shaft_depth": (-.95, .95)},
    "near_elbow": _GUIDE,
    "far_elbow": _GUIDE,
    "scapula": {"forward": (-85, 85), "shrug": (-70, 70)},
}
_MODEL = {
    "feet": {"near": [(201, 330), (370, 380), (1, 120)],
             "far": [(70, 199), (370, 380), (-120, -1)]},
    "travel_half_stance": (10, 105),
    "arm_lengths": [(35, 140), (35, 140)],
    "leg_lengths": [(25, 100), (25, 100)],
    "collar_offset": [(-65, 65), (-220, -65), (-80, 80)],
    "lean_radius": (10, 180),
    "shoulder_radius": (10, 120),
    "shoulder_lift_ratio": (0, 1),
    "hip_half_width": (8, 90),
    "hip_roll_radius": (5, 85),
    "hip_depth": (1, 90),
    "knee_guide": [(-165, -1), (240, 399), (1, 170)],
    "skull_offset": [(-150, 0), (-165, -15), (-120, 120)],
    "skull_lift_ratio": (0, 1),
    "snout_length": (12, 150),
    "snout_drop": (-55, 100),
    "axe": {"knob_distance": (5, 110), "eye_distance": (60, 215),
            "edge_along": (40, 205), "edge_offset": (5, 135)},
}
_CONTACT = {"frame": (PERIOD // 2, PERIOD // 2), "hold_until": (PERIOD // 2, PERIOD - 2),
            "point": [(-160, 35), (120, 355), (-180, 180)]}


class _Pairs(list):
    """Keep duplicate JSON object members until their full path is known."""


def _unpack(value, path="$"):
    if isinstance(value, _Pairs):
        result = {}
        for key, item in value:
            if key in result:
                raise ValueError(f"{path}.{key}: duplicate field")
            result[key] = _unpack(item, f"{path}.{key}")
        return result
    if isinstance(value, list):
        return [_unpack(item, f"{path}[{i}]") for i, item in enumerate(value)]
    return value


def _fields(value, expected, path):
    if not isinstance(value, dict):
        raise ValueError(f"{path}: expected an object")
    for key in expected:
        if key not in value:
            raise ValueError(f"{path}.{key}: missing field")
    for key in value:
        if key not in expected:
            raise ValueError(f"{path}.{key}: unknown field")


def _check(value, spec, path):
    if isinstance(spec, dict):
        _fields(value, spec, path)
        return {k: _check(value[k], limits, f"{path}.{k}") for k, limits in spec.items()}
    if isinstance(spec, list):
        if not isinstance(value, list) or len(value) != len(spec):
            raise ValueError(f"{path}: expected {len(spec)} coordinates")
        return tuple(_check(v, bounds, f"{path}[{i}]")
                     for i, (v, bounds) in enumerate(zip(value, spec)))
    lo, hi = spec
    if type(value) not in (int, float) or not lo <= value <= hi:
        raise ValueError(f"{path}: expected a finite number in [{lo}, {hi}], got {value!r}")
    return value


def _curve(track, name, limits):
    path = "$.tracks." + name
    _fields(track, ("channels", "keys"), path)
    channels = ["frame", *limits]
    if track["channels"] != channels:
        raise ValueError(f"{path}.channels: expected {channels}")
    keys = track["keys"]
    if not isinstance(keys, list) or len(keys) < 2:
        raise ValueError(f"{path}.keys: expected at least two rows")
    for i, row in enumerate(keys):
        key = f"{path}.keys[{i}]"
        if not isinstance(row, list) or len(row) != len(channels):
            raise ValueError(f"{key}: expected {len(channels)} columns including frame")
        t = _check(row[0], (0, PERIOD), key + "[0] (frame)")
        if (i == 0 and t != 0) or (i and t - keys[i-1][0] < 1e-5) or PERIOD-t < 1e-5:
            raise ValueError(f"{key}[0] (frame): start at 0, strictly increase, stay below {PERIOD}")
        for j, (channel, bounds) in enumerate(limits.items(), 1):
            _check(row[j], bounds, f"{key}[{j}] ({channel})")
    return Path(*keys, period=PERIOD)


class Stroke:
    """One validated take, with its own lazily computed multi-camera pole tracks."""

    def __init__(self, document):
        _fields(document, ("version", "description", "contact", "model", "tracks"), "$")
        if type(document["version"]) is not int or document["version"] != 1:
            raise ValueError("$.version: expected integer 1")
        self.version = document["version"]
        if not isinstance(document["description"], str) or not document["description"].strip():
            raise ValueError("$.description: expected nonempty text")
        self.description = document["description"]
        self.contact = SimpleNamespace(**_check(document["contact"], _CONTACT, "$.contact"))
        for field in ("frame", "hold_until"):
            if type(getattr(self.contact, field)) is not int:
                raise ValueError(f"$.contact.{field}: expected an integer exposure")
        self.model = SimpleNamespace(**_check(document["model"], _MODEL, "$.model"))
        self.model.axe = SimpleNamespace(**self.model.axe)
        if self.model.feet["near"][1] != self.model.feet["far"][1]:
            raise ValueError("$.model.feet: near and far feet must share a ground plane")
        _fields(document["tracks"], _TRACKS, "$.tracks")
        self.paths = {name: _curve(document["tracks"][name], name, limits)
                      for name, limits in _TRACKS.items()}
        # Inspect keys, intermediate motion, and both sides of the blade lock.
        # The pole optimizer itself need only run for a take that is actually used.
        knots = set().union(*(curve.times for curve in self.paths.values()))
        samples = {i/8 for i in range(8*PERIOD)}
        times = sorted(knots)
        samples.update((a+b)/2 for a,b in zip(times, times[1:]))
        samples.update((self.contact.frame-1e-6, self.contact.hold_until+1e-6))
        # Check the authored knots first: an invalid key should be identified
        # directly, not as a side effect in the preceding interpolation span.
        for t in times + sorted(samples - knots):
            self.blocking(t)

    def _key(self, name, t):
        index = bisect_right(self.paths[name].times, t % PERIOD) - 1
        return f"$.tracks.{name}.keys[{index}]"

    def blocking(self, t):
        m, paths, axe = self.model, self.paths, self.model.axe
        px,py,belt = paths["pelvis"](t)
        lean,yaw,lift,volume,gaze = paths["chest"](t)
        x,y,z,angle,slide,pitch = paths["handle"](t)
        if slide >= min(axe.eye_distance, axe.edge_along):
            raise ValueError(f"{self._key('handle', t)}[5] (hand_spacing): grip reaches "
                             f"$.model.axe.eye_distance or $.model.axe.edge_along at frame {t:g}")
        theta = radians(lean)
        cx,cy,cz = m.collar_offset
        clavicle = px+cx+m.lean_radius*volume*sin(theta),py+cy*volume*cos(theta)-lift,cz
        turn = radians(yaw)
        axis = (sin(turn)*m.shoulder_radius, -lift*m.shoulder_lift_ratio, cos(turn)*m.shoulder_radius)
        grip = x,y,z
        alpha = radians(angle)
        axis_length = (1-pitch*pitch)**.5
        shaft = (cos(alpha)*axis_length, sin(alpha)*axis_length, pitch)
        edge = (-sin(alpha),cos(alpha),0)
        # Lock the cutting edge while the shoulders settle. A large correction
        # would hide an erroneous handle key and snap the wrist at the boundary.
        bit = sub(mul(shaft,axe.edge_along),mul(edge,axe.edge_offset))
        if self.contact.frame <= t % PERIOD <= self.contact.hold_until:
            anchor = sub(self.contact.point,bit)
            if dist(grip,anchor) > 12:
                raise ValueError(f"$.contact.point: more than 12 units of correction to "
                                 f"{self._key('handle', t)} with $.model.axe at frame {t:g}")
            grip = anchor
        po = {"root":(px,py,0), "collar":clavicle, "knob":sub(grip,mul(shaft,axe.knob_distance)),
              "eye":add(grip,mul(shaft,axe.eye_distance)), "grip":grip, "shaft":shaft,
              "blade":add(grip,bit)}
        for name,sgn in (("near",1),("far",-1)):
            shoulder = add(clavicle,mul(axis,sgn))
            if sgn > 0:
                forward,shrug = paths["scapula"](t)
                shoulder = add(shoulder,(forward,shrug,0))
            hand = add(grip,mul(shaft,slide)) if sgn>0 else grip
            po[name+"_shoulder"],po[name+"_hand"] = shoulder,hand
            guide = name+"_elbow"
            try:
                po[guide] = elbow(shoulder,hand,paths[guide](t),*m.arm_lengths)
            except ValueError as error:
                raise ValueError(f"$.model.arm_lengths: {name} arm at frame {t:g}, "
                                 f"{self._key('handle', t)}, {self._key(guide, t)}, "
                                 f"{self._key('pelvis', t)}, {self._key('chest', t)}, "
                                 f"{self._key('scapula', t)}: {error}") from error
            foot = m.feet[name]
            po[name+"_foot"] = foot
            hip = (px+sgn*m.hip_half_width,py+sgn*m.hip_roll_radius*sin(radians(belt)),sgn*m.hip_depth)
            po[name+"_hip"] = hip
            kx,ky,kz = m.knee_guide
            try:
                po[name+"_knee"] = elbow(hip,foot,(hip[0]+kx,ky,sgn*kz),*m.leg_lengths)
            except ValueError as error:
                raise ValueError(f"$.model.leg_lengths: {name} leg at frame {t:g}, "
                                 f"$.model.feet.{name}, $.model.knee_guide, "
                                 f"{self._key('pelvis', t)}: {error}") from error
        po["gaze"] = gaze
        po["lean"],po["yaw"],po["belt"],po["volume"] = lean,yaw,belt,volume
        hx,hy,hz = m.skull_offset
        po["skull"] = (clavicle[0]+hx,clavicle[1]+hy+lift*m.skull_lift_ratio,clavicle[2]+hz)
        po["snout"] = add(po["skull"],(-m.snout_length*cos(radians(lean+gaze)),
                                      m.snout_drop-m.snout_length*sin(radians(lean+gaze)),0))
        return po

    @cached_property
    def poles(self):
        poses = [self.blocking(i) for i in range(PERIOD)]
        return {side: pole_track(poses,side) for side in ("near","far")}

    def solve(self, t):
        pose = self.blocking(t)
        for side,track in self.poles.items():
            key = side+"_elbow"
            pose[key] = swivel(pose[side+"_shoulder"],pose[side+"_hand"],pose[key],track(t)[0])
        return pose


def load_script(path=None):
    """Load an independent take; a bad document never replaces the active take."""
    path = SCRIPT_PATH if path is None else FilePath(path)
    try:
        raw = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_Pairs)
        return Stroke(_unpack(raw))
    except (ValueError, OSError) as error:
        raise ValueError(f"{path}: {error}") from error


_DEFAULT = load_script()
FEET = _DEFAULT.model.feet
CONTACT = _DEFAULT.contact.frame


def solve(t):
    return _DEFAULT.solve(t)


LINKS = {
    "spine": ("root","collar"),
    "neck": ("collar","skull"),
    "face": ("skull","snout"),
    **{side+"_"+name:(start,end) for side in ("near","far") for name,start,end in (
        ("clavicle","collar",side+"_shoulder"), ("arm",side+"_shoulder",side+"_elbow"),
        ("forearm",side+"_elbow",side+"_hand"), ("pelvis","root",side+"_hip"),
        ("thigh",side+"_hip",side+"_knee"), ("leg",side+"_knee",side+"_foot"))},
    "shaft": ("knob","eye"), "bit": ("eye","blade")
}


def _carry(f, stroke):
    """Keep the low two-handed grip between swings, including during travel."""
    from .core import pulse
    from .dynamics import gait
    t = f.phase
    moving = f.action in ("walk","run")
    running = f.action == "run"
    p = stroke.solve(0)
    if moving:
        cycle = gait(f,2,.335 if running else .57,37 if running else 24)
        w = cycle.phase*tau
        deep = cos(2*w-.8)
        dx = (6 if running else 4)*sin(w)
        dy = (17*deep-15 if running else 9*deep-4)
        lag = (13 if running else 8)*cos(2*w-1.81)
        lean = -9+4*sin(2*w) if running else 3*sin(2*w-.7)
        look = -3.8*sin(2*w-.96)
        turn = (8 if running else 6)*sin(w)
        gain = getattr(f,"direction",{}).get("bounce_y",1)
        lift = (gain-1)*(17 if running else 9)*(deep-1)
        rock = getattr(f,"direction",{}).get("sway_degrees",0)*sin(w)
        for name,phase,sign in (("near",0,1),("far",.5,-1)):
            x,y,roll = cycle.step(phase)
            _, ground, depth = stroke.model.feet[name]
            p[name+"_foot"] = (200+stroke.model.travel_half_stance*sign+x,ground+y,depth)
            p[name+"_roll"] = roll
    elif f.action == "hit":
        w = 0.
        flinch = pulse(t,0,.27,.76)
        bounce = pulse(t,.30,.62,1)
        dx,dy = 25*flinch-6*bounce,-12*flinch+13*bounce
        lag = -15*flinch+9*bounce
        lean,look,turn = 10*flinch,11*flinch,-9*flinch
    else:
        w = t*tau
        scan = pulse(t,.28,.53,.78)
        dx,dy = 3*sin(w),-6*sin(w-.28)
        lag = 4*sin(w-.93)
        lean,look,turn = 2*sin(w),6*scan-3*sin(w-.48),3*sin(w)
    p["lean"] += lean
    p["gaze"] += look
    p["belt"] -= .43*turn
    p["root"] = add(p["root"],(dx,dy,0))
    p["skull"] = add(p["skull"],(dx+1.8*lean-4*sin(w),dy*.64+lag*.68,turn))
    for key in ("grip","eye","knob","blade","near_hand","far_hand"):
        x,y,z = p[key]
        p[key] = (x+dx+turn*.74,y+.63*dy+lag+(x-150)*.009*turn,z+turn)
    for name,sign in (("near",1),("far",-1)):
        shoulder = add(p[name+"_shoulder"],(dx+lean*1.65+turn*sign,dy,0))
        p[name+"_shoulder"] = shoulder
        hand = p[name+"_hand"]
        guide = elbow(shoulder,hand,p[name+"_elbow"],*stroke.model.arm_lengths)
        if name=="far" and moving:
            # Without this outward bias the projected forearm shrinks to 3
            # texels during the pass, even though the 3-D arm is still bent.
            guide = swivel(shoulder,hand,guide,-30 if running else -20)
        p[name+"_elbow"] = guide
    if moving:
        # Rotate the entire load, including the handle, about the pelvis.
        # The legs below are solved against the original planted targets.
        c,s = cos(radians(rock)),sin(radians(rock))
        cx,cy,_ = p["root"]
        for key,v in p.items():
            if not isinstance(v,tuple) or key.endswith("_foot") or key=="shaft":
                continue
            x,y,z = v
            p[key] = cx+c*(x-cx)-s*(y-cy),cy+lift+s*(x-cx)+c*(y-cy),z
        p["lean"] += rock
    return p


def _swing_time(t, attack):
    if not attack:
        return t
    from .core import pulse
    # On the shorter combat clip, start opening the arms earlier in both arcs.
    return t + .2*pulse(t,3,4.8,6.1) + .46*pulse(t,8,12,CONTACT)


def _strike(t, attack, stroke):
    sweep = _swing_time(t, attack)
    if sweep == t:
        return stroke.solve(t)
    # Preserve the planted stance, spine and their acceleration. Both hands
    # follow a single rigid haft; the elbows bridge back to the live shoulders.
    pose = stroke.blocking(t)
    tool = stroke.solve(sweep)
    for key in ("knob", "eye", "grip", "shaft", "blade", "near_hand", "far_hand"):
        pose[key] = tool[key]
    for side in ("near", "far"):
        key = side+"_elbow"
        pose[key] = elbow(pose[side+"_shoulder"], pose[side+"_hand"], tool[key],
                          *stroke.model.arm_lengths)
    return pose


def draw(f, a):
    """Skin the power stroke; all views are projections of the same performance."""
    from .core import joint, pulse
    from .dynamics import plant, ring, trail
    from .haft import stage, shoulder_chain
    direction = f.rig.view
    t = f.phase*PERIOD
    striking = f.action in ("chop","attack")
    stroke = getattr(f,"stroke",None) or _DEFAULT
    p = _strike(t, f.action == "attack", stroke) if striking else _carry(f, stroke)
    cfg = getattr(f,"direction",{})
    if f.action=="chop" and cfg.get("body_share"):
        # Split the *existing* world-space swing between the wrist and the
        # upper body. Adding the full angle a second time would miss the tree.
        handle = stroke.paths["handle"]
        chest = stroke.paths["chest"]
        raised = max(handle.times[:-1],key=lambda k: handle(k)[3])
        wind = handle(raised)[3]
        arc = wind-handle(CONTACT)[3]
        transfer = arc*cfg["body_share"]
        drive = pulse(t,raised-1.5,CONTACT,26)
        spine = chest(raised)[0]-chest(CONTACT)[0]
        head = chest(raised)[4]-chest(CONTACT)[4]
        p["lean"] += (spine-transfer*cfg["torso_ratio"])*drive
        p["gaze"] += (head-transfer*(1-cfg["torso_ratio"]))*drive
        p["skull"] = add(p["skull"],(4*drive,9*drive,0))
    hit = pulse(t,13,16,21) if striking else 0
    tremor = ring(t,15) if striking else 0
    yaw = sin(radians(p["yaw"]))
    side = direction == "side"
    points = {k:view(xyz,direction) for k,xyz in p.items() if isinstance(xyz,tuple)}
    reach = stage(points,_swing_time(t, f.action == "attack") if striking else 0,direction,stroke)
    advance = 0
    if f.action == "attack":
        # Fighting carries through the target; a cut into wood arrests the bit.
        advance = pulse(t,9,15.5,27)
        plant_step = pulse(t,8,15,28)
        recovery = pulse(t,15,19,24)
        for k,(x,y) in points.items():
            if k not in ("near_foot","far_foot"):
                points[k] = x-(39 if side else 5)*advance,y+(5 if side else 18)*advance+18*recovery
        x,y = points["far_foot"]
        points["far_foot"] = x-38*plant_step,y-18*(pulse(t,8,11,15)+pulse(t,20,24,28))
    rx,ry = points["root"]
    pitch = p["lean"] if side else (1 if a.back else -1)*(6*yaw-9*hit)
    f.set("body",rx-a.cx,ry-31-a.waist,pitch,1-.043*yaw,p["volume"])
    f.set("belt",dy=(5*ring(t,15.55) if striking else 0)-(9 if side else 22)*advance,
          angle=(p["belt"]*.5 if side else 0)-pitch,sy=(.87-.1*hit)/p["volume"])
    neck = f.rig.parts["head"].center
    hx,hy = points["skull"]
    if side:
        hx -= 12 if a.foreman else 13
        hy += 18 if a.foreman else 36
    else:
        hx += (-1 if a.back else 1)*15*yaw
        hy += 23
    head_width,head_height = f.rig.parts["head"].image.size
    head_turn = side and head_width > 200
    if f.action not in ("walk","run"):
        if side:
            extra = max(0,head_width-157)
            hx += 26+41*reach+.23*extra
            if striking:
                hx += 15*pulse(t,3,6,9)+12*pulse(t,11,13.5,15)
            hy -= 11+5*reach+max(0,head_height-149)*.6+.15*extra
        else:
            hx += (1 if a.back else -1)*46*reach
            hy -= 17
    angle = pitch+p["gaze"]-5*tremor if side else pitch*.48
    skull_width = .90-.11*reach if head_turn else 1-(.08*reach if not side else 0)
    f.place("head",joint(neck,hx-neck[0]-6*tremor,hy-neck[1]+7*tremor,
                         angle*(.78 if head_turn else 1),skull_width,.99-.078*hit))
    if side:
        flick = 23*ring(t,15.65,.99,.27) if striking else 5*sin(tau*f.phase-1.2)
        f.set("ear",angle=flick-pitch*.51 + (9*pulse(t,6,10,14) if striking else 0))
    if not a.back and (striking and 14.5 <= t < 17 or f.action=="idle" and .67 < f.phase < .75
                       or f.action=="hit" and .1 < f.phase < .51):
        f.show("lids")

    for name in ("far","near"):
        near = name == "near"
        hip,_ = a.legs[name]
        foot = points[name+"_foot"]
        if not side:
            foot = foot[0],p[name+"_foot"][1]
        joint_pos = f.point("belt",hip)
        plant(f,name,hip,joint_pos,foot,p.get(name+"_roll",0) if side else 0)
        upper,lower,tip = a.arms[name]
        shoulder,e,hand = shoulder_chain(f,a,points,name,reach)
        f.fit(name+"_arm",upper,lower,shoulder,e,(1 if near else .87)*cfg.get("arm_width",1))
        f.fit(name+"_wrist",lower,tip,e,hand,(.95 if near else .84)*cfg.get("forearm_width",1))
        if a.back:
            f.z[name+"_arm"] = 4 if near else -4
            f.z[name+"_wrist"] = 5 if near else -2

    # The palm positions are on one rigid shaft. The top hand slides down
    # towards the lower hand rather than stretching the haft through a glove.
    tool = f.rig.parts["slot_tool"]
    handle = a.grip
    length = tool.image.height*.744
    along = handle[0]-.356*length,handle[1]-.935*length
    f.fit("slot_tool",handle,along,points["grip"],points["eye"],.79 if side else -.77 if a.back else .77)
    f.show("slot_tool")
    f.z["slot_tool"] = -1 if a.back else 9.5
    f.markers["impact"] = points["blade"]
    if striking and 12 < t <= CONTACT:
        before = _swing_time(t-1.17, f.action == "attack")
        prior = {k:view(v,direction) for k,v in stroke.blocking(before).items() if isinstance(v,tuple)}
        stage(prior,before,direction,stroke)
        previous = prior["blade"]
        if advance:
            previous = previous[0]-(39 if side else 5)*advance,previous[1]
        trail(f,previous,points["blade"],-2 if a.back else 7.5)
    for name,endpoint in (("grip","near_hand"),("brace","far_hand")):
        x,y = points[endpoint]
        angle = degrees(atan2(y-points["eye"][1],x-points["eye"][0]))-68
        f.set(name,x-21,y-20,angle,visible=True,z=(-.5 if a.back else 10))
