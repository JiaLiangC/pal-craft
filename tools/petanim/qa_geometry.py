"""Tier 1: inspect real bind-space ink after the final pose solver, before quantisation."""
from dataclasses import dataclass
from functools import lru_cache
from math import ceil, floor, hypot, isfinite

from PIL import Image, ImageChops, ImageDraw

from .catalog import FAMILY
from .core import inverse, transform
from .metrics import moment


# The same alpha boundary as the authoring hull. Keep absolute origins, even
# for a raised blade above or outside the 400-square reference canvas.
ALPHA = 64
_BINARY = [0]*ALPHA + [255]*(256-ALPHA)


@dataclass(frozen=True)
class Ink:
    x: int
    y: int
    mask: Image.Image
    area: int

    @property
    def box(self):
        return self.x, self.y, self.x+self.mask.width, self.y+self.mask.height

    def crop(self, box):
        x0,y0,x1,y1 = box
        return self.mask.crop((x0-self.x,y0-self.y,x1-self.x,y1-self.y))


def raster(alpha, matrix):
    """Inverse-sample centres onto a common pixel grid, with no screen clipping."""
    w,h = alpha.size
    a,b,c,d,x,y = matrix
    dx,dy = (abs(a)*w+abs(c)*h)/2, (abs(b)*w+abs(d)*h)/2
    left,top = floor(x-dx),floor(y-dy)
    size = ceil(x+dx)-left,ceil(y+dy)-top
    if min(size)<=0 or max(size)>4096:
        raise ValueError(f"out of range ink footprint: {size}")
    u,v,k,l,tx,ty = inverse(matrix)
    coeff = (u,k,tx+u*left+k*top+w/2,v,l,ty+v*left+l*top+h/2)
    m = alpha.transform(size,Image.Transform.AFFINE,coeff,Image.Resampling.BILINEAR).point(_BINARY)
    bounds = m.getbbox()
    if bounds is None:
        return Ink(left,top,Image.new("L",(1,1)),0)
    m = m.crop(bounds)
    return Ink(left+bounds[0],top+bounds[1],m,m.histogram()[255])


def intersection(first,second):
    """For binary masks min(A,B) equals A AND B. Ignore empty rectangle corners."""
    x0,y0 = max(first.x,second.x),max(first.y,second.y)
    x1,y1 = min(first.box[2],second.box[2]),min(first.box[3],second.box[3])
    if x1<=x0 or y1<=y0:
        return None
    box = x0,y0,x1,y1
    mask = ImageChops.darker(first.crop(box),second.crop(box))
    area = mask.histogram()[255]
    return Ink(x0,y0,mask,area) if area else None


@lru_cache(maxsize=24)
def disc(radius):
    diameter = 2*radius+1
    mask = Image.new("L",(diameter,diameter))
    ImageDraw.Draw(mask).ellipse((0,0,2*radius,2*radius),fill=255)
    return mask,mask.histogram()[255]


def coverage(a,b,point,radius):
    kernel,count = disc(radius)
    x,y = round(point[0]),round(point[1])
    box = (x-radius,y-radius,x+radius+1,y+radius+1)
    shared = ImageChops.darker(a.crop(box),b.crop(box))
    return ImageChops.darker(kernel,shared).histogram()[255]/count


