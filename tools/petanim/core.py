"""Offline 2D cutout rig: bind-space FK, planar two-bone IK and foot curves.

A joint and every sprite are authored in the same reference canvas. Only the
final 2x3 matrices are needed at runtime, no solver or per-limb Lua entities.
"""
from dataclasses import dataclass
from math import acos, atan2, cos, degrees, hypot, isfinite, radians, sin, pi

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

SIZE, CX, FLOOR = 400, 200, 380
ID = (1., 0., 0., 1., 0., 0.)


def canvas():
    return Image.new("RGBA", (SIZE, SIZE))


def reference(image):
    tile = image.crop(image.getchannel("A").getbbox())
    body = ImageOps.contain(tile, (360, 360), Image.Resampling.LANCZOS)
    im = canvas()
    im.paste(body, ((SIZE - body.width)//2, FLOOR - body.height))
    return im


def cut(im, points, feather=0, *, invert=False):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).polygon(points, 255)
    if feather:
        mask = mask.filter(ImageFilter.GaussianBlur(feather))
    dst = im.copy()
    if invert:
        mask = ImageOps.invert(mask)
    dst.putalpha(ImageChops.multiply(mask, im.getchannel("A")))
    return dst


def erase(im, points, feather=0):
    return cut(im, points, feather, invert=True)


def island(im, seed):
    """Keep the connected ink around a known contact, including its soft fringe."""
    mask = im.getchannel("A").point(lambda a: 255 if a >= 40 else 0)
    if mask.getpixel(seed) == 0:
        raise ValueError(f"missing artwork at {seed}")
    ImageDraw.floodfill(mask,seed,128)
    mask = mask.point(lambda a: 255 if a == 128 else 0).filter(ImageFilter.MaxFilter(5))
    result = im.copy()
    result.putalpha(ImageChops.multiply(mask,im.getchannel("A")))
    return result


def ink(im, width=2, color="#261810"):
    if not width:
        return im.copy()
    result = Image.new("RGBA", im.size, color)
    result.putalpha(im.getchannel("A").filter(ImageFilter.MaxFilter(int(width)*2+1)))
    result.alpha_composite(im)
    return result


def smooth(t):
    t = max(0., min(1., t))
    return t*t*(3 - 2*t)


def pulse(t, start, peak, end):
    if not start <= t <= end:
        return 0.
    if t == peak:
        return 1.
    return smooth((t-start)/(peak-start) if t < peak else (end-t)/(end-peak))


def stride(t, span, lift, stance=.56):
    """Constant-speed stance followed by a smooth, raised return stroke."""
    if not 0 < stance < 1:
        raise ValueError("stance must lie between 0 and 1")
    t %= 1
    if t <= stance:
        return (t / stance - .5) * span, 0.
    u = (t - stance) / (1 - stance)
    return (.5 - smooth(u))*span, -lift * sin(pi*u)**2


def compose(parent, local):
    a,b,c,d,x,y = parent
    u,v,w,k,tx,ty = local
    return (a*u+c*v, b*u+d*v, a*w+c*k, b*w+d*k, a*tx+c*ty+x, b*tx+d*ty+y)


def transform(m, xy):
    a,b,c,d,x,y = m
    u,v = xy
    return a*u + c*v + x, b*u + d*v + y


def inverse(m):
    a,b,c,d,x,y = m
    det = a*d-b*c
    if abs(det) < 1e-9:
        raise ValueError("singular joint transform")
    return d/det, -b/det, -c/det, a/det, (c*y-d*x)/det, (b*x-a*y)/det


def joint(pivot, dx, dy, angle, sx, sy):
    x,y = pivot
    u,v = cos(radians(angle)),sin(radians(angle))
    a,b,c,d = u*sx,v*sx,-v*sy,u*sy
    return a,b,c,d,x + dx - a*x - c*y,y + dy - b*x - d*y


@dataclass
class Part:
    name: str
    image: Image.Image
    center: tuple
    pivot: tuple
    parent: str | None
    z: float
    visible: bool
    layer: str
    variant: int = 0


class Rig:
    def __init__(self, species, key, name, image, props, scale, view="side"):
        self.species, self.key, self.name = species, key, name
        self.image, self.props, self.scale, self.view = image, props, scale, view
        self.parts = {}
        self.sockets = {}
        self.actions = {}

    def action(self, name, callback):
        """A family can replace a composed gesture without forking the sampler."""
        if name in self.actions or not callable(callback):
            raise ValueError(f"{self.key}: invalid clip override {name}")
        self.actions[name] = callback

    def socket(self, name, parent, point, width):
        """Optional bind-space attachment overrides, independent of the runtime item."""
        if name in self.sockets or parent not in self.parts or width <= 0:
            raise ValueError(f"{self.key}/{self.view}: invalid socket {name}")
        self.sockets[name] = parent, point, width

    def part(self, name, image, pivot, parent=None, z=0, visible=True, *, x=0, y=0, layer=None):
        if name in self.parts or parent is not None and parent not in self.parts:
            raise ValueError(f"{self.key}/{self.view}: duplicate {name} or unknown parent {parent}")
        if image.mode != "RGBA" or not image.getbbox():
            raise ValueError(f"{self.key}/{self.view}: empty or invalid sprite {name}")
        left,top,right,bottom = image.getchannel("A").getbbox()
        center = (x+(left+right)/2, y+(top+bottom)/2)
        p = Part(name, image.crop((left,top,right,bottom)), center, tuple(pivot),
                 parent, z, visible, layer or name)
        self.parts[name] = p
        return p


class Pose:
    """One skeleton evaluation; no dependence on game clocks, species or clips."""
    def __init__(self, rig):
        self.rig = rig
        self.local = {}
        self.z = {}
        self.visible = {}
        self.markers = {}
        self.ground_lock = False

    def set(self, name, dx=0, dy=0, angle=0, sx=1, sy=1, visible=None, z=None):
        part = self.rig.parts[name]
        if not all(map(isfinite, (dx,dy,angle,sx,sy))) or abs(sx*sy) < 1e-7:
            raise ValueError(f"{self.rig.name}/{name} invalid pose")
        self.local[name] = joint(part.pivot, dx, dy, angle, sx, sy)
        if visible is not None:
            self.visible[name] = visible
        if z is not None:
            self.z[name] = z

    def hide(self, name):
        self.visible[name] = False

    def show(self, name):
        self.visible[name] = True

    def matrix(self, name):
        if name is None:
            return ID
        local = self.local.get(name, ID)
        parent = self.rig.parts[name].parent
        return compose(self.matrix(parent), local) if parent else local

    def point(self, name, xy):
        return transform(self.matrix(name), xy)

    def place(self, name, matrix):
        """Set a model-space transform inside the existing FK hierarchy."""
        a,b,c,d,_,_ = matrix
        if not all(map(isfinite,matrix)) or abs(a*d-b*c) < 1e-7:
            raise ValueError(f"{self.rig.name}/{name} singular model transform")
        parent = self.rig.parts[name].parent
        self.local[name] = compose(inverse(self.matrix(parent)),matrix) if parent else matrix

    def fit(self, name, start, end, at, to, thickness=1):
        """Map an illustrated bone onto two projected points without scaling its girth."""
        u,v = end[0]-start[0],end[1]-start[1]
        x,y = to[0]-at[0],to[1]-at[1]
        norm, length = hypot(u,v),hypot(x,y)
        if min(norm,length)<1e-5:
            raise ValueError(f"degenerate {name} endpoints")
        ax,ay,bx,by = u/norm,v/norm,x/norm,y/norm
        px,py = -thickness*y/length,thickness*x/length
        a,b = bx*ax-px*ay,by*ax-py*ay
        c,d = bx*ay+px*ax,by*ay+py*ax
        self.place(name,(a,b,c,d,at[0]-a*start[0]-c*start[1],at[1]-b*start[0]-d*start[1]))

    def offset(self, name, dx=0, dy=0, angle=0, sx=1, sy=1):
        """Layer an adjustment around the *posed* joint, in parent space."""
        pivot = self.rig.parts[name].pivot
        local = self.local.get(name, ID)
        adjust = joint(transform(local, pivot), dx, dy, angle, sx, sy)
        self.local[name] = compose(adjust, local)

    def blend(self, other, weight, mask=None):
        """Crossfade local translations, shortest-arc rotations and signed scales."""
        if self.rig is not other.rig or not 0 <= weight <= 1:
            raise ValueError("mixing incompatible poses or weight outside [0,1]")
        if not weight:
            return
        for name in self.rig.parts if mask is None else mask:
            if weight >= .5:
                p = self.rig.parts[name]
                self.z[name] = other.z.get(name, p.z)
                self.visible[name] = other.visible.get(name, p.visible)
            first, second = self.local.get(name, ID), other.local.get(name, ID)
            if first == second:
                continue
            if weight == 1:
                self.local[name] = second
                continue
            pivot = self.rig.parts[name].pivot
            x,y = transform(first, pivot)
            u,v = transform(second, pivot)
            a,b,c,d = first[:4]
            e,f,g,h = second[:4]
            sa,sb = hypot(a,b),hypot(e,f)
            ta,tb = (a*d-b*c)/sa,(e*h-f*g)/sb
            start = degrees(atan2(b,a))
            turn = (degrees(atan2(f,e)) - start + 180) % 360 - 180
            # A reflection is a discrete change; never tween through a singular bone.
            sy = ta + weight*(tb-ta) if ta*tb > 0 else (ta if weight < .5 else tb)
            self.set(name, x+weight*(u-x)-pivot[0], y+weight*(v-y)-pivot[1],
                     start+weight*turn, sa+weight*(sb-sa), sy)

    def ik(self, upper, lower, end, target, bend=1):
        """Two link analytic IK in the upper joint's parent space."""
        u, v = self.rig.parts[upper], self.rig.parts[lower]
        if v.parent != upper:
            raise ValueError("two-bone chain must be contiguous")
        x0,y0 = u.pivot
        x1,y1 = v.pivot
        tx,ty = transform(inverse(self.matrix(u.parent)), target)
        a,b = hypot(x1-x0,y1-y0), hypot(end[0]-x1,end[1]-y1)
        if min(a,b) < 1e-5:
            raise ValueError("zero-length IK chain")
        direction = atan2(ty-y0,tx-x0)
        dist = max(1e-5,abs(a-b), min(a+b,hypot(tx-x0,ty-y0)))
        alpha = acos(max(-1.,min(1.,(a*a + dist*dist - b*b)/(2*a*dist))))
        first = direction + (1 if bend >= 0 else -1)*alpha
        qx,qy = dist*cos(direction)-a*cos(first), dist*sin(direction)-a*sin(first)
        first -= atan2(y1-y0,x1-x0)
        second = atan2(qy,qx)-atan2(end[1]-y1,end[0]-x1)-first
        self.set(upper,angle=degrees(first))
        self.set(lower,angle=degrees(second))
        return self.point(lower,end)

    def elements(self):
        # Topological forward pass. Draw order can change independently of parenting.
        model = {None:ID}
        visible = []
        for name,p in self.rig.parts.items():
            model[name] = compose(model[p.parent], self.local.get(name,ID))
            if self.visible.get(name,p.visible):
                a,b,c,d,_,_ = model[name]
                tx,ty = transform(model[name],p.center)
                visible.append((self.z.get(name,p.z),p,(a,b,c,d,tx,ty)))
        visible.sort(key=lambda x:x[0], reverse=True)
        return [(p,m) for _,p,m in visible]


class Frame(Pose):
    """Sample loops without duplicating frame zero; transitions include both endpoints."""
    def __init__(self, rig, action, frame, count):
        super().__init__(rig)
        if not 0 <= frame < count:
            raise ValueError(f"{action}: frame {frame} outside clip of length {count}")
        self.action, self.frame, self.count = action, frame, count
        closed = action in ("hit", "death", "sleep_pre", "sleep_pst")
        self.phase = frame / max(1, count - closed)
        self.sleep = {"sleep_pre": self.phase, "sleep_loop": 1.,
                      "sleep_pst": 1.-self.phase}.get(action, 0.)
