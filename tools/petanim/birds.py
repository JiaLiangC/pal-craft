"""Ground birds: reverse-knee strides for tallbirds and rocking penguin steps."""

from math import cos, hypot, pi, radians, sin, sqrt, tau

from PIL import ImageDraw, ImageOps

from .core import canvas, cut, erase, ink, pulse, smooth
from .dynamics import gait, ring
from .mechanics import Path


def facings(species):
    return 2


def _mix(a, b, t):
    return a + (b-a) * t


def _outline(image, pivot):
    """Vertical ink extrema relative to a pivot, including overturned fins."""
    alpha = image.getchannel("A").point(lambda v: 255 if v >= 64 else 0)
    left, top, right, bottom = alpha.getbbox()
    out = []
    for x in range(left, right):
        col = alpha.crop((x, top, x+1, bottom)).getbbox()
        if col:
            out.append((x+.5-pivot[0], top+col[1]+.5-pivot[1]))
            out.append((x+.5-pivot[0], top+col[3]-.5-pivot[1]))
    return out


def _depth(edge, angle):
    u, v = sin(radians(angle)), cos(radians(angle))
    return max(x*u + y*v for x,y in edge)


def _shift(f, part, dx, dy):
    a, b, c, d, x, y = f.matrix(part)
    f.place(part, (a, b, c, d, x+dx, y+dy))


def _eyelids(r, eye, rx, ry, tilt, paper):
    """Sweep down over the slanted iris, never across its middle as a strip."""
    x, y = eye
    c, s = cos(radians(tilt)), sin(radians(tilt))

    def point(u, v):
        return round(x+c*rx*u-s*ry*v), round(y+s*rx*u+c*ry*v)

    oval = [point(cos(pi*i/24), sin(pi*i/24)) for i in range(48)]
    lash = [point(i/15, .32*(1-(i/15)**2)) for i in range(-15, 16)]
    for key, shape in (("lid", oval), ("lid_half", oval[24:] + lash[::-1])):
        lid = canvas()
        pen = ImageDraw.Draw(lid)
        pen.polygon(shape, paper)
        pen.line(lash[2:-2], "#2b1e1b", 4, joint="curve")
        r.part(key, lid, eye, "head", 5, visible=False)


def _blink(f, amount):
    f.set("lid", visible=amount >= .62)
    f.set("lid_half", visible=.16 < amount < .62)


def _clearance(a, b):
    # Smooth maximum: the change of supporting leg must not kink the hip path.
    return max(a, b) + max(0., 12 - abs(a-b))**2 / 48


# Hip, knee, ankle, neutral foot angle and the traced toes. The satchel
# painting starts in mid-stride, with one foot raised and pointing uphill.
_LEGS = {
    "plain": (
        ((191, 225), (221, 282), (199, 348), 0,
         [(135, 332), (177, 331), (194, 342), (209, 342), (224, 353), (224, 383), (128, 382)]),
        ((231, 225), (262, 281), (259, 355), 0,
         [(224, 348), (249, 344), (268, 345), (307, 344), (308, 383), (224, 382)]),
    ),
    "crown": (
        ((184, 225), (214, 285), (193, 348), 0,
         [(137, 332), (174, 330), (189, 341), (205, 343), (214, 351), (212, 382), (119, 383)]),
        ((221, 225), (247, 285), (243, 355), 0,
         [(214, 348), (234, 346), (253, 346), (290, 345), (291, 383), (212, 383)]),
    ),
    "patrol": (
        ((177, 218), (194, 284), (147, 326), -45,
         [(90, 294), (131, 293), (149, 314), (157, 327), (155, 359), (96, 360)]),
        ((226, 224), (263, 289), (297, 354), 0,
         [(247, 339), (283, 344), (304, 344), (342, 342), (343, 383), (251, 383)]),
    ),
}


