"""Hinged flight rigs. The paintings face right, our native projection faces left."""

from math import atan2, cos, degrees, hypot, pi, radians, sin, sqrt, tau

from PIL import ImageDraw, ImageEnhance, ImageOps

from .core import canvas, compose, cut, erase, ink, pulse, smooth
from .dynamics import gait, ring
from .mechanics import Path


def facings(species):
    return 2


def _shade(im, amount=.72):
    return ImageEnhance.Brightness(im).enhance(amount)


def _mix(a, b, t):
    return a + (b - a) * t


def _contacts(**parts):
    # Sample the painted silhouette once. A folded wing, stinger or basket can
    # be lower than the belly; a transparent corner is never a contact point.
    points = []
    for name, im in parts.items():
        w, h = im.size
        pixels = im.getchannel("A").point(lambda a: int(a >= 64)).tobytes()
        rim = []
        for y in range(0, h, 2):
            row = pixels[y*w:(y+1)*w]
            left = row.find(b"\x01")
            if left >= 0:
                rim.extend(((left, y), (row.rfind(b"\x01"), y)))
        for i in range(16):
            u, v = cos(tau*i/16), sin(tau*i/16)
            points.append((name, max(rim, key=lambda p: p[0]*u + p[1]*v)))
    return sorted(set(points))


class _Sail:
    """An oblique, flexible spar. Adjacent strips share their entire cut edge."""

    def __init__(self, rig, name, image, pin, tip, z, parent="body", splits=(.38, .7)):
        dx, dy = tip[0]-pin[0], tip[1]-pin[1]
        size = hypot(dx, dy)
        u, v = self.axis = dx/size, dy/size
        self.name, self.z = name, z
        self.edges = []

        def point(s, t):
            return pin[0] + u*s - v*t, pin[1] + v*s + u*t

        # Two source texels of bleed keep the internal edge closed after BC3.
        cuts = (-600, *(s*size for s in splits), 600)
        for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
            path = [point(a-2, -600), point(b+2, -600), point(b+2, 600), point(a-2, 600)]
            part = name if i == 0 else f"{name}_tip{i}"
            rig.part(part, cut(image, path, .4), pin, parent, z)
            if i:
                self.edges.append((part, a + u*pin[0] + v*pin[1]))

    def set(self, f, bend, *, z=None, visible=True, **params):
        f.set(self.name, z=z, visible=visible, **params)
        local = f.local[self.name]
        u, v = self.axis
        turn = radians(bend / len(self.edges))
        # Change only the outboard direction. The cross-section tangent stays
        # fixed, so every point u*x+v*y=edge maps identically on both strips.
        x = (cos(turn)-1)*u - sin(turn)*v
        y = (cos(turn)-1)*v + sin(turn)*u
        for part, edge in self.edges:
            delta = 1+x*u, y*u, x*v, 1+y*v, -x*edge, -y*edge
            local = compose(local, delta)
            f.local[part] = local
            if z is not None:
                f.z[part] = z
            if not visible:
                f.hide(part)


# Stroke fraction, feathering, thorax heave, nose pitch. The chest is still
# dropping when the wing starts its power stroke, and floats through recovery.
_WINGS = {
    "butterfly": Path((0, .08, 0, 4, 0), (.12, .01, -.26, 9, -3),
                      (.34, .82, -.9, 4, -4), (.45, 1, 0, -4, 2),
                      (.61, .77, .91, -12, 5), (.86, .24, .15, -5, 1), period=1),
    "moonmoth": Path((0, .12, 0, 3, 0), (.16, .01, -.21, 8, -2),
                     (.36, .65, -.8, 3, -3), (.51, .93, .08, -6, .5),
                     (.74, .46, .61, -10, 3), (.9, .24, .16, -3, 1), period=1),
    "bee": Path((0, .1, -.1, 1, 0), (.18, .2, -.82, 3, -1.7),
                (.41, .96, -.14, 0, -1), (.6, .73, .7, -4, 1.6),
                (.87, .21, .33, -1, .7), period=1),
    "cave_bat": Path((0, .16, -.15, 6, 0), (.14, .01, -.46, 13, -4),
                     (.3, .49, -.93, 9, -6), (.48, 1, -.13, -5, -.5),
                     (.6, .85, .71, -13, 5), (.81, .36, .64, -6, 3), period=1),
}

_HOVER = Path((0, 0, 0, 0), (.15, -6, -7, -3), (.36, -13, 3, 1),
              (.6, 4, 12, 5), (.82, 10, -4, 1), period=1)
_GATHER = Path((0, 0, 0, 0, 0), (.13, 14, -.19, 9, 0),
               (.28, -8, .17, -15, .36), (.46, -37, .88, -33, .98),
               (.5, -39, .97, -36, 1), (.61, -47, 1, -27, .96),
               (.72, -31, .67, -9, .49), (.87, -4, -.2, 12, 0), period=1)
_DIVE = Path((0, 0, 0, 0, 0), (.19, 25, -12, 13, 0),
             (.31, 22, -27, 3, .03), (.43, -42, 9, -18, .58),
             (.5, -79, 32, -24, 1), (.57, -83, 36, -15, .88),
             (.76, -21, -16, 12, .23), (.89, 6, -7, 5, 0), period=1)


def _cycle(f, species):
    # Leave enough samples per beat to read the bent recovery at 30 fps.
    periods = {"butterfly": (12, 10, 9), "moonmoth": (17, 14, 16),
               "bee": (6, 5, 5), "cave_bat": (12, 11, 9)}
    i = {"idle": 0, "run": 2}.get(f.action, 1)
    cycles = max(1, round(f.count / periods[species][i]))
    if f.action == "frozen":
        return .28
    if f.action in ("idle", "walk") and species != "bee":
        return cycles*f.phase + .11*sin(tau*f.phase)
    return cycles*f.phase


