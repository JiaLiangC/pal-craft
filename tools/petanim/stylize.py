"""Key-pose direction in bind space. Never changes gameplay or adds runtime bones."""
from math import cos, exp, radians, sin, sqrt

from .catalog import FAMILY
from .core import CX, FLOOR, Frame, compose, smooth, transform
from .layers import gesture


def remap(frame, count, peak, cfg):
    """Warp just the windup. Preserve contact, recovery, and the external clock."""
    strength = cfg["snap_strength"]
    hit = count//2
    if not strength or frame >= hit:
        return frame
    launch = hit-cfg["snap_frames"]
    arrive = min(launch, hit*cfg["anticipation_ratio"])
    extreme = peak*count
    if frame < arrive:
        held = extreme*smooth(frame/arrive)
    elif frame <= launch:
        held = extreme
    else:
        u = (frame-launch)/(hit-launch)
        held = extreme + (hit-extreme)*u**cfg["timing_power"]
    return frame + strength*(held-frame)


def about(origin, sx, sy, shear=0.):
    x,y = origin
    return sx,0.,shear,sy,x*(1-sx)-shear*y,y*(1-sy)


def project(origin, depth, scale, yaw):
    """Perspective of a foreshortened plane anchored at a joint, focal length 1."""
    z = depth*(1-1/scale)
    magnification = 1/(1-z)
    return about(origin,magnification*cos(radians(yaw*depth)),magnification)


class Director:
    def __init__(self, rig, pose, clips, script):
        self.rig, self.pose, self.clips = rig,pose,clips
        self.config = {a:script.resolve(rig.species,a) for a in clips}
        self.script = script
        self.family = script.families[FAMILY[rig.species]]
        self.curves, self.peaks = script.curves,script.peak
        self.heights = {}

    def _sample(self, action, number):
        count = self.clips[action][0]
        cfg = self.config[action]
        source = remap(number,count,self.peaks[cfg["pose"]],cfg) if cfg else number
        f = Frame(self.rig,action,source,count)
        f.direction = cfg
        f.stroke = self.script.stroke
        gesture(f,self.pose,self.clips)
        f.source_frame = source
        # Event and exposure numbers are authoritative, even after retiming.
        f.frame = number
        return f

    def _height(self,action,i):
        key = action,i % self.clips[action][0]
        if key not in self.heights:
            raw = self._sample(*key)
            self.heights[key] = raw.point("body",self.rig.parts["body"].center)[1]
        return self.heights[key]

    def frame(self,action,i):
        cfg = self.config[action]
        if cfg and cfg["hitstop_frames"]:
            hit = self.clips[action][0]//2
            if hit < i <= hit+cfg["hitstop_frames"]:
                f = self._direct(action,hit)
                # The body freezes for two additional exposures. Effects and
                # server cues see the original clock and never repeat contact.
                f.frame = i
                return f
        return self._direct(action,i)

    def _direct(self,action,i):
        f = self._sample(action,i)
        cfg = self.config[action]
        if not cfg:
            return f
        if self.rig.species=="pigman" and not f.visible.get("grip",False):
            # Rescale artwork across each bone, keeping both endpoints fixed.
            for side in ("near","far"):
                arm,wrist = side+"_arm",side+"_wrist"
                start = self.rig.parts[arm].pivot
                end = self.rig.parts[wrist].pivot
                a,b = f.point(arm,start),f.point(arm,end)
                m = f.matrix(wrist)
                f.fit(arm,start,end,a,b,cfg["arm_width"])
                f.place(wrist,m)
                f.offset(wrist,sx=cfg["forearm_width"])
        hit = f.count//2
        phase = i*cfg["cycles"]/f.count
        curve = self.curves[cfg["pose"]]
        stretch,skew,depth,_ = curve(phase)
        dt = i-hit
        shock = 0.
        if dt > 0 and cfg["overshoot"]:
            shock = (cfg["overshoot"]*sin(dt*cfg["overshoot_frequency"])*
                     exp(-dt*cfg["overshoot_damping"])*smooth((f.count-i)/3))
        # Normalise the vertical impulse in reference texels. A downward
        # displacement followed by deceleration compresses the silhouette.
        acc = self._height(action,i-1)-2*self._height(action,i)+self._height(action,i+1)
        mix = cfg["acceleration_mix"]
        strain = (1-mix)*stretch + mix*max(-1,min(1,acc/32))
        sy = min(1.25,max(.8,1+cfg["squash_intensity"]*strain-shock))
        shear = cfg["shear"]*skew
        if self.rig.view!="side":
            shear *= -.35 if self.rig.view=="back" else .35
        moving = action in ("walk","run")
        origin = f.point("body",self.rig.parts["body"].pivot) if moving else (CX,FLOOR)
        warp = about(origin,1/sqrt(sy),sy,shear)
        parts = self.rig.parts
        # Take world-space snapshots before modifying a parent. Skin, wrist,
        # grip and rigid tool share one map; plant constraints are restored last.
        held = "grip" in parts and f.visible.get("grip",False)
        pinned = {n:f.matrix(n) for n in parts if n.endswith(("_foot","_hoof")) or n.startswith(("paw","foot_"))}
        rigid = {"near_arm","far_arm","slot_tool","grip","brace","slot_sweep"} if held else set()
        group = {n:f.matrix(n) for n in rigid if n in parts}
        if not group:
            roots = set(self.family["depth"]) & parts.keys()
            for n in roots:
                p = parts[n].parent
                while p and p not in roots:
                    p = parts[p].parent
                if not p:
                    group[n] = f.matrix(n)
        for name,p in parts.items():
            if p.parent is None:
                f.place(name,compose(warp,f.matrix(name)))
        lock = 0.
        if cfg["lock_frames"]:
            lock = smooth(1-max(-dt,dt-cfg["lock_frames"],0)/3)
        amount = depth*(1-lock)
        if held:
            arm = self.rig.parts["near_arm"]
            pivot = f.point("near_arm",arm.pivot)
            root_warp = tuple(v+lock*(e-v) for v,e in zip(warp,(1,0,0,1,0,0)))
            matrix = compose(project(pivot,amount,cfg["3d_depth_scale"],cfg["depth_yaw"]),root_warp)
        for name,original in group.items():
            if not held:
                pivot = f.point(name,parts[name].pivot)
                matrix = compose(project(pivot,amount,cfg["3d_depth_scale"],cfg["depth_yaw"]),warp)
            f.place(name,compose(matrix,original))
            f.z[name] = f.z.get(name,parts[name].z)+amount*cfg["z_bias"]
        if "impact" in f.markers:
            f.markers["impact"] = transform(matrix if held else warp,f.markers["impact"])
        for name,m in pinned.items():
            f.place(name,m)
        if self.rig.species=="pigman":
            from .biped_gait import reseat
            reseat(f)
        for name,weight in self.family["follow"].items():
            if name in parts:
                delayed = (i-cfg["overlap_delay_frames"]*abs(weight))*cfg["cycles"]/f.count
                value = curve(delayed)[3]*cfg["overlap_degrees"]+shock*70
                f.offset(name,angle=value*weight)
        f.phase = i/f.count
        return f