def _leg_parts(r, im, form):
    legs = []
    for i, (hip, knee, ankle, neutral, toes) in enumerate(_LEGS[form]):
        suffix, z = ("_far", -7) if not i else ("", -4)
        upper, lower, end = ("thigh"+suffix, "shin"+suffix, "foot"+suffix)
        x, y = knee
        dx, dy = ankle[0]-x, ankle[1]-y
        a, b = hypot(x-hip[0], y-hip[1]), hypot(dx, dy)
        nx, ny = 8*dy/b, -8*dx/b
        shin = cut(im, [(x-nx, y-ny), (x+nx, y+ny),
                        (x+dx+nx, y+dy+ny), (x+dx-nx, y+dy-ny)])
        # The upper shafts are mostly hidden in the still art. Continue the
        # alternating scutes up to the hip so long steps don't uncover holes.
        thigh = canvas()
        pen = ImageDraw.Draw(thigh)
        shade = "#b8854c" if form == "crown" else "#ab937d"
        pen.line([hip, knee], "#261b19", 13)
        pen.line([hip, knee], shade, 8)
        for j in range(4, int(a), 7):
            u, v = _mix(hip[0], x, j/a), _mix(hip[1], y, j/a)
            pen.line([(u-4, v+2), (u+4, v-2)], "#36251e", 2)
        pen.ellipse((x-7, y-7, x+7, y+7), shade, "#261b19", 3)
        toe = cut(im, toes)
        r.part(upper, thigh, hip, "body", z)
        r.part(lower, shin, knee, upper, z+1)
        r.part(end, toe, ankle, z=z+2)
        legs.append((upper, lower, end, hip, ankle, neutral, a+b-4, _outline(toe, ankle)))
    return legs


def _plant(f, legs, x, y, angle, fall):
    # Move the pelvis down just enough to keep the planted ankle reachable.
    # The knee bends towards the tail, never through the other side of centre.
    moving = f.action in ("walk", "run")
    fast = f.action == "run"
    step = gait(f, 1, .19 if fast else .54, 52 if fast else 42) if moving else None
    f.set("body", x, y, angle)
    targets = []
    drop = 0
    for i, (_, _, _, hip, ankle, neutral, reach, edge) in enumerate(legs):
        tx, ty = 183 + 64*i, 375 + 4*i
        curl = neutral
        if moving:
            phase = (step.phase + i*.5) % 1
            dx, dy, roll = step.step(i*.5)
            if phase > step.duty:
                # Keep the matching take-off/landing velocity, but tuck early.
                # The unconstrained return overreaches these short shin bones.
                u = (phase-step.duty)/(1-step.duty)
                coast = u*(1-u)*(1-2*u)**7
                dx = step.travel * (step.duty*(.5-smooth(u)) + (1-step.duty)*coast)
            if fast:
                dy -= 29 * pulse(phase % .5, step.duty, .36, .5)
            tx, ty = hip[0]+5+dx, ty+dy
            curl -= .82 * roll
        elif fall:
            # Tuck both ankles behind the rolling hip so the reverse knee
            # folds above the belly instead of becoming a third support.
            tx += (86 if i else 80) * fall
            ty -= (13 if i else 20) * fall
            curl -= 40 * fall
        ty -= _depth(edge, curl)
        hx, hy = f.point("body", hip)
        drop = _clearance(drop, ty-hy - sqrt(max(0, reach**2 - (tx-hx)**2)))
        targets.append(((tx, ty), curl))
    f.set("body", x, y+drop, angle)
    for leg, (target, curl) in zip(legs, targets):
        upper, lower, end, _, ankle, *_ = leg
        px, py = f.ik(upper, lower, ankle, target, bend=-1)
        f.set(end, px-ankle[0], py-ankle[1], curl)


# One supporting step: pelvis depth, lean, fore/aft shift, then the delayed
# head catch-up and wing lift. The gaze holds while the hips pass the ankle.
_WALK = Path((0, 24, -7, 0, -10, -9), (.16, 29, -10, -3, -4, -4),
             (.42, 16, -6, -1, 7, -10), (.63, 12, -3, 3, 13, -17),
             (.83, 17, -4, 4, -5, -13), period=1)