class _Flight:
    """Centre of lift lags the downstroke. Leg/wing joints stay in thorax space."""

    def __init__(self, f, hover):
        a, t = f.action, f.phase
        species = f.rig.species
        p = tau * t if a != "frozen" else 0
        self.cycle = _cycle(f, species)
        self.profile = _WINGS[species]
        _, twist, lift, rock = self.profile(self.cycle)
        self.fall = fall = smooth((t - .1) / .65) if a == "death" else 0
        self.land = max(smooth((f.sleep-.06)/.72), fall)
        self.fold = max(smooth((f.sleep-.32)/.68), fall)
        if a == "sleep_pst":
            self.land = 1 - smooth((t-.24)/.5)
            self.fold = 1 - smooth((t-.02)/.4)
        self.breath = sin(p)
        self.reach = self.glide = 0
        self.kick = 0
        self.cast = self.guard = 0
        self.blink = f.sleep > .7 or fall > .5 or (a == "idle" and .69 <= t < .78)

        x, y = 0, -hover
        pitch = 0
        if a == "idle":
            x, dy, pitch = _HOVER(t)
            if species == "bee":
                x *= .45
                dy *= .58
            y += dy
            if species == "butterfly":
                self.glide = .41 * pulse(t, .49, .66, .9)
        elif a in ("walk", "run"):
            fast = a == "run"
            glide = {"butterfly": .42, "moonmoth": .69, "bee": 0, "cave_bat": .8}
            self.glide = glide[species] * pulse(t, .41, .68, .97) * (1 if fast else .75)
            pitch = (-22 if fast else -10) + 3*sin(p) - 4*self.glide
            y += (5 if fast else 10) * sin(p) - 10 * self.glide
        elif a == "dig":
            # A butterfly plants by settling its abdomen against the soil.
            plant = smooth((t-.08)/.42) * smooth((.9-t)/.29)
            self.land = plant
            self.glide = .86 * plant
            x = -29 * plant
            pitch = -17 * pulse(t, .07, .25, .46) + 13 * plant
            y -= 18 * pulse(t, .7, .89, 1)
        elif a in ("work", "tend"):
            x, drop, pitch, self.reach = _GATHER(t)
            y += hover * drop
            if a == "tend":
                x += 13 * sin(p) * self.reach
                pitch += 9 * sin(p) * self.reach
            self.kick = ring(t*f.count, f.count*.5, 1.25, .6)
        elif a == "cast":
            wind = pulse(t, 0, .22, .44)
            self.cast = release = pulse(t, .24, .5, .9)
            x = 12 * wind - 30 * release
            y += 17 * wind - 34 * release + 9 * pulse(t, .6, .82, 1)
            pitch = 9 * wind - 11 * release
        elif a == "guard":
            brace = smooth(t/.34) * smooth((1-t)/.29)
            block = pulse(t, .35, .5, .71)
            self.guard = .78 * brace + .22 * block
            x = -14 * brace + 23 * pulse(t, .5, .62, .86)
            y += 19 * brace + 11 * block
            pitch = -8 * brace + 14 * block
        elif a == "attack":
            self.kick = ring(t*f.count, f.count*.5, 1.07, .65)
            if species == "butterfly":
                # A non-combatant: retreat up and away, with no forward strike.
                drive = pulse(t, .18, .5, .96)
                x, y = 58 * drive, y - 64 * drive
                pitch = 27 * drive
            else:
                x, dy, pitch, self.reach = _DIVE(t)
                y += dy
                pitch += 7*self.kick * smooth((1-t)/.16)
        elif a == "hit":
            recoil = pulse(t, 0, .19, .82)
            self.glide = .43 * recoil
            x = 52 * recoil
            y -= 29 * recoil
            pitch = 31 * recoil - 8 * pulse(t, .36, .73, 1)
            self.blink = recoil > .45
            self.kick = ring(t*f.count, 1.5, 1.4, .52)
        elif a == "death":
            self.glide = .53 * smooth(t/.33)
            pitch = -24 * pulse(t, 0, .18, .5) + 68 * fall
            x = 23 * sin(t * pi)
            y -= 23 * pulse(t, 0, .19, .47)
        elif f.sleep:
            pitch = -6 * self.fold + sin(p) * self.fold
            if a == "sleep_pre":
                pitch += 13 * pulse(t, .16, .51, .82)
            elif a == "sleep_pst":
                y -= 22 * pulse(t, .25, .72, 1)
                pitch += 10 * pulse(t, .21, .56, .87)
        self.kick *= smooth((1-t)/.16)
        self.x = x
        flutter = (1 - max(self.cast, self.guard, self.fold)) * (1-self.glide)
        self.twist = twist * flutter
        self.y = y + lift * (1 - self.land) * flutter
        self.angle = pitch + rock * flutter

    def stroke(self, lag=0):
        motion = self.profile(self.cycle-lag)[0]
        return _mix(motion, .28, self.glide) * (1 - self.cast)

    def bend(self, lag=0):
        return (self.stroke(lag+.103) - self.stroke(lag)) * (1-max(self.fold, self.guard))

    def place(self, f, contacts):
        f.set("body", self.x, self.y, self.angle)
        if self.land or self.reach or self.guard:
            floor = max(f.point(name, pt)[1] for name, pt in contacts)
            adjust = 379 - floor
            f.set("body", self.x, self.y + min(adjust, self.land * adjust), self.angle)


