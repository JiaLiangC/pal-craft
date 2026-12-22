"""Raster and measure the actual layers of a published frame."""
from dataclasses import dataclass
from math import ceil, floor, isfinite

from PIL import Image, ImageChops

from .catalog import FAMILY
from .core import inverse, transform
from .metrics import moment, source_key


# Keep absolute origins, even when a tool extends beyond the reference canvas.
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


class Snapshot:
    """One frame. Cache only invariant source properties across a single view."""
    def __init__(self,bank,frame,elements,cache=None):
        self.bank,self.frame = bank,frame
        self.action,self.i,self.family = frame.action,frame.frame,FAMILY[bank.species]
        self.cache = {} if cache is None else cache
        self.mats,self.masks,self.events = {},{},[]
        self.checks = {}
        alphas = self.cache.setdefault("source_alpha",{})
        moments = self.cache.setdefault("ink_centroid",{})
        mass = sx = sy = 0.
        for part,m in elements:
            name = part.name
            if part.layer.startswith("slot_") and part.layer != "slot_tool":
                continue
            key = source_key(part)
            if key not in alphas:
                alphas[key] = part.image.getchannel("A")
                if key not in moments:
                    moments[key] = moment(part, allow_empty=True)
            area,centre = moments[key]
            if not area:
                continue
            if (not all(map(isfinite, m)) or abs(m[0]*m[3]-m[1]*m[2]) < 1e-9):
                continue  # Reported as an invalid matrix by the metrics collector.
            self.mats[name] = m
            self.masks[name] = raster(alphas[key],m)
            if name=="slot_tool":
                continue
            weight = area*abs(m[0]*m[3]-m[1]*m[2])
            x,y = transform(m,centre)
            mass += weight
            sx += x*weight
            sy += y*weight
        self.com = (sx/mass, sy/mass) if mass else None

    def flag(self,kind,a,b,value,limit,loss,detail="",*,severity="error",**evidence):
        if severity not in ("error","warning") or not isfinite(loss) or loss<0:
            raise ValueError(f"bad finding: {kind}/{severity}/{loss}")
        event = dict(species=self.bank.species,key=self.bank.key,view=self.bank.view,action=self.action,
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

def required_parts(s):
    ink = s.masks.get("body")
    present = bool(ink and ink.area)
    if not present:
        s.flag("missing_part", "body", "", 0, 1, 1, "required visible ink is missing")
    s.checks["required_parts"] = int(present)
    s.checks["expected_parts"] = 1


def overlaps(s):
    if "head" not in s.masks:
        return
    head = s.masks["head"]
    order = list(s.mats)
    for name, limit in DANGER.items():
        if name not in s.masks:
            continue
        limb = s.masks[name]
        behind = order.index(name)>order.index("head")
        if behind and (s.bank.view=="back" or name.startswith("far_")):
            continue
        s.checks["pairs"] = s.checks.get("pairs",0)+1
        mask = intersection(limb,head)
        if not mask:
            continue
        ratio = mask.area/min(limb.area,head.area)
        excess = ratio/limit
        if excess>1:
            s.flag("overlap",name,"head",ratio,limit,excess-1,
                   "head intersection",
                   severity="warning" if behind else "error",
                   overlap_ratio=ratio,area=mask.area,behind=behind)