_RUN = Path((0, 23, -17, 1, -13, -24), (.17, 29, -23, -4, -9, -13),
            (.32, 23, -21, -4, 3, -17), (.49, 10, -17, 1, 12, -29),
            (.7, -7, -12, 6, -4, -42), (.88, 9, -13, 5, -14, -36), period=1)
_SCAN = Path((0, 0, 0, 0, 0), (2, 3, 3, -3, 1), (4, 1, 11, -5, -3),
             (7, -1, 10, -2, -2), (9, 1, -2, 3, -11),
             (11, 4, -11, 8, -6), (13, 2, -10, 7, 1),
             (16, -1, 2, -1, -1), period=18)

# Both contacts use a thirty-exposure clock. Hips lead; the beak darts out
# last, then stays put as the chest compresses. Recovery is a separate arc.
# Keys: time, body x/y/pitch, neck extension/drop/nod, wing spread, jaw.
_PICK = Path(
    (0, 0, 0, 0, 0, 0, 0, 0, 0),
    (3, 4, 7, -3, -1, 2, -5, 2, 0),
    (7, 14, 10, 8, -5, 0, 8, -5, 3),
    (9, 10, 19, 3, -8, -5, 14, -12, 8),
    (12, -19, 48, -25, 1, -3, 2, -28, 18),
    (14, -34, 68, -39, 20, 4, -18, -23, 8),
    (15, -39, 75, -42, 28, 8, -24, -18, 0),
    (17, -42, 79, -44, 25, 6, -21, -8, 0),
    (19, -34, 70, -38, 16, 3, -17, 1, 5),
    (22, -16, 35, -21, 15, -4, 6, -3, 0),
    (26, 1, 8, 2, 3, -3, 3, -7, 0),
    (28, 1, 3, 1, 0, 0, -1, -2, 0))
_STRIKE = Path(
    (0, 0, 0, 0, 0, 0, 0, 0, 0),
    (3, 7, 9, -3, 2, 3, -3, 4, 0),
    (7, 26, 29, 8, -9, 10, 3, -7, 3),
    (10, 16, 32, 5, -13, 6, 13, -31, 15),
    (12, -12, 20, -9, -3, -4, 8, -52, 25),
    (14, -46, 16, -16, 15, -1, 0, -47, 16),
    (15, -51, 17, -17, 27, 4, -1, -38, 0),
    (17, -55, 24, -20, 17, 3, 2, -17, 4),
    (20, -33, 32, -12, 5, 10, -10, -1, 8),
    (24, -5, 15, 0, 5, 1, -7, 4, 0),
    (27, 3, 4, 2, -1, -3, 3, -3, 0))