# Each tracing follows an ink seam in the normalised painting, not a rectangular
# crop. The shiny and evolved paintings share contours, not colours or textures.
_LEPIDOPTERA = {
    "butterfly": (
        (163, 296), (141, 246), (143, 258),
        [(110, 253), (137, 237), (150, 238), (155, 274), (171, 288),
         (176, 317), (187, 349), (115, 337)],
        [(163, 299), (144, 226), (130, 24), (316, 4), (359, 118),
         (295, 246), (280, 245), (258, 274), (224, 295), (195, 301)],
        [(165, 294), (209, 303), (247, 290), (280, 246), (305, 245),
         (363, 336), (363, 390), (192, 382), (174, 336)],
        None,
    ),
    "butterfly_floral": (
        (167, 271), (135, 227), (135, 238),
        [(108, 251), (117, 222), (141, 222), (162, 242), (173, 276),
         (186, 316), (197, 336), (166, 310), (139, 282), (105, 273)],
        [(170, 276), (142, 212), (130, 34), (234, 0), (318, 48),
         (325, 124), (313, 160), (302, 214), (286, 222), (271, 245), (252, 260), (207, 268)],
        [(170, 273), (229, 267), (266, 255), (284, 223), (326, 219),
         (375, 291), (375, 366), (303, 357), (280, 380), (217, 345), (194, 334)],
        None,
    ),
    "moonmoth": (
        (167, 277), (144, 247), (147, 258),
        [(120, 263), (137, 240), (153, 243), (173, 262), (190, 294),
         (185, 311), (206, 345), (221, 364), (158, 358), (119, 290)],
        [(162, 276), (174, 242), (220, 176), (241, 128), (248, 90), (221, 22),
         (301, 21), (365, 249), (279, 294), (211, 298)],
        [(170, 279), (211, 297), (271, 289), (339, 377), (284, 390),
         (223, 366), (188, 313)],
        [(146, 245), (151, 165), (124, 19), (205, 8), (248, 109),
         (223, 174), (181, 233), (168, 275)],
    ),
    "moonmoth_lunar": (
        (160, 251), (124, 211), (128, 222),
        [(96, 241), (110, 199), (133, 207), (145, 226), (164, 225),
         (173, 251), (171, 276), (187, 332), (205, 360), (143, 347), (101, 270)],
        [(152, 254), (170, 199), (217, 148), (236, 87), (191, 10),
         (295, 20), (358, 155), (331, 213), (300, 247), (271, 258), (233, 252)],
        [(156, 251), (234, 252), (283, 258), (317, 227), (354, 264),
         (320, 293), (336, 391), (223, 380), (195, 349), (177, 290)],
        [(133, 205), (132, 145), (106, 27), (158, 3), (224, 61),
         (228, 124), (186, 178), (146, 244)],
    ),
}


def _butterfly(r, im):
    moth = r.species == "moonmoth"
    key = r.species
    if r.key != "pet_" + key:
        key += "_lunar" if moth else "_floral"
    hinge, feeler, eye, trunk, front, back, far = _LEPIDOPTERA[key]
    x, y = feeler
    head = cut(im, trunk)
    antennae = cut(im, [(14, 90), (x - 10, 90), (x + 4, y),
                        (x - 10, y + 1), (14, y)])
    fore, hind = cut(im, front), cut(im, back)
    r.part("body", ink(head, 1), hinge, z=4)
    feelers = _Sail(r, "feelers", antennae, feeler, (x-64, y-96), 3, splits=(.46,))
    wings = (
        (_Sail(r, "wing", ink(fore, 1), hinge, (263, 44), 2),
         _Sail(r, "hind", ink(hind, 1), hinge, (317, 332), 1, splits=(.52,))),
        (_Sail(r, "wing_far", _shade(cut(im, far) if far else fore),
               hinge, (167 if far else 263, 48), -2, splits=(.51,)),
         _Sail(r, "hind_far", _shade(hind), hinge, (311, 334), -3, splits=(.48,))),
    )
    lid = canvas()
    x, y = eye
    pen = ImageDraw.Draw(lid)
    pen.ellipse((x - 11, y - 12, x + 11, y + 10), fill="#241c1b")
    pen.arc((x - 11, y - 8, x + 9, y + 2), 13, 165, fill="#b8a482", width=3)
    r.part("lid", lid, eye, "body", 5, visible=False)
    tube = canvas()
    mouth = (x - 4, y + 9)
    ImageDraw.Draw(tube).line([mouth, (x-17, y+16), (x-40, y+20), (x-54, y+29),
                               (x-61, y+43), (x-60, y+53)], "#352019", 5, joint="curve")
    r.part("proboscis", tube, mouth, "body", 3, visible=False)
    contacts = _contacts(body=head, wing=fore, hind=hind)

    def pose(f):
        m = _Flight(f, 66)
        rest = m.fold
        f.set("lid", visible=m.blink)
        feed = m.reach if f.action in ("work", "tend") else 0
        size = .1 + feed
        f.set("proboscis", sx=size, sy=size, visible=feed > .08)
        feelers.set(f, 19*m.bend(.17) + 16*m.kick + 8*feed,
                    angle=-6*m.twist - 21*rest - 10*m.reach - .23*m.angle)
        for i, (primary, secondary) in enumerate(wings):
            near = not i
            delay = -.037 * i
            s = m.stroke(delay)
            h = m.stroke(delay+.082)
            fan = (7 if near else -5) * m.glide + (17 if near else -13) * m.cast
            s = _mix(s, .23, m.guard)
            h = _mix(h, .2, m.guard)
            shield = (-54 if near else 19) * m.guard
            # Lead with the costal edge. Hind wings follow later and remain
            # cupped while the forewing turns nearly edge-on.
            primary.set(f, (46 if moth else 56)*m.bend(delay),
                        angle=_mix((38*s if near else -8 + 24*s) + fan + shield + 8*m.twist,
                                   15 + 17*m.fall, rest),
                        sx=_mix((1 if near else .87) + .22*s + .12*m.cast, .86, rest),
                        sy=_mix((1 if near else .94) - .746*s, .8 + .014*m.breath, rest),
                        z=6 if near and m.guard > .35 else (2 if near else -2))
            secondary.set(f, 38*m.bend(delay+.082),
                          angle=_mix((16*h if near else -8+5*h) + fan - 18*m.guard,
                                     -15 + 14*m.fall, rest),
                          sx=_mix(1 - .13*h, .85, rest), sy=_mix(1 - .62*h, .58, rest))
        m.x += 17 * feed
        m.y -= 15 * feed
        m.place(f, contacts)
        if moth and f.action in ("attack", "cast"):
            f.markers["impact"] = f.point("body", eye)
        if feed > .08:
            # The body brakes beyond contact; let the flexible mouthpart
            # take up that travel instead of dragging the flower along.
            end = x-60, y+53
            lock = smooth((f.phase-.24)/.26) * smooth((.77-f.phase)/.17)
            tx, ty = f.point("proboscis", end)
            target = _mix(tx, 87, lock), _mix(ty, 312, lock)
            f.fit("proboscis", mouth, end, f.point("body", mouth), target)
            f.markers["impact"] = target

    return pose