class Snapshot:
    """One frame. Cache only invariant source properties across a single view."""
    def __init__(self,rig,frame,elements,cache=None):
        self.rig,self.frame = rig,frame
        self.action,self.i,self.family = frame.action,frame.frame,FAMILY[rig.species]
        self.cache = {} if cache is None else cache
        self.mats,self.masks,self.events = {},{},[]
        self.support = None
        self.checks = {}
        alphas = self.cache.setdefault("source_alpha",{})
        moments = self.cache.setdefault("ink_centroid",{})
        mass = sx = sy = 0.
        for part,m in elements:
            name = part.name
            if name not in rig.parts or (part.layer.startswith("slot_") and name!="slot_tool"):
                continue
            if name not in alphas:
                alphas[name] = part.image.getchannel("A")
                moments[name] = moment(part)
            self.mats[name] = m
            self.masks[name] = raster(alphas[name],m)
            if name=="slot_tool":
                continue
            area,centre = moments[name]
            weight = area*abs(m[0]*m[3]-m[1]*m[2])
            x,y = transform(m,centre)
            mass += weight
            sx += x*weight
            sy += y*weight
        if not mass:
            raise ValueError(f"{rig.key}: empty pose")
        self.com = sx/mass,sy/mass

    def point(self,name,xy):
        x,y = self.rig.parts[name].center
        return transform(self.mats[name],(xy[0]-x,xy[1]-y))

    def pivot(self,name):
        return self.point(name,self.rig.parts[name].pivot)

    def flag(self,kind,a,b,value,limit,loss,detail="",*,severity="error",**evidence):
        if severity not in ("error","warning") or not isfinite(loss) or loss<0:
            raise ValueError(f"bad finding: {kind}/{severity}/{loss}")
        event = dict(species=self.rig.species,key=self.rig.key,view=self.rig.view,action=self.action,
                     frame=self.i,kind=kind,part_a=a,part_b=b,severity=severity,value=value,limit=limit,
                     loss=round(loss,6),detail=detail)
        if evidence:
            event["evidence"] = evidence
        self.events.append(event)
        return event


# Fraction of the smaller silhouette. Far-side components may legitimately
# disappear behind the head; only penalise what is actually drawn in front.
DANGER = {"slot_tool":.075, "near_arm":.32, "near_wrist":.20, "near_fingers":.22,
          "grip":.23, "brace":.23, "far_arm":.32, "far_wrist":.20, "far_fingers":.22}

_CARRY = {"idle", "frozen", "attack", "walk", "run", "hit"}
_BIPED = tuple(f"{side}_{part}" for side in ("near","far")
               for part in ("arm","wrist","leg","foot"))


def required_parts(s):
    """Missing geometry is not a passing intersection test. Only require
    anatomical invariants, never optional layers, alternative cuts or FX."""
    names = ["body"]
    if s.family == "biped":
        names.extend(("head", *_BIPED))
    elif "head" in s.rig.parts and s.rig.parts["head"].visible:
        names.append("head")
    if s.rig.species == "pigman" and (s.action == "chop" or
            s.rig.key in ("pet_pigman_foreman", "pet_pigman_shiny") and s.action in _CARRY):
        names.extend(("slot_tool", "grip", "brace"))
    measured = 0
    for name in names:
        ink = s.masks.get(name)
        if ink is None or not ink.area:
            s.flag("missing_part", name, "", 0, 1, 1, "required visible ink is missing")
        else:
            measured += 1
    s.checks["required_parts"] = measured
    s.checks["expected_parts"] = len(names)


def overlaps(s):
    if "head" not in s.masks:
        return
    head = s.masks["head"]
    order = list(s.mats)
    eye = s.rig.parts.get("lids")
    eye_point = s.point("head",eye.center) if eye and s.rig.view=="side" else None
    for name, limit in DANGER.items():
        if name not in s.masks:
            continue
        limb = s.masks[name]
        behind = order.index(name)>order.index("head")
        if behind and (s.rig.view=="back" or name.startswith("far_")):
            continue
        s.checks["pairs"] = s.checks.get("pairs",0)+1
        mask = intersection(limb,head)
        if not mask:
            continue
        ratio = mask.area/min(limb.area,head.area)
        eye_ratio = coverage(limb,head,eye_point,8) if eye_point and not behind else 0.
        excess = max(ratio/limit,eye_ratio/.2)
        if excess>1:
            s.flag("overlap",name,"head",ratio,limit,excess-1,
                   "eye occlusion" if eye_ratio>.2 else "head intersection",
                   severity="warning" if behind else "error",
                   overlap_ratio=ratio,area=mask.area,eye_ratio=eye_ratio,behind=behind)