def _tallbird(r, im):
    form = "plain" if r.key == "pet_tallbird" else "crown"
    if r.key == "pet_evo_tallbird_field_patroller":
        form = "patrol"
    if form == "plain":
        eye, bill = (138, 128, 1), (72, 171)
        head = [(47, 18), (243, 6), (319, 87), (304, 148), (224, 125),
                (201, 113), (164, 156), (134, 164), (76, 182), (54, 177)]
        trunk = [(117, 125), (200, 92), (249, 116), (288, 192), (335, 279),
                 (291, 279), (265, 265), (228, 268), (181, 262), (125, 207)]
        wing = [(206, 171), (220, 152), (249, 140), (289, 196), (338, 277),
                (300, 289), (259, 265), (222, 235), (208, 209)]
    elif form == "patrol":
        eye, bill = (138, 124, .95), (76, 164)
        head = [(60, 36), (186, 4), (296, 34), (302, 160), (246, 132),
                (199, 113), (165, 150), (133, 161), (92, 174), (60, 168)]
        trunk = [(117, 123), (211, 95), (254, 135), (335, 238), (329, 281),
                 (258, 286), (220, 282), (196, 285), (153, 262), (132, 204)]
        wing = [(204, 184), (234, 161), (277, 171), (337, 238), (336, 293),
                (280, 288), (252, 273), (242, 230), (209, 221)]
    else:
        eye, bill = (147, 126, .87), (90, 164)
        head = [(78, 77), (107, 12), (265, 2), (333, 74), (297, 150),
                (235, 127), (200, 119), (171, 145), (142, 157), (89, 174),
                (87, 149), (102, 124), (87, 106)]
        trunk = [(128, 125), (204, 96), (243, 130), (295, 232), (321, 297),
                 (287, 295), (245, 279), (212, 272), (161, 265), (136, 211)]
        wing = [(193, 182), (215, 152), (248, 157), (299, 229), (319, 304),
                (267, 290), (224, 255), (194, 213)]
    mane = cut(im, head)
    bill_edge = _outline(mane, (0, 0))
    feathers = cut(im, wing)
    torso = erase(erase(cut(im, trunk), head), wing)
    chest = canvas()
    shade = "#33283f" if r.key == "pet_tallbird_shiny" else "#2a2222"
    pen = ImageDraw.Draw(chest)
    pen.ellipse((133, 95, 233, 183), shade, "#22171a", 3)
    pen.polygon([(154, 149), (209, 110), (237, 135), (248, 162),
                 (254, 208), (251, 258), (204, 253), (175, 201)], shade)
    for j in range(5):
        x, y = 182+9*j, 108+4*j
        pen.polygon([(x-18, y+19), (x, y-7), (x+19, y-11), (x+9, y+9),
                     (x+3, y+13)], shade, "#251b1a", 2)
        pen.line([(x-11, y+13), (x+14, y-8)], "#66504d", 1)
    for x in range(150, 222, 8):
        pen.line([(x, 127), (x+7, 157), (x+16, 166)], "#594644", 1)
        pen.line([(x+12, 185), (x+18, 213), (x+35, 227)], "#564344", 1)
    chest.alpha_composite(torso)
    r.part("body", chest, (207, 207), z=0)
    r.part("wing", ink(feathers, 1), (227, 191), "body", 1)
    r.part("head", mane, (177, 138), "body", 4)
    x, y = bill
    jaw = canvas()
    ImageDraw.Draw(jaw).polygon([(x+2, y-3), (x+25, y-25), (x+54, y-22),
                                 (x+52, y-7), (x+26, y-9)], "#665050", "#241818", 3)
    r.part("bill", jaw, (x+46, y-13), "head", 3)
    _eyelids(r, eye[:2], 36*eye[2], 21*eye[2], 42, "#dacdbe")
    legs = _leg_parts(r, im, form)

    def pose(f):
        a, t = f.action, f.phase
        p = tau*t
        rest = smooth(f.sleep)
        fall = smooth((t-.08)/.73) if a == "death" else 0
        x = y = pitch = nod = gape = fan = reach = drop = 0
        blink = rest > .73 or fall > .55
        if a in ("walk", "run"):
            fast = a == "run"
            y, pitch, x, hold, fan = (_RUN if fast else _WALK)(t*2)
            reach = (13 if fast else 4) - hold
            nod = (-8 if fast else -2) - pitch + .12*hold
            fan += (6 if fast else 3) * sin(p-.7)
        elif a == "idle":
            y, nod, reach, fan = _SCAN(18*t)
            blink = pulse(t, .63, .72, .81)
        elif a == "cast":
            # Sink into the knees, then snap the beak open and flare the
            # shoulder feathers while the talons remain planted.
            wind = pulse(t, 0, .23, .42)
            thrust = pulse(t, .21, .45, .76)
            call = pulse(t, .3, .51, .8)
            land = pulse(t, .52, .71, .95)
            x, y = 8*wind - 17*thrust, 34*wind - 9*thrust + 11*land
            pitch = -12*wind + 8*thrust
            nod = -14*pulse(t, .06, .28, .43) + 21*call - 10*land
            fan = -79*pulse(t, .12, .44, .89) + 10*ring(24*t, 12, 1, .43)
            gape, reach = 29*pulse(t, .35, .5, .71), 13*call
        elif a == "guard":
            brace = smooth(t/.32) * smooth((1-t)/.32)
            press = pulse(t, .34, .5, .69)
            recoil = pulse(t, .49, .6, .81)
            x = 8 * brace + 13 * recoil
            y = 41 * brace + 9 * press
            pitch = -11 * brace
            nod = -16 * brace - 8 * press + 5 * recoil
            reach = -7*brace + 4*press
            fan = 39*smooth(t/.41)*smooth((1-t)/.38) + 6*press + 3*ring(24*t, 12)
            blink = pulse(t, .46, .54, .65)
        elif a in ("pick", "work", "attack"):
            strike = a == "attack"
            x, y, pitch, reach, drop, nod, fan, gape = (_STRIKE if strike else _PICK)(30*t)
            fan += 6 * ring(30*t, 15, 1.2, .42)
            blink = .83*pulse(30*t, 14, 15.4, 17.2)
        elif a == "hit":
            shock = pulse(t, 0, .19, .85)
            x, y, pitch = 29 * shock, 14 * shock, 19 * shock
            nod = 18*shock - 7*pulse(t, .37, .65, .95)
            fan, gape = -39*pulse(t, .06, .33, .96), 18*shock
            blink = pulse(t, 0, .14, .62)
        elif a == "death":
            x, y, pitch = 12 * fall, 77 * fall, -55 * fall
            nod, fan = -12 * fall, 29 * fall
        elif rest:
            y = (92 + 2*sin(p)) * rest
            pitch, nod = -7 * rest, (-24 + 2*sin(p)) * rest
            fan = 4 * rest
        f.set("head", dx=-reach, dy=drop, angle=nod)
        _blink(f, blink)
        f.set("bill", angle=-gape)
        f.set("wing", angle=fan)
        if fall:
            f.set("body", x, y, pitch)
            y += fall**4 * (376 - f.point("head", bill)[1])
        _plant(f, legs, x, y, pitch, fall)
        if a == "cast":
            f.markers["impact"] = f.point("head", bill)
        if a in ("walk", "run"):
            # Cancel most of the vertical hip travel at the neck, not the
            # whole gaze: a slight residual bounce sells the footfall.
            offset = f.point("head", eye[:2])[1] - eye[1] - (31 if fast else 19)
            _shift(f, "head", 0, max(-23, min(23, -.79*offset)))
        elif a in ("pick", "work", "attack"):
            lock = smooth((30*t-12)/3) * smooth(((18.5 if strike else 20)-30*t)/3)
            bx, by = f.point("head", bill)
            if strike:
                dx, dy = 1-bx, 235-by
            else:
                m = f.matrix("head")
                lowest = max(m[1]*u + m[3]*v + m[5] for u,v in bill_edge)
                dx, dy = 68-bx, 378-lowest
            _shift(f, "head", lock*dx, lock*dy)
            f.markers["impact"] = f.point("head", bill)

    return pose


