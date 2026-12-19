"""Offline clip composition and event-gated attachment tracks."""
from math import cos, radians, sin

from .catalog import BRIDGES, EXTRAS, MARKERS, SPELLS
from .core import Frame, Part, pulse, smooth

from .effects import BURST_FRAMES, sprites


def gesture(frame, animate, clips):
    """Reuse the individual rig's weight shift instead of cloning a generic body."""
    if frame.action in frame.rig.actions:
        frame.rig.actions[frame.action](frame)
        return
    for target,(start,finish) in BRIDGES.get(frame.rig.species,{}).items():
        if frame.action in (start,finish):
            t = frame.frame / (frame.count-1)
            weight = smooth(t if frame.action==start else 1-t)
            stand = Frame(frame.rig,"idle",0,clips["idle"][0])
            moving = Frame(frame.rig,target,0,clips[target][0])
            animate(stand)
            animate(moving)
            frame.blend(stand,1)
            frame.blend(moving,weight)
            frame.offset("body",dy=8*pulse(t,0,.28,1),sy=1-.08*pulse(t,0,.28,1))
            frame.ground_lock = True
            return
    if frame.action not in SPELLS:
        animate(frame)
        return
    t = frame.phase

    def sample(action, phase):
        count = clips[action][0]
        other = Frame(frame.rig,action,min(count-1,int(phase*count)),count)
        other.phase = phase
        animate(other)
        return other

    if frame.action == "cast":
        # Hold anticipation and accelerate through contact. Crossing .5 remains exact.
        phase = .5*t if t < .36 else .18+(.5-.18)*smooth((t-.36)/.14) if t < .5 else t
        frame.blend(sample("attack",phase),1)
        wind = pulse(t,.03,.35,.5)
        if "head" in frame.rig.parts:
            frame.offset("head",angle=10*wind)
        if "tail" in frame.rig.parts:
            frame.offset("tail",angle=-18*wind)
    else:
        # Keep the legs planted. Only upper-body chains brace against the impact.
        brace = pulse(t,0,.42,.99)
        frame.blend(sample("idle",t),1)
        mask = [n for n in frame.rig.parts if n.startswith(
            ("head","arm","claw","shoulder","wing","ear","crown","tail","jaw"))]
        frame.blend(sample("hit",.22),brace*.69,mask)
        body = frame.rig.parts["body"]
        if not any(name.startswith("body_strip") for name in frame.rig.parts):
            frame.offset("body",dy=min(9,body.image.height*.05)*brace,
                         angle=brace*(4 if frame.rig.view=="side" else 0),sx=1+.04*brace,sy=1-.09*brace)


def effect_track(frame, marker):
    """Server success chooses the actual symbol; the bank only defines its path."""
    action = frame.action
    if action not in EXTRAS and action not in SPELLS and action != "attack":
        return None
    rig = frame.rig
    if rig.species == "butterfly" and action == "attack":
        return None
    side = rig.view == "side"
    n = frame.frame
    start = frame.count//2
    special = action in SPELLS
    if special and MARKERS[0][0] <= n < start:
        u = (n - MARKERS[0][0])/(start-MARKERS[0][0])
        x,y = frame.point("body",rig.parts["body"].center)
        x += -91 if side else 0
        y -= 30+35*u
        size = 37+39*smooth(u)
        index = round(2*u)
        angle = 17*(1-u)
        slot = "slot_charge"
    elif start <= n < start+7:
        u = (n-start)/7
        index = min(n-start, BURST_FRAMES-1)
        slot = "slot_impact"
        angle = -12 + 22*u
        width = (1-.4*smooth(u)) * (1+.19*pulse(u,0,.23,.51))
        if action == "fish":
            x,y = frame.markers.get("impact",(-71,325))
            size,angle = 111+21*u,0
        elif action in ("chop","mine"):
            x,y = frame.markers.get("impact",((4 if side else 200), (266 if side else 291)))
            x += (40 if side else 13)*u
            y -= 98*u*(1.35-u)
            size = 134*width
        elif action in ("guard","tend","dig","pick","haul"):
            centre = (-3 if action == "guard" else 87) if side else 200
            x,y = frame.markers.get("impact",(centre,228 if action == "guard" else 312))
            y -= 48*u
            size = (118 if special else 72)*width
        else:
            x,y = frame.markers.get("impact",(-10 if side else 200,235))
            x -= 54*u if side else 0
            y -= 27*u
            size = (139 if special else 83)*width
    else:
        return None
    example = {"chop":"chips","mine":"shards","cast":"ember","guard":"guard","fish":"splash",
               "attack":"slash"}.get(action,"leaf")
    sprite = marker if marker is not None else sprites()[example][index]
    scale = size/128
    a,b = cos(radians(angle))*scale, sin(radians(angle))*scale
    return Part(slot,sprite,(x,y),(x,y),None,0,True,slot,index),(a,b,-b,a,x,y)
