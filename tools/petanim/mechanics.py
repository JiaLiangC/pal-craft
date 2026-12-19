"""Offline pose controls. x right, y down, z toward the side camera."""
from bisect import bisect_right
from math import sqrt


def add(a,b):
    return tuple(x+y for x,y in zip(a,b))


def sub(a,b):
    return tuple(x-y for x,y in zip(a,b))


def mul(a,scale):
    return tuple(x*scale for x in a)


def dot(a,b):
    return sum(x*y for x,y in zip(a,b))


def length(v):
    return sqrt(dot(v,v))


def unit(v):
    norm = length(v)
    if norm < 1e-6:
        raise ValueError("degenerate pole or aim")
    return mul(v,1/norm)


class Path:
    """Periodic, shape-preserving cubic Hermite controls with nonuniform knots.

    Tangents use weighted harmonic means of adjacent slopes. At an extremum
    a zero tangent prevents the wrist from overshooting a locked contact.
    """
    def __init__(self, *keys, period=30):
        self.period = period
        self.times = [row[0] for row in keys]
        self.data = [row[1:] for row in keys]
        if (len(keys) < 2 or self.times[0] != 0 or self.times[-1] >= period
                or any(x >= y for x,y in zip(self.times,self.times[1:]))
                or len({len(row) for row in keys}) > 1):
            raise ValueError("inconsistent cyclic path")
        self.times.append(period)
        self.data.append(self.data[0])
        widths = [y-x for x,y in zip(self.times,self.times[1:])]
        slopes = [mul(sub(y,x),1/w) for x,y,w in zip(self.data,self.data[1:],widths)]
        self.vel = []
        for i,h in enumerate(widths):
            before = widths[i-1]
            a,b = before+2*h, 2*before+h
            self.vel.append(tuple((a+b)/(a/u+b/v) if u*v>0 else 0.
                                  for u,v in zip(slopes[i-1],slopes[i])))
        self.vel.append(self.vel[0])

    def __call__(self, t):
        t %= self.period
        i = bisect_right(self.times,t)-1
        width = self.times[i+1]-self.times[i]
        u = (t-self.times[i])/width
        blend = u*u*(3-2*u)
        return tuple(x + (y-x)*blend + width*u*(1-u)*(a*(1-u)-b*u)
                     for x,y,a,b in zip(self.data[i],self.data[i+1],self.vel[i],self.vel[i+1]))


def elbow(a,b,guide,upper,lower):
    """Intersect the two reach spheres. Pole position disambiguates the elbow.

    The solution lives in 3D, so a foreshortened arm can pass the shoulder in
    projection without changing bend direction. An unreachable key is an author
    error, not permission to stretch the arm or detach the hand from the prop.
    """
    v = sub(b,a)
    span = length(v)
    if not abs(upper-lower) < span < upper+lower:
        raise ValueError(f"hand outside reach ({span:.1f}; {upper}/{lower})")
    aim = unit(v)
    axis = (span*span+upper*upper-lower*lower)/(2*span)
    pole = sub(guide,a)
    perp = unit(sub(pole,mul(aim,dot(pole,aim))))
    return add(add(a,mul(aim,axis)),mul(perp,sqrt(max(0,upper*upper-axis*axis))))


def view(point, facing):
    x,y,z = point
    if facing == "side":
        return x,y
    sign = 1 if facing == "front" else -1
    return 200+sign*z, y-sign*(x-200)*.18
