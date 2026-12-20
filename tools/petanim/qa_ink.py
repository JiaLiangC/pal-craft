"""Bind-image inertia and projected bone-to-ink alignment for the motion audit."""
from dataclasses import dataclass
from math import atan2, cos, degrees, hypot, sin, sqrt

from PIL import Image, ImageChops, ImageFilter


@dataclass(frozen=True)
class Moments:
    area: float
    x: float
    y: float
    xx: float
    xy: float
    yy: float

    def project(self, matrix):
        """Transform the centroid and covariance (A C A^T), including shear."""
        a, b, c, d, tx, ty = matrix
        return Moments(
            self.area * abs(a*d-b*c), a*self.x+c*self.y+tx, b*self.x+d*self.y+ty,
            a*a*self.xx + 2*a*c*self.xy + c*c*self.yy,
            a*b*self.xx + (a*d+b*c)*self.xy + c*d*self.yy,
            b*b*self.xx + 2*b*d*self.xy + d*d*self.yy)

    def axes(self):
        """Principal direction and diameters of a uniform equal-inertia ellipse."""
        delta = hypot(self.xx-self.yy, 2*self.xy)
        trace = self.xx+self.yy
        return (.5*atan2(2*self.xy, self.xx-self.yy),
                4*sqrt(max(0., (trace+delta)*.5)), 4*sqrt(max(0., (trace-delta)*.5)))


def moments(image):
    """Integrate each alpha texel as a unit square about the sprite centre."""
    alpha = image.getchannel("A")
    pixels = alpha.tobytes()
    w, h = alpha.size
    mass = sx = sy = sxx = syy = sxy = 0
    for y in range(h):
        row = pixels[y*w:(y+1)*w]
        total = sum(row)
        if not total:
            continue
        mx = mxx = 0
        for x, weight in enumerate(row):
            mx += weight*x
            mxx += weight*x*x
        mass += total
        sx += mx
        sy += total*y
        sxx += mxx
        sxy += mx*y
        syy += total*y*y
    if not mass:
        return None
    x, y = sx/mass, sy/mass
    return Moments(mass/255, x+.5-w/2, y+.5-h/2,
                   sxx/mass-x*x+1/12, sxy/mass-x*y, syy/mass-y*y+1/12)


def _links(parts):
    """Only explicit anatomical chains. Strip corners and tool pivots are not joints."""
    for side, hand in (("near", "grip"), ("far", "brace")):
        yield side+"_arm", side+"_wrist", "arm"
        yield side+"_wrist", side+"_fingers" if side+"_fingers" in parts else hand, "arm"
        yield side+"_thigh", side+"_leg", "leg"
        yield side+"_leg", side+"_ankle" if side+"_ankle" in parts else side+"_foot", "leg"
        yield side+"_ankle", side+"_foot", "leg"
    for name in parts:
        if name.endswith("_upper"):
            yield name, name[:-6]+"_shin", "leg"
        elif name.endswith("_arm") and name.startswith(("fore_", "hind_")):
            yield name, name[:-4]+"_shin", "leg"
        elif name.endswith("_shin"):
            stem = name[:-5]
            yield name, stem+("_hoof" if stem+"_hoof" in parts else "_paw"), "leg"
        elif name.startswith("thigh"):
            end = "hock" if name == "thigh" and "hock" in parts else "shin"+name[5:]
            yield name, end, "leg"
        elif name.startswith("shin"):
            suffix = name[4:]
            yield name, ("paw" if "paw"+suffix in parts else "foot")+suffix, "leg"
        elif name.startswith("leg_"):
            suffix = name[4:]
            yield name, ("shin_" if "shin_"+suffix in parts else "foot_")+suffix, "leg"
        elif name.startswith("arm_"):
            yield name, "tip_"+name[4:], "arm"
        elif name.startswith("ankle_"):
            yield name, "foot_"+name[6:], "leg"
        elif name in ("fore_arm", "far_arm") and name[:-4] in parts:
            yield name, name[:-4], "arm"
        elif name in ("hock", "far_hock"):
            yield name, name[:-4]+"foot", "leg"


def _measure(ink, start, end):
    x, y = start
    dx, dy = end[0]-x, end[1]-y
    span = hypot(dx, dy)
    if span < 1e-6:
        return None
    ux, uy = dx/span, dy/span
    angle, major, minor = ink.axes()
    theta = angle-atan2(dy, dx)
    difference = degrees(atan2(abs(sin(theta)), abs(cos(theta))))
    along = min(span, max(0, (ink.x-x)*ux + (ink.y-y)*uy))
    distance = hypot(ink.x-x-ux*along, ink.y-y-uy*along)
    width = 4*sqrt(max(0., uy*uy*ink.xx - 2*ux*uy*ink.xy + ux*ux*ink.yy))
    return dict(span=span, major=major, minor=minor, aspect=minor/max(major, 1e-6),
                axis_deg=degrees(angle), off_axis_deg=difference, distance=distance,
                width=width, centroid=(ink.x, ink.y), bone=(start, end))