def _bee(r, im):
    medic = r.key in ("pet_bee_medic", "pet_bee_shiny")
    steward = r.key == "pet_evo_bee_apiary_steward"
    loads = {}
    if medic:
        hinge = (211, 133)
        neck = (168, 144)
        sting = (241, 321)
        head = [(86, 45), (116, 16), (153, 26), (172, 80), (181, 85),
                (187, 77), (191, 83), (211, 68), (214, 94), (229, 101),
                (217, 114), (218, 131), (180, 116), (175, 152),
                (152, 171), (129, 178), (92, 177), (74, 86), (91, 79)]
        trunk = [(105, 146), (176, 111), (213, 134), (235, 143),
                 (258, 160), (283, 202), (302, 255), (274, 310),
                 (285, 392), (79, 381), (93, 206)]
        tail = [(216, 319), (238, 322), (259, 315), (262, 383), (216, 383)]
        wings = [
            [(170, 80), (167, 18), (207, 9), (242, 52), (221, 95),
             (212, 91), (210, 69), (192, 82), (188, 77), (182, 86)],
            [(222, 143), (267, 125), (302, 126), (332, 168), (291, 175), (267, 161)],
            [(221, 140), (262, 155), (301, 180), (321, 221), (279, 206), (249, 155)],
            [(210, 131), (237, 50), (281, 11), (319, 48), (316, 114), (232, 146)],
        ]
        loads["vial"] = ((141, 233),
                         [(115, 236), (167, 232), (185, 266), (205, 318),
                          (193, 387), (80, 384), (86, 258)])
    elif steward:
        hinge = (210, 133)
        neck = (176, 144)
        sting = (212, 279)
        head = [(63, 17), (185, 9), (178, 65), (196, 113), (190, 147),
                (169, 166), (146, 175), (148, 208), (94, 209)]
        trunk = [(148, 118), (195, 107), (212, 132), (248, 148),
                 (279, 173), (315, 235), (322, 390), (76, 382), (86, 181)]
        tail = [(194, 278), (212, 284), (235, 277), (220, 387), (196, 385)]
        wings = [
            [(174, 72), (205, 30), (250, 39), (239, 92), (204, 132), (187, 102)],
            [(218, 135), (267, 121), (300, 129), (330, 168), (273, 174), (253, 151)],
            [(205, 131), (213, 101), (263, 46), (309, 56), (323, 110), (265, 123), (240, 143)],
        ]
        loads["basket_front"] = ((160, 226),
                                 [(145, 225), (169, 227), (155, 251), (189, 290),
                                  (182, 350), (96, 351), (91, 266)])
        loads["basket_rear"] = ((242, 230),
                                [(230, 233), (250, 220), (283, 251), (322, 294),
                                 (315, 352), (231, 350), (230, 300), (253, 258)])
    else:
        hinge = (218, 128)
        neck = (190, 136)
        sting = (246, 282)
        head = [(79, 9), (193, 9), (188, 61), (187, 94), (201, 111),
                (208, 141), (191, 165), (166, 175), (167, 205), (114, 205)]
        trunk = [(161, 117), (193, 95), (219, 105), (236, 149),
                 (263, 157), (311, 197), (305, 391), (132, 388), (141, 193)]
        tail = [(233, 280), (249, 284), (263, 275), (264, 388), (227, 387)]
        wings = [
            [(184, 89), (199, 33), (255, 36), (248, 75), (220, 111)],
            [(219, 107), (250, 72), (260, 51), (318, 65), (315, 152), (237, 153)],
        ]
    belly = erase(erase(cut(im, trunk), tail), head)
    pads = canvas()
    pen = ImageDraw.Draw(pads)
    x, y = neck
    pen.ellipse((x - 26, y - 22, x + 32, y + 33), "#493323")
    x, y = sting
    pen.ellipse((x - 12, y - 9, x + 12, y + 6), "#2c2119")
    if loads:
        stripe = "#dad1ba" if r.key == "pet_bee_shiny" else "#b78045"
        pen.ellipse((165, 175, 268, 281), "#382720")
        pen.arc((165, 195, 272, 257), 0, 175, stripe, 15)
    if medic:
        # The two forelegs grip one handle. Rotate this cradle independently
        # and counter-rotate the vial below it, like a hanging pendulum.
        arms = [(100, 183), (131, 198), (140, 218), (150, 213),
                (178, 181), (199, 196), (179, 223), (167, 238),
                (117, 240), (99, 224)]
        pen.ellipse((109, 163, 199, 234), stripe, "#34241c", 4)
        for j in range(5):
            x = 118 + 10*j
            pen.line([(x, 190), (x+6, 209), (x+14, 223)], "#61442a", 2)
        belly = erase(belly, arms)
    for _, outline in loads.values():
        belly = erase(belly, outline)
    pads.alpha_composite(belly)
    head, tail = cut(im, head), cut(im, tail)
    # The gaster pitches under the thorax. Carry the stinger (and the
    # steward's belt) on that moving segment, not on the wing hinge.
    abdominal = [(0, 215), (144, 194), (181, 179), (221, 163), (400, 164),
                 (400, 400), (0, 400)]
    abdomen = cut(pads, abdominal)
    chest = erase(pads, [(x, y+19) for x, y in abdominal])
    # A rounded thorax socket remains under the tiny dorsal wing at every
    # feathering angle, including the medic's unusually high folded wing.
    ImageDraw.Draw(chest).ellipse((hinge[0]-15, hinge[1]-14, hinge[0]+15, hinge[1]+14), "#493323")
    r.part("body", chest, hinge, z=2)
    r.part("abdomen", abdomen, (211, 178), "body", 1.5)
    r.part("head", ink(head, 1), neck, "body", 4)
    r.part("sting", tail, sting, "abdomen", 1)
    if medic:
        r.part("hands", cut(im, arms), (153, 188), "body", 3)
    floor = dict(head=head, body=chest, abdomen=abdomen, sting=tail)
    for name, (pin, outline) in loads.items():
        floor[name] = cut(im, outline)
        r.part(name, ink(floor[name], 1), pin, "hands" if medic else "abdomen", 3)
    contacts = _contacts(**floor)
    sails = []
    point = sting[0], tail.getbbox()[3]-3
    for i, path in enumerate(wings):
        wing = cut(im, path)
        # Carry the occluded base of each wing all the way to its hinge.
        root = canvas()
        ImageDraw.Draw(root).polygon([hinge, path[0], path[-1]], "#493420")
        ImageDraw.Draw(root).ellipse((hinge[0]-10, hinge[1]-10, hinge[0]+10, hinge[1]+10), "#493420")
        root.alpha_composite(wing)
        if not i:
            root = _shade(root, .83)
        x, y = max(path, key=lambda pt: hypot(pt[0]-hinge[0], pt[1]-hinge[1]))
        tip = _mix(hinge[0], x, .8), _mix(hinge[1], y, .8)
        sails.append(_Sail(r, "wing_" + str(i), ink(root, 1), hinge, tip,
                           i - len(wings), splits=(.47,)))

    def pose(f):
        m = _Flight(f, 78)
        jab = m.reach if f.action == "attack" else 0
        m.angle += 64 * jab
        sway = m.bend(.12)
        curl = 28*jab - .18*m.angle + 7*sway - 6*m.cast + 9*m.kick
        f.set("abdomen", angle=curl)
        f.set("head", angle=-.25*m.angle + 5*sway - 12*m.reach - 14*m.fold
              + 18*m.cast - 17*m.guard)
        f.set("sting", angle=-9 * m.bend(.25) + 18 * jab + 67 * m.fold - 17*m.kick,
              sy=1 + .12 * jab - .72 * m.fold - .53 * m.guard)
        lift = 43 * m.cast + 16 * m.guard
        if medic:
            f.set("hands", dx=-6 * m.cast, dy=-7 * m.cast, angle=lift)
        for i, name in enumerate(loads):
            swing = 7 * sin(tau * f.phase - i * .7) if f.action != "frozen" else 0
            hold = -.56*lift if medic else (1 if not i else -1)*.52*lift - .68*curl
            f.set(name, angle=(swing - .65*m.angle - 3*sway - 13*m.kick)*(1-m.fold) + hold)
        for i, sail in enumerate(sails):
            fore = i == len(wings) - 1
            lag = .075 if not fore and i else 0 if fore else -.044
            s = m.stroke(lag)
            sweep = -16 + 27 * s if i == 0 else (34 * s if fore else 12 * s)
            sweep += (7 if fore else -11) * m.cast + 5*m.twist
            tuck = max(m.fold, m.guard)
            sail.set(f, 45*m.bend(lag),
                     angle=_mix(sweep, 57 if fore or not i else 14, tuck),
                     sx=_mix(1.11 + .19*s + .2*m.cast, .95, m.fold),
                     sy=_mix(1.17 - .88*s + .15*m.cast, .72 + .026*m.breath, tuck))
        m.place(f, contacts)
        if f.action == "attack":
            f.markers["impact"] = f.point("sting", point)
        elif f.action == "cast" and medic:
            f.markers["impact"] = f.point("vial", (142, 259))

    return pose


