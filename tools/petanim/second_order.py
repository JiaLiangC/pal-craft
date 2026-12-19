"""Analytic, zero-order-hold secondary motion. Keep in sync with second_order.js."""
from math import cos, exp, expm1, fmod, isfinite, sin, sqrt, tau


def _transition(h, z):
    """exp(h * [[0, 1], [-1, -2z]]); h is time in radians."""
    if z > 1:
        k = sqrt((z-1)*(z+1))
        slow = exp(-h/(z+k))
        fast = exp(-h*(z+k))
        c = (slow+fast)/2
        s = -slow*expm1(-2*k*h)/(2*k)
    else:
        decay = exp(-z*h)
        k = sqrt((1-z)*(1+z))
        c = decay*cos(k*h)
        s = decay*(sin(k*h)/k if k else h)
    return c+z*s, s, c-z*s


def _finite(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool) and isfinite(x)


def filter_track(values, fps, f, z, r, *, loop=True, angles=False):
    """Sample *after* each hold. Angles are unwrapped degrees, not wrapped outputs.

    Nonloops start at rest on the first value. Loops solve for periodic tracking
    error rather than absolute position, so even a full turn can repeat smoothly.
    """
    for name, x, lo, hi in (("fps", fps, 1, 240), ("f", f, .25, 12),
                            ("z", z, .05, 3), ("r", r, -3, 3)):
        if not _finite(x) or not lo <= x <= hi:
            raise ValueError(f"{name} must be finite in [{lo}, {hi}]")
    samples = list(values)
    if not samples or not all(map(_finite, samples)):
        raise ValueError("expected a nonempty track of finite numbers")
    h = tau*f/fps
    a, b, d = _transition(h, z)
    impulse = r*z
    steps = []
    last = samples[-1] if loop else samples[0]
    for value in samples:
        delta = value-last
        if angles:
            delta = fmod(delta, 360)
            if delta > 180:
                delta -= 360
            elif delta < -180:
                delta += 360
        steps.append(delta)
        last = value

    # State = (y - x, y' / omega). An input jump contributes (-dx, r*z*dx)
    # before the homogeneous propagation over one held sample.
    def advance(error, speed, delta):
        error -= delta
        speed += impulse*delta
        return a*error+b*speed, d*speed-b*error

    error = speed = 0.
    if loop:
        for delta in steps:
            error, speed = advance(error, speed, delta)
        # The one-period affine map is p -> M p + q. Solve (I-M)p = q.
        u, v, w = _transition(h*len(samples), z)
        det = (1-u)*(1-w)+v*v
        error, speed = (((1-w)*error+v*speed)/det, ((1-u)*speed-v*error)/det)

    out = []
    target = float(samples[0])
    for i, delta in enumerate(steps):
        if i:
            target = target+delta if angles else samples[i]
        error, speed = advance(error, speed, delta)
        value = target+error
        if not isfinite(value):
            raise ValueError("nonfinite second-order response")
        out.append(value)
    return out