def connections(s):
    """Anatomical sockets are not necessarily FK parents: planted feet and
    forearm grips can be independent world-space chains."""
    parts = s.masks
    if s.family == "biped":
        yield "head","body","head"
        for side in ("near","far"):
            def n(key):
                return side+"_"+key
            yield n("arm"),"body",n("arm")
            yield n("wrist"),n("arm"),n("wrist")
            yield n("fingers"),n("wrist"),n("fingers")
            trunk = "belt" if "belt" in parts else "body"
            if n("thigh") in parts:
                yield n("thigh"),trunk,n("thigh")
                yield n("leg"),n("thigh"),n("leg")
            else:
                yield n("leg"),trunk,n("leg")
            shin = n("ankle") if n("ankle") in parts else n("leg")
            yield n("ankle"),n("leg"),n("ankle")
            yield n("foot"),shin,n("foot")
            glove = "grip" if side=="near" else "brace"
            yield glove,n("wrist"),glove
            yield glove,"slot_tool",glove
        return
    for child in parts:
        p = s.rig.parts[child]
        if child.startswith("root_") and "bark_"+child[-1] in parts:
            bark = "bark_"+child[-1]
            yield child,bark,child
            yield bark,"body",bark
            continue
        if s.rig.species=="rabbit" and child in ("foot","far_foot"):
            hock = child.replace("foot","hock")
            yield child,hock,child
            yield hock,p.parent,hock
            continue
        # Semantic leaves and shared mesh seams have no physical socket.
        if p.parent and child.startswith(("head","claw","wing","upper","arm","root_",
                                          "leg","thigh","shin","paw","toes","foot","jaw")):
            if "_tip" not in child and "_strip" not in child:
                yield child,p.parent,child
    if s.family=="herd":
        for i in range(4):
            n = f"leg_{i}_"
            yield n+"hoof",n+"shin",n+"hoof"
            yield n+"shin",n+"upper",n+"shin"
    if s.family=="canine":
        for n in ("fore_l_","fore_r_","hind_l_","hind_r_"):
            yield n+"paw",n+"shin",n+"paw"
            yield n+"shin",n+"arm",n+"shin"
    if s.rig.species=="tallbird":
        for n in ("","_far"):
            yield "foot"+n,"shin"+n,"foot"+n


def sockets(s):
    for child,parent,key in connections(s):
        if child not in s.masks or parent not in s.masks:
            continue
        a,b = s.masks[child],s.masks[parent]
        point = s.pivot(key)
        radius = max(6,min(14,round(min(a.mask.size)*.3)))
        ratio = coverage(a,b,point,radius)
        s.checks["sockets"] = s.checks.get("sockets",0)+1
        if ratio<.08:
            area = intersection(a,b)
            detached = area is None or area.area < 4
            s.flag("dislocation" if detached else "socket",child,parent,ratio,.08,
                   (1-ratio/.08)*(2 if detached else 1),"missing joint ink",
                   severity="error" if detached else "warning",
                   anchor=point,radius=radius,coverage=ratio,overlap_px=area.area if area else 0)
        if (child in ("near_arm","near_wrist","near_leg","far_arm","far_wrist","far_leg")
                and s.action not in ("sleep_pre","sleep_pst","sleep_loop","death") and a.area>0):
            shared = intersection(a,b)
            overlap = shared.area/a.area if shared else 0.
            # A foreshortened shoulder can legitimately cross the chest.
            # Require the distal hinge itself to be collapsed into the socket.
            tip = child.split("_")[0] + ("_wrist" if child.endswith("_arm") else "_foot")
            crushed = tip in s.mats and hypot(*(u-v for u,v in zip(s.pivot(tip),point))) < radius*1.8
            if overlap>.92 and parent!="belt" and crushed and not child.endswith("_wrist"):
                s.flag("collapse",child,parent,overlap,.92,(overlap-.92)/.08,
                       "limb swallowed by parent",severity="warning",anchor=point,radius=radius)