def _connected(im, seed):
    # A few painted motes and small slivers outside the contour would otherwise
    # move with a neighbouring joint. Only carry the connected ink with it.
    mask = im.getchannel("A").point(lambda a: 255 if a > 16 else 0)
    ImageDraw.floodfill(mask, seed, 128)
    result = canvas()
    result.paste(im, mask=mask.point(lambda a: 255 if a == 128 else 0))
    return result


def _bat(r, im):
    small = r.key == "pet_cave_bat"
    if small:
        head = [(97, 253), (135, 202), (149, 174), (193, 162), (224, 167),
                (266, 126), (282, 165), (258, 187), (301, 245), (274, 328),
                (219, 346), (178, 330), (139, 345)]
        jaw = [(145, 311), (174, 297), (220, 292), (254, 307), (244, 333),
               (216, 346), (174, 331), (144, 341)]
        eyes = [(156, 211, 12), (212, 204, 16)]
        tips = [(143, 197), (250, 198)]
        left = [(5, 203), (24, 139), (113, 111), (137, 136), (114, 159),
                (132, 180), (154, 194), (133, 221), (33, 214)]
        right = [(239, 197), (274, 177), (282, 153), (265, 136), (286, 111),
                 (356, 133), (395, 199), (322, 225), (282, 216)]
    else:
        head = [(117, 254), (139, 220), (145, 179), (158, 151), (187, 169),
                (228, 147), (215, 177), (261, 167), (265, 188), (247, 200),
                (303, 260), (267, 329), (230, 330), (207, 353), (164, 338), (129, 331)]
        jaw = [(140, 316), (174, 296), (221, 290), (253, 301), (240, 330),
               (212, 350), (191, 351), (148, 331)]
        eyes = [(159, 215, 12), (209, 209, 15)]
        tips = [(145, 210), (249, 207)]
        left = [(5, 171), (77, 116), (106, 104), (137, 125), (119, 155),
                (133, 192), (149, 208), (124, 253), (109, 311), (28, 293)]
        right = [(248, 207), (278, 172), (288, 150), (266, 127), (302, 102),
                 (383, 162), (391, 296), (312, 305), (272, 239)]
    face = _connected(cut(im, head), (191, 233))
    beard = _connected(cut(face, jaw), (190, 309))
    face = _connected(erase(face, jaw), (191, 233))
    brow = canvas()
    under = ImageDraw.Draw(brow)
    under.ellipse((158, 163, 235, 194), "#36251d")
    under.polygon([(137, 286), (230, 273), (253, 303), (228, 314),
                   (170, 314), (145, 326)], "#2c1619")
    brow.alpha_composite(face)
    r.part("body", brow, (196, 208), z=5)
    r.part("jaw", beard, (188, 297), "body", 6)
    lids = canvas()
    pen = ImageDraw.Draw(lids)
    for x, y, size in eyes:
        pen.ellipse((x-size-1, y-size-1, x+size+1, y+size+1), "#997860", "#271a19", 2)
        pen.arc((x-size, y-size, x+size, y+4), 15, 165, fill="#201719", width=4)
        pen.arc((x-size+3, y-size+5, x+size-2, y+8), 30, 150, fill="#533329", width=1)
    r.part("lids", lids, (185, 208), "body", 7, visible=False)
    ears = (
        [(134, 157), (140, 66), (188, 51), (192, 172), (164, 172), (144, 182)],
        [(191, 177), (191, 54), (229, 70), (266, 136), (260, 185), (218, 178)],
    )
    floor = dict(body=brow, jaw=beard)
    membranes = {}
    for i, suffix in enumerate(("_far", "")):
        ear = _connected(cut(im, ears[i]), (164 + 58*i, 128))
        r.part("ear" + suffix, ear, (166 + 54*i, 169), "body", 3+i)
        shoulder = tips[i]
        wrist = (290 if i else 110, 148)
        # Split the membrane along its outermost rib. The wrist overlaps the
        # arm by a triangular web so a flex never opens a seam at the elbow.
        panel = cut(im, (left, right)[i])
        seam = [(0, 91), (137, 91), (121, 150), (103, 305), (0, 315)]
        overlap = [(106, 146), (160, 146), (160, 257), (100, 257), (94, 207)]
        if i:
            seam = [(400-x, y) for x, y in seam]
            overlap = [(400-x, y) for x, y in overlap]
        arm = cut(panel, overlap)
        blade = cut(panel, seam)
        if not i:
            arm, blade = _shade(arm, .81), _shade(blade, .81)
        r.part("arm" + suffix, arm, shoulder, "body", i*2-2)
        tip = ((367 if i else 33), (183 if small else 230))
        membranes[suffix] = _Sail(r, "wing"+suffix, blade, wrist, tip, i*2-1,
                                  "arm"+suffix, splits=(.48,))
        floor["wing" + suffix] = blade
    contacts = _contacts(**floor)

    def pose(f):
        m = _Flight(f, 64)
        bite = m.reach if f.action == "attack" else 0
        f.set("lids", visible=m.blink)
        f.set("jaw", dy=-16 * m.fold + 4 * bite - 2 * m.stroke() + 4 * m.cast - 9 * m.guard,
              sy=1 + .21 * bite + .27 * m.cast)
        for sign, suffix in ((-1, "_far"), (1, "")):
            lag = .022*sign
            s = m.stroke(lag)
            flex = m.bend(lag)
            startle = pulse(f.phase, .51, .63, .79) if f.action == "idle" else 0
            f.set("ear" + suffix,
                  angle=sign * _mix(15*m.bend(.13+lag) + 17*startle + 21*bite +
                                    26*m.cast - 12*m.kick,
                                    37 + 2 * m.breath, m.fold))
            span = (.7 if suffix else 1.06) + .26 * m.cast + .14*m.glide
            # The wrists curl around the muzzle on a block, keeping the
            # contracting membrane in front of the beard, below the eyes.
            cover = m.guard > .36
            f.set("arm" + suffix, dy=(8 if small else 25) * m.guard,
                  angle=sign * _mix(_mix(-43 + 86*s + 27*m.cast, 112, m.guard), 73, m.fold),
                  sx=_mix(_mix(span * (1 - .22 * s), .92, m.guard), .6, m.fold),
                  sy=_mix(_mix(1 - .55 * s, .79, m.guard), .65, m.fold),
                  z=8 if cover else (-2 if suffix else 0))
            membranes[suffix].set(
                f, sign * 52*m.bend(lag+.068),
                angle=sign * _mix(49*flex + 19*m.guard, 5, m.fold),
                sx=_mix(1 - .15*s - .14*max(0, m.twist), .72, m.fold),
                z=9 if cover else (-1 if suffix else 1))
        m.place(f, contacts)
        if f.action in ("attack", "cast"):
            f.markers["impact"] = f.point("body", (149, 249))

    return pose