def _bind(s):
    parts = s.rig.parts
    links = [(a, b, kind) for a, b, kind in _links(parts) if a in parts and b in parts]
    needed = {a for a, _, _ in links}
    if s.family == "biped":
        needed.update(name for name in ("head", "body") if name in parts)
    images = {name: moments(parts[name].image) for name in needed}
    patch = None
    if s.rig.view == "side" and images.get("body") and images.get("head"):
        image = parts["body"].image
        # Erode the dominant paint colour: repeated fine hatching or a dark
        # outline is not a blank patch. Test exposure after drawing the limbs.
        colors = image.getcolors(image.width*image.height)
        count, color = max(((n, c) for n, c in colors if c[3] >= 240), default=(0, None))
        if count > .28*images["body"].area:
            flat = Image.new("L", image.size)
            flat.putdata([255 if p == color else 0 for p in image.getdata()])
            patch = flat.filter(ImageFilter.MinFilter(5))
    return links, images, patch


def check(s):
    if "qa_ink" not in s.cache:
        s.cache["qa_ink"] = _bind(s)
    links, images, patch = s.cache["qa_ink"]
    chest = None
    if images.get("body") and "body" in s.mats and s.rig.view == "side":
        torso = images["body"].project(s.mats["body"])
        _, height, width = torso.axes()
        chest = max(width, .67*height)
        if patch is not None and "head" in s.mats:
            _back(s, torso, images["head"].project(s.mats["head"]), patch)
    for a, b, kind in links:
        if a not in s.mats or b not in s.mats or not images[a]:
            continue
        info = _measure(images[a].project(s.mats[a]), s.pivot(a), s.pivot(b))
        if not info or info["span"] < 16 or info["major"] < 12:
            continue
        _check_segment(s, a, b, kind, info)
        if chest:
            _proportions(s, a, b, kind, info, chest)


def _back(s, torso, head, patch):
    """Broad blank torso visible around the head, not a hidden repair under it."""
    from .qa_geometry import raster

    width, skull = torso.axes()[2], head.axes()[1]
    if width < 1.12*skull or not s.masks["body"].area:
        return
    flat = raster(patch, s.mats["body"])
    visible = flat.mask
    # Snapshot follows the native front-to-back draw order.
    for name, mask in s.masks.items():
        if name == "body":
            break
        visible = ImageChops.subtract(visible, mask.crop(flat.box))
    area = visible.histogram()[255]
    fraction = area/s.masks["body"].area
    if fraction > .07:
        s.flag("ink_back_patch", "body", "head", fraction, .07, fraction/.07-1,
               "broad exposed flat-colour torso", severity="warning",
               exposed_area=area, torso_width=width, skull_length=skull)


def _proportions(s, a, b, kind, info, chest):
    """Aesthetic estimates for upright characters, not universal limb anatomy."""
    if chest < 24:
        return
    thickness = info["minor"]/chest
    if kind == "arm" and thickness > .36 and info["minor"] > .95*info["span"]:
        s.flag("ink_thick_arm", a, b, thickness, .36, thickness/.36-1,
               "arm wider than a third of the torso", severity="warning", torso_width=chest, **info)
    if (kind == "leg" and a.endswith("_leg") and thickness < .16
            and info["aspect"] < .5 and info["span"] > .21*chest):
        s.flag("ink_thin_leg", a, b, thickness, .16, 1-thickness/.16,
               "narrow shin relative to torso", severity="warning", torso_width=chest, **info)


def _check_segment(s, a, b, kind, info):
    span, minor, major = info["span"], info["minor"], info["major"]
    if span < .58*major or minor > .85*span:
        return
    offset = info["distance"]/span
    severity = "error" if s.rig.view == "side" else "warning"
    if offset > .48:
        s.flag("ink_offset", a, b, offset, .48, offset/.48-1,
               "alpha centroid outside the bone corridor", severity=severity, **info)
    delta = info["off_axis_deg"]
    if info["aspect"] < .52 and delta > 48:
        s.flag("ink_axis", a, b, delta, 48, delta/48-1,
               "elongated ink across bone", severity=severity, **info)
