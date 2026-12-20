"""Foot contacts, load transfer and secondary motion in reference texels."""
from dataclasses import dataclass
from functools import cache
from math import cos, exp, hypot, pi, radians, sin
from .core import joint, pulse
from .catalog import speed


def ring(t, at, frequency=1.55, damping=.56):
    """Free response to a short impulse. Time in exposures, not seconds."""
    dt = t-at
    return 0. if dt <= 0 else sin(frequency*dt)*exp(-dt*damping)


def foot(phase, travel, duty, height):
    """C2 travel in actor space, constant backwards speed throughout stance."""
    if not 0 < duty < 1:
        raise ValueError("stance fraction outside (0,1)")
    t = phase % 1
    x = (t-duty*.5)*travel
    if t <= duty:
        return x,0.,0.
    u = (t-duty)/(1-duty)
    # Minimum-jerk return, with the stance velocity added back. The foot keeps
    # travelling after toe-off rather than reversing at the instant of lift.
    x -= travel * u**3 * (10-15*u+6*u*u)
    lift = 16*u*u*(1-u)**2*(1.18-.4*u)
    roll = 26*pulse(u,0,.32,.7)-11*pulse(u,.56,.86,1)
    return x,-height*lift,roll


@dataclass(frozen=True)
class Gait:
    phase: float
    travel: float
    duty: float
    height: float

    def step(self, offset=0):
        return foot(self.phase+offset,self.travel,self.duty,self.height)


def gait(f, cycles, duty, height):
    # DST's GetSymbolPosition maps 150 bind texels to one world unit at scale 1.
    travel = 150*speed(f.rig.species,f.action)*f.count/(30*f.rig.scale*cycles)
    return Gait((f.phase*cycles)%1,travel,duty,height)


def plant(f, name, hip, root, sole, roll, hidden=44):
    """Lock the flat hoof, let the ankle roll during flight and tuck the knee.

    The drawing can start at a low hem. Move the anatomical hip up under
    the garment instead of flipping a short shank as the foot passes it.
    """
    foot = name+"_foot"
    axle = f.rig.parts[foot].pivot
    theta = radians(roll)
    x,y = sole[0]+14*sin(theta),sole[1]-14*cos(theta)
    if f.rig.species == "pigman":
        # The hip landmark is the bottom of the garment, not the socket.
        # Slide under the belt during the pass without dragging the planted hoof.
        side = f.rig.view == "side"
        run = f.action == "run"
        moving = run or f.action == "walk"
        carry = (.35 if run else .29) if moving else .17
        belt = f.rig.parts["belt"]
        radius = .34*belt.image.width
        socket = hip[0] + carry*(x-root[0])
        socket = max(belt.center[0]-radius, min(belt.center[0]+radius, socket))
        # The base axial skirt has a transparent gap above its lower fringe.
        low_hem = not side and f.rig.key == "pet_pigman_base"
        tx,ty = f.point("belt", (socket, hip[1]-(.25 if low_hem else .68)*hidden))
        # A raised hoof or a low guard foreshortens both segments end-on.
        # Let the socket stay in the woven band rather than lifting it out.
        reach = 43 if low_hem else 57
        if low_hem and (f.action == "guard" or (run and f.rig.view == "front")):
            reach = 31
        top = tx, min(ty, y-reach)
        u,v = x-top[0],y-top[1]
        # Flex under load, extend into push-off, then tuck during the recovery.
        # A perpendicular component preserves the knee's side even on a long
        # diagonal. Start flexing before the hoof reaches the top of its arc.
        if moving:
            phase = (2*f.phase + (.5 if name == "far" else 0)) % 1
            duty = .335 if run else .57
            load = pulse(phase, 0, .42*duty, duty)
            swing = pulse(phase, duty, duty+.33*(1-duty), 1)
            bend = 11 + 7*load + (13 if run else 7)*swing
        else:
            bend = 14 + (7*pulse(f.phase,.36,.55,.78) if f.action == "chop" else 0)
        if side:
            bow = bend/hypot(u,v)
            knee = tx + .49*u - v*bow, top[1] + .49*v + .52*u*bow
        else:
            knee = tx + .5*u + (.44 if name=="near" else -.44)*bend, top[1] + .49*v
    else:
        carry = .24 if hidden and f.action in ("walk","run") else 0
        top = root[0]+carry*(x-root[0]),min(root[1]-hidden,y-54)
        u,v = x-top[0],y-top[1]
        tuck = max(0,1-hypot(u,v)/128)
        out = -20 if f.rig.view=="side" else (7 if name=="near" else -7)
        knee = top[0]+u*.51+out*tuck,top[1]+v*.46
    start = f.rig.parts[name+"_leg"].pivot
    pivot = start if start != hip else axle
    f.fit(name+"_leg",start,axle,knee,(x,y))
    f.fit(name+"_thigh",hip,pivot,top,knee,1.05)
    f.show(name+"_thigh")
    f.place(foot,joint(axle,x-axle[0],y-axle[1],roll,1,1))


@cache
def brush():
    """Tapered ink, bound to the swept tip. Never a second image of the tool."""
    from PIL import Image, ImageDraw
    im = Image.new("RGBA",(48,160))
    pen = ImageDraw.Draw(im)
    for x,lo,hi,width,color in ((20,3,149,3.9,(250,215,145,156)),
                                (29,0,142,1.7,(55,35,21,134)),
                                (33,42,125,1.5,(230,190,131,150))):
        path = []
        for y in range(lo,hi):
            t=(y-lo)/(hi-lo)
            path.append((x-15*sin(pi*t),y,width*(sin(pi*t)**.73)*(.41+t)))
        pen.polygon([(u-w,y) for u,y,w in path]+[(u+w,y) for u,y,w in reversed(path)],color)
    return im


def trail(f, start, end, z=7):
    length = hypot(end[0]-start[0],end[1]-start[1])
    if length >= 30:
        f.show("slot_sweep")
        f.fit("slot_sweep",(20,0),(20,155),start,end,min(1.25,length/143))
        f.z["slot_sweep"] = z