def _plumage(white):
    # Only revealed during a wing stroke. Continue the fine cut hatching of
    # the breast under the painted folded wing and behind the neck.
    shade, light = ("#b6aba1", "#dfd6c9") if white else ("#302433", "#594057")
    pad = canvas()
    p = ImageDraw.Draw(pad)
    p.polygon([(92, 143), (146, 142), (177, 178), (198, 199), (195, 190),
               (222, 224), (220, 216), (243, 256), (239, 250), (264, 284),
               (255, 278), (269, 299), (238, 304), (229, 312), (201, 306),
               (174, 318), (134, 298), (113, 247), (96, 209)], shade, "#24191a", 4)
    for x, y in [(228, 261), (211, 268), (197, 247), (208, 232), (194, 216),
                 (180, 237), (164, 217), (176, 196), (151, 199), (131, 163)]:
        p.polygon([(x, y), (x+18, y+9), (x+33, y+34),
                   (x+12, y+27), (x+3, y+18)], shade, "#261820", 2)
        for n in (0, 4, 10, 14):
            p.line([(x+3+n, y+5+n//3), (x+14+n//2, y+22),
                    (x+30, y+32)], fill=light if n % 3 else "#22151b", width=2)
    return pad


# Crow primaries trail the elbow through the power stroke, then fold against
# the body as the wrist recovers. Angle, projected breadth, heave and pitch.
_ROW = Path((0, -68, .98, 7, -2), (.14, -96, 1.17, 12, -5),
            (.28, -66, 1.02, 9, -5), (.47, -4, .59, -7, 2),
            (.55, 5, .47, -11, 5), (.71, -19, .57, -9, 4),
            (.9, -47, .82, -2, -.5), period=1)
_BOUND = Path((0, .29, -23, -8), (.15, .83, -64, -13), (.38, 1, -103, -23),
              (.58, .94, -109, -20), (.77, .64, -80, -16),
              (.92, .37, -36, -10), period=1)
_HOP = Path((0, 3, -3, 4, -3, 3), (.095, 16, -10, 3, -8, -3),
            (.21, 4, -3, 7, -19, -8), (.35, -37, 5, -4, -44, -6),
            (.54, -63, 2, -8, -28, 11), (.74, -48, -6, 3, -14, 16),
            (.92, -13, -7, 7, -10, 8), period=1)
_PECK = Path((0, 0, 0, 0, 0, 0), (.16, 9, -4, 6, 6, -3),
             (.29, 10, 3, -6, 10, -11), (.46, 13, 7, -36, -38, -19),
             (.5, 14, 9, -39, -46, -18), (.58, 11, 13, -41, -41, -8),
             (.65, 8, 10, -32, -36, -4), (.79, -9, -3, -5, -9, -2),
             (.9, -4, -5, 3, 7, 0), period=1)


def _crow(r, im):
    courier = r.key != "pet_crow"
    neck = (128, 164)
    shoulder = (157, 199)
    eye = (83, 120) if courier else (82, 132)
    head = [(7, 39), (171, 6), (218, 22), (202, 123), (180, 153),
            (179, 163), (144, 167), (113, 177), (58, 165), (8, 162)]
    wing = [(135, 177), (153, 164), (178, 163), (229, 190), (264, 226),
            (327, 280), (313, 300), (292, 310), (251, 304), (197, 282),
            (161, 256), (141, 228), (132, 202)]
    if courier:
        wing = [(121, 198), (133, 178), (159, 160), (186, 161), (229, 195),
                (291, 246), (324, 277), (314, 300), (278, 306), (232, 293),
                (187, 273), (150, 246), (129, 237)]
    feathers = [(207, 263), (274, 268), (315, 301), (397, 317), (395, 367),
                (300, 359), (245, 321), (229, 305)]
    fan = cut(im, wing)
    tail = _connected(cut(im, feathers), (312, 320))
    torso = cut(im, [(56, 121), (152, 123), (190, 158), (275, 264), (249, 316),
                     (184, 334), (107, 316), (49, 232)])
    torso = erase(erase(torso, wing), head)
    pad = _plumage(r.key == "pet_crow_shiny")
    pad.alpha_composite(torso)
    head = _connected(cut(im, head), eye)
    r.part("body", pad, (165, 243), z=2)
    r.part("head", head, neck, "body", 5)
    plume = _Sail(r, "tail", tail, (237, 287), (370, 346), 0, splits=(.5,))
    wings = (_Sail(r, "wing", ink(fan, 1), shoulder, (305, 293), 3),
             _Sail(r, "wing_far", _shade(fan, .66), shoulder, (305, 293), -1))
    beak = (22, 134 if courier else 146)
    lid = canvas()
    x, y = eye
    pen = ImageDraw.Draw(lid)
    pen.ellipse((x-10, y-9, x+10, y+9),
                "#b3aa9e" if r.key == "pet_crow_shiny" else "#4b3543")
    pen.arc((x-10, y-8, x+10, y+3), 5, 175, "#1b1012", 4)
    r.part("lid", lid, eye, "head", 6, visible=False)
    contacts = _contacts(body=pad, wing=fan, head=head, tail=tail)
    legs = [((166, 317), (145, 355)), ((217, 318), (206, 359))]
    if courier:
        legs = [((169, 316), (147, 354)), ((221, 317), (213, 359))]
    for i, (hip, ankle) in enumerate(legs):
        x, y = ankle
        shaft = cut(im, [(hip[0]-9, 315), (hip[0]+12, 315), (x+7, y+4), (x-7, y+4)])
        split = 180 if courier else 174
        left, right = (split, 260) if i else (93, split-1)
        foot = cut(im, [(left, y-10), (right, y-10), (right, 383), (left, 384)])
        foot = _connected(foot, ankle)
        r.part("leg_" + str(i), shaft, hip, z=-2-i)
        r.part("foot_" + str(i), foot, ankle, z=1-i)

    def pose(f):
        a, t = f.action, f.phase
        p = tau * t
        rest = smooth(f.sleep)
        fall = smooth((t - .08) / .68) if a == "death" else 0
        x = y = pitch = nod = flap = air = step = 0
        fan_angle = tip = display = shield = 0
        wing_flex = tail_flex = toe_y = roll = contact = reach = extend = 0
        if a == "idle":
            look = pulse(t, .08, .24, .42) - pulse(t, .56, .68, .86)
            nod = 11 * look + 3 * sin(p)
            tip = 7 * sin(p) - 6 * look
            y = 2 * sin(p)
            fan_angle = -3 * pulse(t, .47, .58, .81)
            tail_flex = -7 * look + 3 * sin(2*p)
        elif a == "walk":
            hop = gait(f, 2, .22, 47)
            u = hop.phase
            step, toe_y, roll = hop.step()
            y, pitch, nod, fan_angle, tip = _HOP(u)
            x = 12 * pulse(u, .15, .28, .44)
            air = smooth((u-.22)/.22) * smooth((1-u)/.26)
            extend = smooth((u-.48)/.51)
            wing_flex = _HOP(u-.095)[3] - fan_angle
            tail_flex = _HOP(u-.14)[4] - tip
        elif a == "run":
            flap, y, pitch = _BOUND(t)
            air = .5 + .5*flap
            _, _, heave, rock = _ROW(2*t)
            y += heave*flap
            pitch += rock
            nod = -.67 * pitch - 3 * flap
            tip = 14*flap - 1.3*rock
            tail_flex = _ROW(2*t-.17)[3] - rock
            toe_y = -.5 * abs(y)
        elif a in ("pick", "work"):
            x, y, pitch, nod, fan_angle = _PECK(t)
            tip = -.36 * _PECK(t-.055)[2] - 12 * pulse(t, 0, .18, .34)
            contact = smooth((t-.4)/.1) * smooth((.7-t)/.1)
            wing_flex = _PECK(t-.052)[4] - fan_angle
            tail_flex = 12 * ring(f.frame, 15, 1.25, .52) * smooth((1-t)/.15)
            lean = smooth((t-.2)/.28) * smooth((.82-t)/.24)
            x -= 13 * lean
            y += 15 * lean
            nod += .61*pitch
            pitch *= .49
        elif a == "attack":
            x, y, pitch, drive = _DIVE(t)
            x, y = .58*x, .19*y
            nod = -11 * drive + 9 * pulse(t, 0, .18, .31)
            reach = 16 * drive
            tip = -.75*pitch - 12*drive
            fan_angle = -65 * pulse(t, .11, .37, .78)
            wing_flex = -65 * pulse(t, .18, .44, .85) - fan_angle
            tail_flex = 13 * ring(f.frame, 10, 1.1, .65) * smooth((1-t)/.16)
        elif a == "cast":
            gather = pulse(t, 0, .21, .43)
            display = pulse(t, .17, .5, .91)
            x = -9 * display
            y = 12 * gather - 9 * display
            pitch = -9 * gather + 8 * display
            nod = -13 * gather + 18 * display - 14 * pulse(t, .51, .65, .81)
            tip = 11 * gather - 23 * display
            wing_flex = 88 * (display - pulse(t, .24, .57, .98))
        elif a == "guard":
            shield = smooth(t/.36) * smooth((1-t)/.3)
            press = pulse(t, .34, .5, .68)
            x = 13 * pulse(t, .5, .61, .77)
            y = 19 * shield + 8 * press
            pitch = -8 * shield
            nod = -17 * shield - 7 * press
            tip = -7 * shield
            wing_flex = -18 * pulse(t, 0, .21, .39) + 14 * pulse(t, .64, .8, 1)
        elif a == "hit":
            recoil = pulse(t, 0, .2, .86)
            x, y = 36 * recoil, -23 * recoil
            pitch, nod = 20 * recoil, 12 * recoil
            fan_angle = -50 * recoil
            tip = -18 * recoil
        elif a == "death":
            pitch, nod, tip = -43 * fall, -46 * fall, 35 * fall
            fan_angle = 33 * fall
        elif rest:
            y = 38 * rest
            pitch = -8 * rest
            nod = (-23 + 2 * sin(p)) * rest
            tip = 6 * rest
            fan_angle = (2 + sin(p)) * rest
        f.set("body", x, y, pitch)
        plume.set(f, tail_flex, angle=tip)
        f.set("head", dx=-reach, angle=nod)
        if contact:
            # Lock the beak through the pickup, while the chest continues
            # forward. A general work peck aims lower than a fruit pickup.
            bx, by = f.point("head", beak)
            tx, ty = (87, 312) if a == "pick" else (64, 331)
            x += (tx-bx)*contact
            y += (ty-by)*contact
            f.set("body", x, y, pitch)
        if a in ("attack", "pick", "cast"):
            f.markers["impact"] = f.point("head", beak)
        f.set("lid", visible=rest > .6 or fall > .45 or (a == "idle" and .69 <= t < .78))
        for far, wing_strip in enumerate(wings):
            phase = 2*t + .055*far
            sweep, breadth, _, _ = _ROW(phase)
            lag = .91 * (_ROW(phase-.093)[0] - sweep)
            fan = (-145 if far else -102) * display + (-47 if far else 78) * shield
            wing_strip.set(f, wing_flex + lag*flap, dx=-17 if far else 0,
                           angle=fan_angle + (sweep-22*far)*flap + fan,
                           sx=1 + (.32 - .12*far)*flap + .15*display - .27*shield,
                           sy=1 + (breadth-1)*flap + .34*display,
                           visible=not far or max(flap, display, shield) > .17)
        if fall:
            floor = max(f.point(name, point)[1] for name, point in contacts)
            f.set("body", x, y + (379 - floor) * fall, pitch)
        for i, (hip, ankle) in enumerate(legs):
            # Independent world-space ankle targets keep both feet planted
            # through the breast's pitch, including a deep peck.
            hx, hy = f.point("body", hip)
            if contact:
                # The ankle stays planted during a peck. The small buried
                # hip slides up the breast instead of sinking below the sole.
                hy = min(hy, ankle[1]-18)
            tx, ty = ankle
            tx = _mix(tx + step, hx + 19 + i*3 - 47*extend, air)
            ty = _mix(ty + toe_y, hy + 15 + 7*extend, air)
            dx, dy = ankle[0] - hip[0], ankle[1] - hip[1]
            if fall:
                # Curl the foot against the breast. Interpolating endpoints
                # through the hip would turn the shin inside out in one frame.
                axis = _mix(atan2(dy, dx), radians(305), fall)
                radius = hypot(dx, dy) * (1 - .46*sin(pi*fall) - .27*fall)
                tx, ty = hx + radius*cos(axis), hy + radius*sin(axis)
            length = hypot(tx-hx, ty-hy)
            width = min(1, length / hypot(dx, dy))
            height = sqrt(max(.01, length**2 - (dx*width)**2)) / dy
            angle = degrees(atan2(ty-hy, tx-hx) - atan2(dy*height, dx*width))
            f.set("leg_" + str(i), hx-hip[0], hy-hip[1], angle, width, height,
                  visible=rest < .87)
            f.set("foot_" + str(i), tx-ankle[0], ty-ankle[1],
                  23*air - 79*fall + .45*roll, 1 - .18*air)

    return pose


def build(r):
    rig = {"bee": _bee, "cave_bat": _bat, "crow": _crow}.get(r.species, _butterfly)
    pose = rig(r, ImageOps.mirror(r.image))
    if r.species != "butterfly":
        r.action("cast", pose)
        r.action("guard", pose)
    return pose