# Travel left: settle on the outside edge, vault over one foot and tip
# towards the other. Flippers counterbalance rather than mirror each other.
# Roll, load depth, near fin, far fin, head pitch relative to the horizon.
_WADDLE = Path(
    (0, -1, 4, 3, 21, 1), (.11, -8, 7, -13, 13, -3),
    (.24, -11, -3, -31, -4, -5), (.39, -6, -6, -21, -10, 0),
    (.5, 1, 4, -12, 1, 2), (.6, 8, 7, 1, 18, 0),
    (.75, 10, -3, 10, 33, 4), (.9, 6, -6, 9, 30, 5), period=1)

# Belly slide: press -> push -> coast -> recover. The far fin sweeps back
# against the ice, the near fin feathers up and trails during the glide.
# Pitch, horizontal offset, near/far fin angles, head lift, lantern trail.
_SLIDE = Path(
    (0, -60, 85, 57, 69, 2, -12), (3, -64, 80, 74, 46, -4, -16),
    (6, -69, 88, 48, -18, -2, -41), (9, -66, 91, 19, -64, 6, -46),
    (12, -62, 88, 8, -46, 11, -30), (15, -59, 83, 29, 18, 8, -17),
    period=18)

# Pull the head back as the feet load, drive the chest through the strike
# and let the fins catch up only after the beak stops.
# X, Y, pitch, neck pitch (keeper/base), near fin, far fin, lamp, reach.
_DART = Path(
    (0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
    (4, 6, 6, 4, -7, -12, 7, 4, -6, -1),
    (8, 11, 7, 9, 6, 0, -9, 20, -15, -6),
    (10, 6, 3, 5, 10, -2, -28, 26, -10, -8),
    (13, -8, -6, -14, 2, -13, -52, 34, 12, -4),
    (15, -20, -9, -25, -4, -25, -43, 29, 31, 10),
    (17, -17, -4, -27, -6, -28, -19, 10, 45, 6),
    (20, -7, 2, -16, -11, -24, 8, -6, 29, -3),
    (24, 1, 6, 1, -6, -11, 11, -4, -6, -1),
    (27, 3, 1, 2, 2, 0, 1, 1, -12, 0))


def _penguin(r, im):
    keeper = r.key != "pet_penguin"
    shiny = r.key == "pet_penguin_shiny"
    if keeper:
        face = [(108, 77), (129, 11), (280, 9), (291, 147), (275, 153),
                (242, 163), (205, 177), (168, 189), (145, 164), (106, 167)]
        body = [(122, 170), (149, 156), (169, 181), (216, 169), (277, 145),
                (304, 210), (290, 211), (287, 270), (320, 350), (190, 363),
                (136, 350), (93, 277), (112, 241), (94, 205)]
        wing = [(251, 215), (269, 198), (288, 202), (357, 241),
                (336, 281), (293, 261), (262, 237)]
        far = [(107, 198), (124, 210), (109, 261), (58, 276), (63, 226)]
        neck, eye = (195, 153), (215, 119)
        feet = ((161, 354), (239, 354))
        toes = [
            [(129, 360), (149, 351), (176, 357), (184, 364), (185, 383), (121, 383)],
            [(208, 359), (221, 350), (251, 351), (271, 358), (279, 384), (208, 384)],
        ]
        lantern = [(153, 204), (165, 204), (166, 214), (179, 228),
                   (172, 243), (172, 258), (157, 273), (138, 258),
                   (140, 241), (134, 225), (151, 214)]
    else:
        face = [(91, 52), (131, 9), (281, 8), (353, 151), (275, 196),
                (226, 199), (189, 186), (166, 127), (150, 97), (93, 88)]
        body = [(157, 118), (212, 122), (267, 157), (282, 217),
                (322, 348), (263, 353), (194, 365), (132, 349),
                (100, 290), (114, 218)]
        wing = [(246, 201), (273, 194), (347, 235), (351, 273),
                (292, 264), (265, 245), (252, 224)]
        far = [(123, 190), (111, 238), (112, 255), (53, 267), (44, 223)]
        neck, eye = (206, 168), (229, 141)
        feet = ((174, 355), (249, 355))
        toes = [
            [(150, 361), (160, 355), (188, 358), (196, 364), (198, 383), (141, 383)],
            [(220, 358), (231, 350), (255, 352), (276, 357), (280, 384), (216, 384)],
        ]

    torso = erase(erase(cut(im, body), wing), far)
    torso = erase(torso, [(118, 348), (177, 355), (202, 357), (224, 350),
                           (271, 350), (316, 349), (319, 386), (117, 386)])
    if not keeper:
        torso = erase(torso, face)
    else:
        torso = erase(torso, lantern)
    plumage = canvas()
    dark = "#332844" if shiny else "#28201e"
    cream = "#cfba91" if shiny else "#d1c1b4"
    pen = ImageDraw.Draw(plumage)
    pen.ellipse((128, 166, 281, 276), dark)
    pen.ellipse((111, 187, 209, 305), cream, dark, 4)
    pen.ellipse((146, 325, 279, 360), dark)
    if not keeper:
        pen.polygon([(133, 207), (155, 157), (195, 135), (261, 137),
                     (274, 215)], dark)
        pen.polygon([(115, 238), (124, 195), (165, 123), (183, 114),
                     (174, 194), (182, 238)], cream)
        pen.line([(168, 114), (142, 156), (124, 195), (113, 234)], dark, 4)
    for j in range(6):
        x = 240 + 6*j
        pen.line([(x-10, 206), (x+8, 229), (x+9, 245)], "#58433d", 1)
        pen.line([(134+j*5, 214), (148+j*5, 247)], "#967c68", 1)
    plumage.alpha_composite(torso)
    r.part("body", plumage, (204, 313), z=1)
    belly = _outline(plumage, (204, 313))
    r.part("head", cut(im, face), neck, "body", 0 if keeper else 4)
    r.part("wing", ink(cut(im, wing), 1), (265, 213), "body", 3)
    paddle = ink(cut(im, far), 1)
    r.part("wing_far", paddle, (116, 216), "body", -2)
    far_edge = _outline(paddle, (116, 216))
    if keeper:
        r.part("lamp", ink(cut(im, lantern), 1), (159, 207), "body", 2)
    _eyelids(r, eye, 17, 19, -7, cream)
    soles = []
    for i, (x, y) in enumerate(feet):
        toe = cut(im, toes[i])
        soles.append(_outline(toe, (x, y)))
        back = canvas()
        ImageDraw.Draw(back).ellipse((x-10, y-34, x+9, y+8), dark)
        back.alpha_composite(toe)
        r.part("foot_" + str(i), back, (x, y), z=-4+i)
        ankle = canvas()
        ImageDraw.Draw(ankle).line([(x, y-32), (x, y)], dark, 15)
        r.part("ankle_" + str(i), ankle, (x, y-32), z=-6+i)

    def pose(f):
        a, t = f.action, f.phase
        p = tau*t
        rest = smooth(f.sleep)
        fall = smooth((t-.11)/.67) if a == "death" else 0
        x = y = pitch = nod = near_fin = far_fin = sway = reach = 0
        step = None
        blink = rest > .6 or fall > .48
        if a == "walk":
            step = gait(f, 2, .56, 17)
            roll, load, near_fin, far_fin, gaze = _WADDLE(step.phase)
            x, pitch = .85*roll, roll-2
            y = 47 + load - _depth(belly, pitch)
            nod = gaze-pitch
            sway = -1.45 * _WADDLE(step.phase-.13)[0]
        elif a == "run":
            pitch, x, near_fin, far_fin, lift, trail = _SLIDE(18*t)
            y = 65 - _depth(belly, pitch)
            nod = (35 if keeper else 22) + lift
            sway = trail - .77*pitch
        elif a == "idle":
            shift = pulse(t, .03, .23, .51)
            sniff = pulse(t, .47, .61, .88)
            y, pitch = 3*shift - 2*sniff, -2*shift + sniff
            nod = -8*pulse(t, .09, .27, .49) + 10*sniff
            near_fin = -14*pulse(t, .11, .34, .54) + 3*sniff
            far_fin = 8*pulse(t, .27, .44, .59) - 5*sniff
            sway = 5*sin(p) + 3*ring(t*18, 7)
            blink = pulse(t, .63, .72, .82)
        elif a == "cast":
            wind = pulse(t, 0, .2, .4)
            call = pulse(t, .23, .45, .77)
            x = 4*wind - 8*call
            y = 10*wind - 12*call + 6*pulse(t, .48, .66, .86)
            pitch = -7*wind + 4*call
            nod = -16*pulse(t, .05, .26, .42) + (18 if keeper else 7)*pulse(t, .32, .51, .84)
            near_fin = 14*wind - 74*pulse(t, .18, .46, .93)
            far_fin = -7*wind + 80*pulse(t, .24, .53, .88)
            sway = 23*pulse(t, .26, .54, .79) - 13*pulse(t, .6, .79, 1)
        elif a == "guard":
            # Sweep the near flipper across the bib; the other braces behind.
            brace = smooth(t/.39) * smooth((1-t)/.3)
            press = pulse(t, .35, .5, .69)
            x, y = 11*pulse(t, .45, .57, .73), 8*brace + 4*press
            pitch = -7 * brace
            nod = -(13 if keeper else 28) * brace - 5 * press
            near_fin = 108*smooth(t/.37)*smooth((1-t)/.34) + 6*press
            far_fin = -35*smooth(t/.29)*smooth((1-t)/.41) - 7*press
            sway = -14*press + 8*pulse(t, .49, .65, .89)
            blink = pulse(t, .46, .53, .65)
        elif a in ("work", "attack"):
            strike = a == "attack"
            x, y, pitch, raised, plain, near_fin, far_fin, sway, reach = _DART(30*t)
            nod = raised if keeper else plain
            if strike:
                sway += 9*ring(30*t, 15)
                near_fin += 6*ring(30*t, 15.5)
                blink = pulse(30*t, 13.7, 15.4, 17.4)
            else:
                lean = pulse(t, .3, .53, .83)
                nod -= 15*lean
                pitch -= 5*lean
                x *= .45
                near_fin, far_fin = .54*near_fin, .68*far_fin
        elif a == "hit":
            shock = pulse(t, 0, .18, .82)
            x, y, pitch = 13 * shock, -14 * shock, 17 * shock
            nod, sway = 9*shock, -17*pulse(t, .1, .41, .94)
            near_fin, far_fin = -30*pulse(t, .05, .31, .92), 26*pulse(t, .02, .36, .81)
            blink = pulse(t, 0, .17, .66)
        elif a == "death":
            pitch, nod = -77 * fall, -11 * fall
            near_fin, far_fin = 51*fall, -51*fall
            x, y = 90 * fall, -24 * fall
        elif rest:
            y = (16 + 1.5 * sin(p)) * rest
            pitch = -6 * rest
            nod = (sin(p) * 2 - (18 if keeper else 32)) * rest
            near_fin, far_fin = 47*rest, -47*rest
        f.set("body", x, y, pitch)
        f.set("head", dx=-reach, angle=nod)
        _blink(f, blink)
        f.set("wing", angle=near_fin)
        f.set("wing_far", angle=far_fin)
        if a == "run":
            # The far blade rotates in depth while pressing against the ice.
            # Foreshorten at the shoulder, keeping the broad side readable.
            u, v, w, q, dx, dy = f.matrix("wing_far")
            px, py = f.point("wing_far", (116, 216))
            extent = max(v*i + q*j for i, j in far_edge)
            if py + extent > 378:
                sy = (378-py) / extent
                sx = .32 + .68*sy
                f.place("wing_far", (u*sx, v*sy, w*sx, q*sy, px+(dx-px)*sx, py+(dy-py)*sy))
        elif a in ("work", "attack", "cast"):
            f.markers["impact"] = f.point("head", (112, 157) if keeper else (114, 78))
        if keeper:
            f.set("lamp", angle=-.77*pitch+sway)
        for i, (ax, ay) in enumerate(feet):
            tx, dy, curl = ax, 0, 0
            if step:
                dx, dy, roll = step.step(i*.5)
                tx = 193 + 22*i + dx
                curl = -.8 * roll
            ty = 376 + 3*i - _depth(soles[i], curl) + dy
            if a == "run":
                kick = pulse((t+.5*i) % 1, .05, .27, .72)
                tx, ty = f.point("body", (ax, ay+4+18*kick))
                curl = pitch + 14 - 23*kick
                ty -= _clearance(0, ty + _depth(soles[i], curl) - (375+3*i))
            elif fall:
                tx, ty = f.point("body", (ax, ay-31*fall))
                curl = pitch
            joint = f.point("body", (ax, ay-32-28*fall))
            if step:
                # A short ankle disappears into the plumage as the knee moves
                # forward. A rigid hip anchor flips when the toes pass under it.
                joint = (_mix(joint[0], tx, .8), min(joint[1], ty-28))
            f.fit("ankle_" + str(i), (ax, ay-32), (ax, ay), joint, (tx, ty))
            f.set("foot_" + str(i), tx-ax, ty-ay, curl)

    return pose


def build(r):
    build_rig = _penguin if r.species == "penguin" else _tallbird
    pose = build_rig(r, ImageOps.mirror(r.image))
    r.action("cast", pose)
    r.action("guard", pose)
    return pose
