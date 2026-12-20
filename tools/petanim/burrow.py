"""Side-view small gatherers: rabbit bound, mole rake and otter dive."""
from math import cos, radians, sin, tau

from PIL import Image, ImageDraw, ImageEnhance, ImageOps

from .core import canvas, compose, cut, erase, ink, inverse, joint, pulse, smooth, transform
from .deform import Ribbon
from .dynamics import gait, ring
from .mechanics import Path


def facings(species):
    return 2


def build(r):
    pose = {"rabbit": _rabbit, "mole": _mole, "otter": _otter}[r.species](r)
    r.action("cast", pose)
    r.action("guard", pose)
    return pose


class _Motion:
    def __init__(self, f):
        t = self.t = f.phase
        self.gait = f.action in ("walk", "run")
        self.wind = self.contact = self.release = 0
        if f.action in ("attack", "work", "pick", "dig", "mine", "fish"):
            self.wind = pulse(t, 0, .28, .49)
            self.contact = pulse(t, .31, .5, .78)
            self.release = pulse(t, .53, .76, .99)
        self.hit = pulse(t, 0, .21, .8) if f.action in ("hit", "death") else 0
        self.fall = smooth((t-.12)/.65) if f.action == "death" else 0
        self.rest = f.sleep
        self.wave = sin(tau*t) if f.action in ("idle", "sleep_loop", "fish_wait") else 0
        self.cast = pulse(t, .28, .5, .87) if f.action == "cast" else 0
        self.guard = pulse(t, .08, .5, .96) if f.action == "guard" else 0
        self.curl = pulse(t, 0, .27, .5) if f.action == "cast" else 0
        if (self.rest > .49 or self.hit > .79 or self.fall > .4
                or f.action == "idle" and .63 <= t < .74):
            f.show("lid")


def _lid(r, pos, radius, color):
    x, y = pos
    shape = canvas()
    draw = ImageDraw.Draw(shape)
    draw.ellipse((x-radius, y-radius, x+radius, y+radius), fill=color)
    draw.arc((x-radius, y-radius, x+radius, y+radius*.5), 5, 175, fill="#231816", width=3)
    r.part("lid", shape, pos, "head", 8, visible=False)


def _behind(im):
    return ImageEnhance.Brightness(im).enhance(.77)


def _flex(f, spine, pivot, dx, dy, tilt, stretch, haunch):
    """The neck carries the head rigidly; the back bows between shoulder and hip."""
    matrix = joint(pivot, dx, dy, tilt, 1, 1)
    columns = []
    for i, cell in enumerate(spine.bind):
        k = max(0, (i-1) / (len(spine.bind)-2))
        columns.append(tuple(transform(matrix, (x + k*stretch, y + k*haunch)) for x,y in cell))
    spine.deform(f, columns)


def _step(clock, phase):
    """Keep the full stance velocity. Fold excess horizontal travel into the air arc."""
    x, y, roll = clock.step(phase)
    t = (clock.phase + phase) % 1
    if t > clock.duty:
        u = (t-clock.duty)/(1-clock.duty)
        edge = clock.travel * clock.duty * .5
        overshoot = min(10, .05*clock.travel*(1-clock.duty))
        if u < .1 or u > .9:
            k = min(u, 1-u)*10
            x = (1 if u < .5 else -1)*(edge + overshoot*k*(2-k))
        else:
            x = (edge + overshoot)*(1-2*smooth((u-.1)/.8))
    return x, y, roll


def _plant(f, pad, toe, x, y, roll):
    """Place a sole in ground space, independently of its turning shoulder."""
    f.place(pad, joint(toe, x-toe[0], y-toe[1], roll, 1, 1))


_BOUND = Path((0, -9, 2, -11, -6, -11), (.15, 5, 13, -5, -21, -3),
              (.28, 14, 7, 5, -10, -1), (.45, -4, -4, 10, 8, 3),
              (.65, -9, -9, 1, 19, 5), (.85, -13, -3, -9, 8, -7), period=1)
_EAR = Path((0, 7), (.14, -14), (.32, -7), (.49, 22),
            (.69, 37), (.85, 28), period=1)


def _hop(f, spine, a):
    running = f.action == "run"
    duty = .124 if running else .283
    clock = gait(f, 2, duty, 50 if running else 32)
    t = clock.phase
    # Forefeet catch the body. Hindfeet overtake, load the haunch and push off.
    delay = duty - .04
    takeoff = delay + duty + .024
    air = max(0, (t-takeoff) / (1-takeoff))
    flight = 4 * air * (1-air)
    height = (60 if running else 30) * flight
    key = .45*t/takeoff if t <= takeoff else .45 + .55*air
    dx, dy, pitch, stretch, haunch = _BOUND(key)
    _flex(f, spine, (213, 296), dx, dy-height, pitch, stretch, haunch)
    f.set("head", dx=-4*flight, dy=4*ring(12*t, 0), angle=-.56*pitch - 8*flight)
    for i, name in enumerate(("far", "near")):
        root = _EAR(key-.035*i)[0]
        tip = _EAR(key-.10-.035*i)[0]
        f.set(name, angle=root*(.89 if i else 1.05))
        f.set(name+"_tip", angle=.76*(tip-root) + 6*ring(t*12, .1+i*.35))
    f.set("tail", angle=-19*pitch/10 + 13*ring(12*t, 0))
    for index, (upper, pad, hip, ankle, toe) in enumerate(a):
        rear, far = index >= 2, index % 2
        x,y,roll = _step(clock, -(delay if rear else 0)-.024*far)
        lift = height + (-y) * (.53 if rear else .77)
        kick = pulse(key,.45,.61,.86) if rear else 0
        angle = .4*roll - 47*kick if rear else .47*roll
        shoe = joint(toe, x+23*kick, 379-lift-toe[1]-3*rear, angle, 1, 1)
        socket = f.point("body_strip1_1" if rear else "body", hip)
        end = transform(shoe, ankle)
        if rear:
            # The shank folds across the haunch. Do not rotate the entire
            # thigh (and its satchel) through the angle swept by the ankle.
            knee = (hip[0] + 6, hip[1] + 11)
            outer = (.56 * end[0] + .44 * (socket[0]+19), end[1]-4)
            f.fit(upper, hip, ankle, socket, outer)
            folded = (socket[0]+6+.35*(end[0]-socket[0]-19), socket[1]+11)
            f.fit("far_hock" if far else "hock", knee, ankle, folded, end)
        else:
            f.fit(upper, hip, ankle, socket, end)
        f.place(pad, shoe)


def _floor(r, *parts):
    """Sample each narrow column once to project the actual ink, not its box."""
    contours = {}
    for name in parts:
        p = r.parts[name]
        alpha = p.image.getchannel("A").point(lambda a: 255 if a >= 64 else 0)
        x0, y0 = p.center[0]-alpha.width/2, p.center[1]-alpha.height/2
        edge = []
        for x in range(0, alpha.width, 3):
            box = alpha.crop((x, 0, x+3, alpha.height)).getbbox()
            if box:
                edge.extend((x0+x+1, y0+y) for y in (box[1], box[3]))
        contours[name] = edge

    def floor_y(f):
        floor = []
        for name, edge in contours.items():
            _, b, _, d, _, ty = f.matrix(name)
            floor.append(max(b*x + d*y + ty for x, y in edge))
        return max(floor)
    return floor_y


def _support(r, *parts):
    bottom = _floor(r,*parts)
    def seat(f, lift=0):
        if f.sleep or f.action == "death":
            return
        correction = 380-bottom(f)-lift
        for name, part in r.parts.items():
            if not part.parent:
                f.offset(name, dy=correction)

    return seat


def _rabbit(r):
    im = ImageOps.mirror(r.image)
    plain = r.key == "pet_rabbit"
    front = [(154, 254), (173, 245), (212, 268), (226, 302), (226, 324),
             (189, 362), (167, 362), (189, 321), (165, 296)]
    rear = [(212, 279), (236, 242), (274, 248), (296, 282), (296, 324),
            (283, 364), (258, 362), (227, 343)]
    toes = [(195, 358), (207, 352), (241, 351), (281, 362), (284, 378), (195, 386)]
    puff = [(294, 247), (346, 252), (342, 369), (281, 366), (295, 307)]
    skull = [(53, 143), (96, 124), (141, 121), (159, 111), (186, 116), (245, 86),
             (275, 114), (255, 173), (183, 187), (160, 228), (103, 264), (60, 240)]
    near = [(141, 138), (161, 83), (175, 56), (257, 9), (245, 75), (178, 140)]
    far = [(82, 137), (79, 38), (176, 9), (162, 68), (128, 133)]
    wrap = [(109, 231), (161, 202), (173, 166), (234, 153), (311, 202), (298, 286),
            (265, 318), (240, 337), (219, 315), (157, 308), (145, 301), (106, 303)]
    torso = canvas()
    pen = ImageDraw.Draw(torso)
    pen.ellipse((201, 233, 297, 334), fill=im.getpixel((254, 226)), outline="#2b201a", width=3)
    for n in range(6):
        pen.line((276+n*3, 292-n*3, 279+n*3, 307-n*4), "#624637", 1)
    torso.alpha_composite(cut(im, wrap))
    spine = Ribbon(r, "body", torso, (101, 201, 316), 145, 343)
    r.part("head", ink(cut(im, skull), 1), (161, 210), "body", 4)
    for name, ear, base, joint_xy in (("near",near,(157,133),(194,77)), ("far",far,(111,131),(128,77))):
        shape = ink(cut(im, ear), 1)
        root = cut(shape, [(64, 67), (275, 67), (275, 163), (64, 163)])
        tip = cut(shape, [(64, 0), (275, 0), (275, 88), (64, 88)])
        r.part(name, root, base, "head", 1)
        r.part(name+"_tip", tip, joint_xy, name, 2)
    cotton = canvas()
    ImageDraw.Draw(cotton).ellipse((270, 274, 312, 345), fill=im.getpixel((305, 305)),
                                   outline="#2c221b", width=2)
    cotton.alpha_composite(cut(im, puff))
    r.part("tail", ink(cotton, 1), (289, 311), "body_strip1_1", -2)
    haunch = ink(cut(im, rear), 1)
    # Keep the donor's ankle overlap beneath the paw as it rolls during flight.
    shank = ink(cut(im, [(236, 279), (265, 278), (287, 314), (280, 369),
                         (254, 365), (240, 332)]), 1)
    heel = ink(cut(im, toes), 1)
    paw = ink(cut(im, front), 1)
    tip = ink(cut(im, [(164, 355), (176, 345), (201, 342), (194, 370),
                       (183, 376), (155, 375)]), 1)
    legs = []
    for part, end, limb, pad, socket, joint_xy, sole, backshift in (
            ("paw","toes",paw,tip,(171,263),(183,353),(172,374),-22),
            ("thigh","foot",haunch,heel,(250,270),(269,358),(237,380),-27)):
        for i in (0, 1):
            dx = backshift*i
            prefix = "far_" if i else ""
            hip = (socket[0]+dx, socket[1])
            ankle = (joint_xy[0]+dx, joint_xy[1])
            toe = (sole[0]+dx, sole[1])
            name, last = prefix+part, prefix+end
            parent = "body" if part=="paw" else "body_strip1_1"
            z = -5 if i else 3 if part=="paw" else 2
            r.part(name, _behind(limb) if i else limb, hip, parent, z, x=dx)
            if part == "thigh":
                r.part(prefix+"hock", _behind(shank) if i else shank,
                       (hip[0]+6,hip[1]+11), name, z-.25, x=dx)
            r.part(last, _behind(pad) if i else pad, ankle, name, z+.1, x=dx)
            legs.append((name, last, hip, ankle, toe))
    _lid(r, (136, 185) if plain else (132, 194), 21, im.getpixel((167, 204)))
    seat = _support(r, "toes", "far_toes", "foot", "far_foot")

    def pose(f):
        m = _Motion(f)
        if m.gait:
            _hop(f, spine, legs)
            return
        t, wind = m.t, m.wind
        attack = m.contact if f.action == "attack" else 0
        nose = m.contact - attack
        dx = 15*wind - 53*attack - 18*nose + 18*m.hit
        dy = 44*m.rest
        tilt = 7*wind - 18*nose + 12*m.hit + 87*m.fall
        f.set("head", -14*m.contact, 8*m.rest + 19*nose + 4*m.wave,
              4*m.wave - 35*nose + 7*m.release - 11*m.rest)
        twitch = pulse(t, .12, .23, .36) if f.action == "idle" else 0
        f.set("far", angle=12*twitch + 18*m.hit + 48*m.rest + 22*nose)
        f.set("near", angle=-16*twitch + 14*m.hit + 40*m.rest + 29*nose)
        f.set("tail", angle=8*m.wave + 21*m.contact)
        for i, prefix in enumerate(("", "far_")):
            f.set(prefix+"thigh", angle=7*wind - (18-i*7)*attack)
            f.set(prefix+"foot", angle=11*attack)
        for i, part in enumerate(("paw", "far_paw")):
            f.set(part, -12*m.contact, 17*m.rest, (54-11*i)*attack + 35*nose + 29*m.rest)
        if m.fall:
            # The ears trail the roll while the legs fold against the belly.
            f.offset("head", angle=-24*m.fall)
            for i, prefix in enumerate(("", "far_")):
                f.offset("near" if not i else "far", angle=(34+8*i)*m.fall)
                f.offset(prefix+"paw", angle=38*m.fall)
                f.offset(prefix+"thigh", angle=-22*m.fall)
                f.offset(prefix+"hock", angle=35*m.fall)
        if f.action in ("cast", "guard"):
            tilt = 7*m.cast - 6*m.guard - 5*m.curl
            f.set("head", 8*m.guard, 14*m.guard, 13*m.cast - 16*m.guard - 8*m.curl)
            f.set("near", angle=39*m.guard + 24*m.cast - 11*m.curl)
            f.set("far", angle=56*m.guard - 28*m.cast + 13*m.curl)
            f.set("paw", angle=80*m.cast + 36*m.guard - 9*m.curl)
            f.set("far_paw", angle=56*m.cast + 25*m.guard)
            f.set("tail", angle=-21*m.cast + 22*m.guard)
        flex = -5*m.wave + 13*wind - 7*m.release
        _flex(f, spine, (213,296), dx, dy, tilt, flex, 5*m.wave + 9*nose)
        delayed = pulse(t, .19, .31, .42) if f.action == "idle" else 0
        f.set("near_tip", angle=11*(twitch-delayed) - 8*m.contact + 9*m.release)
        f.set("far_tip", angle=8*(delayed-twitch) - 12*m.contact + 7*m.release)
        seat(f, 21*attack + 23*m.cast)

    return pose


# One stroke: unload, cock, rake across the face, bury the claws, pull and flick.
_RAKE = Path((0,0,0,0), (4,-.08,4,-9), (8,.11,30,7), (11,.49,53,25),
             (13,.83,46,31), (15,1,8,15), (17,1,8,15), (19,.68,9,3),
             (21,.17,0,-6), (23,-.16,13,-18), (26,-.07,8,-8))
_SHOULDER = Path((0,0,0,0,0), (4,7,5,-3,8), (9,14,-7,7,-3), (12,1,-16,3,4),
                 (15,-36,3,-7,20), (17,-40,7,-9,15), (21,-9,-3,2,-9), (25,6,2,1,-4))


def _sleeve(color, shade, edge):
    im = canvas()
    pen = ImageDraw.Draw(im)
    pen.polygon([(108,96),(120,84),(139,81),(154,91),(160,113),(145,151),
                 (139,165),(133,162),(128,170),(103,162),(93,143),(99,124)],
                fill=color, outline=edge, width=3)
    for i in range(8):
        x = 103+i*6
        pen.line((x,115-i*2,x-5,129-i*2,x-4,121-i*2,x-11,141-i*2),shade,2)
    pen.arc((101,89,153,138),202,303,shade,3)
    return im


# Cycles, duty, and additive phases in fore/far/rear/back-foot order. Each
# six-exposure running stride has two diagonal contacts, 0-1 and 3-4, with
# a flight exposure between them. The forepaw catches just before the heel.
MOLE_WALK = (2, .265, (0, .5, .54, 1.04))
MOLE_RUN = (3, .20, (.025, .525, .508, 1.008))


def _mole(r):
    im = ImageOps.mirror(r.image)
    plain = r.key == "pet_mole"
    light = r.key.endswith("shiny")
    fur, shade = ("#c8ab90","#805d49") if light else ("#352737","#674754")
    if plain:
        fur,shade = "#241e2c","#554050"
    edge = "#2b1c1a" if light else "#1a1116"
    body = canvas()
    if plain:
        head = [(46,238),(104,221),(111,198),(186,189),(197,235),
                (184,254),(184,300),(117,313),(75,303),(52,280)]
        nose = [(13,211),(62,211),(69,243),(62,268),(65,296),(12,294)]
        coat = [(106,273),(141,212),(234,209),(270,253),(274,277),
                (283,288),(278,296),(251,301),(224,316),(186,305),(143,316)]
        ImageDraw.Draw(body).ellipse((115,247,273,329),fill="#211925",outline=edge,width=3)
        shape = cut(im, [(137,342),(147,327),(194,305),(234,315),(228,324),(208,332),(156,343)])
        hand = canvas()
        pen = ImageDraw.Draw(hand)
        pen.ellipse((156,306,219,334),fill="#a65d60",outline=edge,width=3)
        hand.alpha_composite(shape)
        for i in range(3):
            x,y = 163+i*13,323+i*3
            pen.polygon([(x,y),(x+7,y+4),(x+3,y+11),(x-16,y+19),(x-9,y+5)],
                        fill="#cab896",outline=edge,width=2)
        palm, nail = (190,321), (148,342)
        backfoot = hand
        hip, anchor = (244,308), (170,289)
        eye, snout, neck = (120,274),(48,253),(170,263)
        columns, base = (103,192,288), 29
    else:
        head = [(49,221),(89,210),(124,158),(220,163),(220,217),(217,264),
                (192,290),(164,310),(114,300),(69,275)]
        nose = [(16,184),(72,207),(75,241),(60,277),(14,284)]
        coat = [(117,231),(205,188),(304,185),(386,216),(396,330),
                (366,342),(312,345),(274,334),(241,317),(153,314),(132,283)]
        ImageDraw.Draw(body).ellipse((119,225,338,341),fill=fur,outline=edge,width=3)
        hand = cut(im, [(183,352),(197,333),(214,316),(246,324),(257,343),
                       (250,364),(231,372),(217,389),(175,384)])
        palm, nail = (224,344),(186,374)
        backfoot = cut(im, [(262,356),(278,339),(309,330),(324,350),(300,377),(270,373)])
        hip, anchor = (299,340), (217,291)
        eye, snout, neck = (130,261),(51,245),(170,263)
        columns, base = (110,230,390), 0

    if light:
        im = erase(im, [(305,209),(339,199),(342,239),(311,232)])
        im = erase(im, [(69,195),(92,195),(92,223),(69,223)])
    body.alpha_composite(cut(im, coat))
    spine = Ribbon(r, "body", ink(body,1), columns, 177, 357)
    r.part("head", ink(cut(im, head),1), neck, "body", 3)
    r.part("nose", ink(cut(im, nose),1), snout, "head", 5)
    _lid(r, eye, 8 if plain else 10, im.getpixel((147, eye[1])))
    arm = _sleeve(fur,shade,edge)
    for i,name in enumerate(("fore","far")):
        r.part(name+"_arm",_behind(arm) if i else arm,(131,99),z=-5 if i else 4.5)
        r.part(name,ink(_behind(hand) if i else hand,1),palm,z=-4 if i else 6)
        rear = "back_foot" if i else "rear"
        r.part(rear,ink(_behind(backfoot) if i else backfoot,1),palm if plain else hip,z=-6 if i else -3)
        r.part(rear+"_leg",_behind(arm),(131,99),z=-7 if i else -4)
    if not plain:
        lamp = cut(im,[(150,311),(169,303),(184,315),(181,342),(186,365),
                      (160,381),(142,368),(142,335)])
        r.part("lamp",ink(lamp,1),(166,310),"body",4)
    for i, size in enumerate((10,7,9,6)):
        chip = Image.new("RGBA",(24,24))
        pen = ImageDraw.Draw(chip)
        pen.polygon([(12-size,12),(9,12-size),(12+size,9),(15,12+size),(9,12+size)],
                    fill="#905e40" if i%2 else "#724637",outline="#2d1c18",width=2)
        pen.line((9,14-size,15,10),"#bf9864",2)
        r.part("grit_"+str(i),chip,(12,12),z=9,visible=False)

    def pose(f):
        m = _Motion(f)
        digging = f.action in ("work","mine","dig")
        jab = m.contact if f.action == "attack" else 0
        run = f.action == "run"
        cycles, duty, offsets = MOLE_RUN if run else MOLE_WALK
        clock = gait(f,cycles,duty,28 if run else 18) if m.gait else None
        beat = clock.phase if clock else 0
        # Load the shoulder after touchdown, then clear both paws at push-off.
        shift = sin(tau*(beat-.125 if run else beat))
        bob = -10*shift*shift if run else -6*abs(shift)
        anticipation = pulse(m.t,.04,.21,.43) if digging else 0
        dx, dy, pitch, flex = _SHOULDER(30*m.t) if digging else (0,0,0,0)
        dx += -44*jab + 15*m.hit + 8*m.curl + 8*m.guard
        dy += base + bob + 3*m.wave - 7*m.cast + 7*m.guard + 13*m.rest + 35*m.fall
        pitch += 3*shift - 6*jab + 13*m.hit - 24*m.fall - 4*m.guard
        rip = ring(30*m.t,15,1.5,.44) if digging else 0
        _flex(f,spine,(218,306),dx,dy,pitch,flex+6*shift-36*m.fall,6*shift-3*m.wave+6*rip-15*m.fall)
        f.set("head", -13*jab-7*m.cast, 2*m.wave+3*shift+3*rip,
              2*m.wave-3*shift-3*anticipation+5*m.release-6*m.rest+17*m.cast-9*m.guard-30*m.fall)
        sniff = sin(2*tau*m.t) if f.action not in ("frozen","death") else 0
        if f.action=="idle":
            listen = pulse(m.t,.03,.31,.67)
            f.offset("head",dy=-6*listen,angle=9*listen)
            sniff += 1.5*pulse(m.t,.17,.25,.32) - .8*pulse(m.t,.31,.39,.5)
        f.set("nose", -4*sniff,2*sniff,9*sniff+16*m.contact-12*m.release+9*rip,
              sx=1+.12*m.cast,sy=1+.09*sniff-.14*m.guard)
        if not plain:
            f.set("lamp",angle=14*shift-19*m.wind+26*m.contact
                  -21*m.release+24*rip+14*m.cast, sy=.85)

        for i, name in enumerate(("fore","far")):
            rear = "back_foot" if i else "rear"
            x,y,angle = _step(clock,offsets[i+2]) if clock else (0,0,0)
            backpad = palm if plain else hip
            heel_y = 355 if plain else 351
            heel = (hip[0]+x-39*i,heel_y+y)
            # Keep the near hip inside the base form's shorter coat in flight.
            track = hip[0]-26*i - (9 if run and plain and not i else 0)
            thigh = f.point("body_strip1_1",(track+(.70 if run else .45)*x,hip[1]-54))
            back = joint(backpad,heel[0]-backpad[0],heel[1]-backpad[1],
                         angle*(.38 if run else .52),.72 if plain else 1,.84 if plain else 1)
            if m.fall or m.rest:
                back = compose(f.matrix("body_strip1_1"),joint(backpad,heel[0]-backpad[0],
                               heel[1]-backpad[1]-base-14*m.rest-19*m.fall,-36*m.fall,.72 if plain else 1,.84 if plain else 1))
                heel = transform(back,backpad)
            f.place(rear,back)
            # The short base heel needs the sleeve tucked inside its sole.
            f.fit(rear+"_leg",(131,99),(120,154 if run and plain else 152),thigh,heel,.78)
            x,y,angle = _step(clock,offsets[i]) if clock else (0,0,0)
            if run:
                angle *= .72
            wrist_x = palm[0] - i*(64 if plain else 82)
            wrist_y = 351 if plain else 343
            if digging:
                # The far paw clears debris first and becomes the brace at impact.
                if i:
                    amount = .65*anticipation - .27*pulse(m.t,.21,.40,.66)
                    lift = 31*pulse(m.t,0,.12,.24) + 24*pulse(m.t,.62,.79,.99)
                    roll = 21*anticipation-19*pulse(m.t,.2,.33,.58)
                else:
                    amount, lift, roll = _RAKE(30*m.t)
                x += (62-wrist_x)*amount
                y -= lift+max(0,-roll*.39)
                angle += roll
            x -= (41-15*i)*jab + 28*m.cast + (59-27*i)*m.guard
            y -= (25+10*i)*jab + (32-17*i)*m.guard + 32*m.cast
            angle += 26*m.cast + 36*m.guard + 14*jab
            at = (wrist_x+x,wrist_y+y)
            pad = joint(palm,at[0]-palm[0],at[1]-palm[1],angle,1,1)
            shoulder = f.point("body", (anchor[0]-i*46,anchor[1]))
            span = max(15,min(83,shoulder[0]-at[0]+27))
            if run:
                # Slide the buried scapula with the paw instead of swivelling
                # the short arm through the whole 91-texel support interval.
                span = 27 + .46*(span-27)
            shelf = max(0,min(28,(span-29)*.54)) if digging else 0
            upper = (at[0]+span,min(at[1]-18+shelf,shoulder[1]+7))
            if m.fall or m.rest:
                pad = compose(f.matrix("body"),joint(palm,at[0]-palm[0]+13*m.rest+30*m.fall,
                            at[1]-palm[1]-base-17*m.rest-20*m.fall,-17*m.rest-32*m.fall,1,1))
                at = transform(pad,palm)
                upper = f.point("body",(anchor[0]-i*46+28,anchor[1]))
            f.place(name,pad)
            f.fit(name+"_arm",(131,99),(120,152),upper,at)
            if plain and not i and digging:
                f.z[name+"_arm"] = 2
        if digging:
            tip = transform(joint(palm,62-palm[0],(343 if plain else 335)-palm[1],15,1,1),nail)
            f.markers["impact"] = tip
            for i, name in enumerate(("grit_0","grit_1","grit_2","grit_3")):
                u = (30*m.t-15-.77*i)/(9+i*.65)
                if 0 <= u < 1:
                    size = (1-.6*u) * smooth((1-u)/.21)
                    x = tip[0]+(107,-61,195,286)[i]*u
                    y = tip[1]+(367-tip[1])*u-(94,64,143,101)[i]*4*u*(1-u)
                    f.set(name,x-12,y-12,(110+i*59)*u,max(.2,size),max(.2,size),True)
        elif jab:
            f.markers["impact"] = f.point("nose",snout)
    return pose


# A trot shares support diagonally; the gallop gathers the rear feet, then
# sends the shoulder forward. Tail and head read different phases of this curve.
_SWIM = Path((0, -6, 2, -5, 9), (.16, 4, 8, 0, -7), (.34, 9, 2, 6, -19),
             (.55, 1, -5, 8, -7), (.75, -11, -10, 0, 12), (.9, -10, -3, -4, 16), period=1)
# Grip translation, pole pitch, bend of the upper cane, line angle and payout.
_FISH = Path((0,-9,4,-61,-5,0,116), (3,-3,-4,-51,-2,14,95),
             (7,-26,-21,-23,-16,-36,74), (9,-33,-29,-15,1,-83,77),
             (12,-24,-24,-37,20,-65,99), (15,-17,4,-63,5,-9,118),
             (18,-14,7,-66,-7,-3,129), (20,-11,7,-67,-9,0,119),
             (23,4,-12,-49,-12,13,96), (26,0,-4,-55,1,10,106))
_WAIT = Path((0,0,0), (5,1,-1), (9,0,0), (11,2,-3), (13,-2,1),
             (15,1,-1), (18,0,0), (21,-1,1), period=24)
_FISH_BODY = Path((0,0,0,0), (4,2,4,-3), (8,9,-2,8), (10,7,-6,7),
                  (15,-11,2,-9), (18,-12,4,-11), (20,-15,6,-12),
                  (23,5,-7,8), (26,4,-1,3))


def _along(start, angle, distance):
    a = radians(angle)
    return start[0]+sin(a)*distance, start[1]-cos(a)*distance


def _fishing_kit(r):
    """Two tapered sections of cane plus a jointed cord; one hook, no baked catch."""
    for name, width, height in (("pole",15,155),("cane_tip",9,62)):
        im = Image.new("RGBA",(28,height))
        d = ImageDraw.Draw(im)
        w = width//2
        d.polygon([(14-w+2,1),(14+w-2,1),(14+w,height-3),
                   (14,height-1),(14-w,height-3)],fill="#a76b3e",outline="#291c18",width=2)
        d.line((14-w+4,5,14-w+2,height-5),"#d6b473",2)
        for y in range(7,height-3,32):
            d.rounded_rectangle((12-w,y-4,16+w,y+3),radius=2,fill="#bf9959",
                                outline="#231713",width=2)
        if name=="pole":
            for y in range(height-45,height-3,5):
                d.line((13-w,y,15+w,y-4),"#42291d",4)
                d.line((13-w,y-1,15+w,y-5),"#bd9053",2)
        r.part(name,im,(14,116 if name=="pole" else 59),z=6.5)
    cord = Image.new("RGBA",(5,74))
    d = ImageDraw.Draw(cord)
    d.line((2,0,2,73),"#312421",4)
    d.line((1,0,1,73),"#ba9b61",1)
    r.part("line",cord,(2,1),z=6.5)
    r.part("leader",cord,(2,1),z=6.5)
    float_im = Image.new("RGBA",(26,57))
    d = ImageDraw.Draw(float_im)
    d.line((13,0,13,47),"#32221b",3)
    d.ellipse((2,4,24,29),fill="#d2c8a1",outline="#251c16",width=3)
    d.chord((3,6,23,27),0,180,fill="#a34433",outline="#261a14",width=2)
    d.line((8,13,11,8),"#eee2ae",2)
    d.arc((4,37,15,54),0,204,fill="#231b19",width=3)
    r.part("float",float_im,(13,4),z=6.5)


def _rod(f, grip, pitch, whip, angle, length, wet, sink):
    tip = _along(grip,pitch,112)
    end = _along(tip,pitch+whip,55)
    f.fit("pole",(14,116),(14,4),grip,tip)
    f.fit("cane_tip",(14,59),(14,4),tip,end)
    # Keep the hook clear of the ground during the wind-up. On the cast,
    # the float settles on the water while the tip continues to flex.
    drop = min(length, max(20, (323-end[1])/max(.1,cos(radians(angle)))))
    bob = _along(end,180-angle,drop)
    if wet:
        bob = (bob[0]*(1-wet)-71*wet, bob[1]*(1-wet)+(325+sink)*wet)
        f.markers["impact"] = bob
    mid = (.5*(end[0]+bob[0])+sin(radians(angle))*11+wet*5,
           .5*(end[1]+bob[1])+min(14,abs(angle)*.15))
    f.fit("line",(2,1),(2,73),end,mid)
    f.fit("leader",(2,1),(2,73),mid,bob)
    f.place("float",joint((13,4),bob[0]-13,bob[1]-4,-angle*.38,1,1))


def _otter_limbs(skin):
    leg, paw = canvas(), canvas()
    d = ImageDraw.Draw(leg)
    d.ellipse((95,78,144,124),fill=skin,outline="#251b1d",width=3)
    d.polygon([(96,104),(144,103),(147,126),(140,139),(125,167),(99,164),
               (109,141),(98,130)],fill=skin)
    d.line((96,103,98,128,109,141,99,164),"#29171b",3)
    d.line((144,103,147,126,140,139,125,167),"#28171b",3)
    d.polygon([(98,108),(108,131),(113,137),(105,161),(116,159),(128,131),(115,124)],
              fill="#967259" if skin=="#cdb59a" else "#302334")
    for i in range(6):
        x=99+4*i
        d.arc((x,84+i*2,x+22,147-i*4),133,221,"#312127",1)
        d.line((129+i*2,123-3*i,117+i*2,152-3*i),"#9e785f",1)
        d.arc((102,86+i*2,138,124+i*3),206,293,"#b38d6b",1)
    d.line((101,128,111,136,118,136),"#3e2e29",2)
    d = ImageDraw.Draw(paw)
    d.ellipse((80,137,128,163),fill=skin,outline="#261a17",width=3)
    d.ellipse((102,122,129,157),fill=skin)
    for i in range(3):
        x=82+i*9
        d.arc((x,143,x+16,165),90,226,"#23181b",3)
        d.line((x+4,153,x+7,149),"#be9881",1)
    return leg,paw


def _chest(im, coat, plain, fisher, skin):
    """Continue the pale throat into the belly beneath the folded paws."""
    body = cut(im,coat)
    if fisher:
        mask = [(96,239),(175,207),(209,229),(192,276),(161,286),(157,317),(123,319),(103,274)]
        throat = [(159,180),(151,217),(125,257),(119,289),(123,317),(157,341)]
        width = 64
    else:
        top = 237 if plain else 187
        mask = [(48,top+8),(113,top-5),(153,top-11),(156,top+32),
                (104,top+54),(44,top+44)]
        throat = [(111,top-49),(93,top-10),(73,top+22),(66,top+54),(73,top+78)]
        width = 80
    patch = canvas()
    draw = ImageDraw.Draw(patch)
    draw.polygon(throat+[(throat[-1][0]+width,throat[-1][1]),
                        (throat[0][0]+width,throat[0][1])],fill=skin)
    cream = "#c8b299" if skin!="#cdb59a" else "#dbcdb1"
    draw.polygon(throat+[(x+27,y+9) for x,y in reversed(throat)],fill=cream)
    draw.line(throat,fill="#2b1d1c",width=3)
    for i in range(8):
        x,y = throat[2]
        draw.line((x+24+i*3,y+3*i,x+18+i*3,y+3*i+12),"#86634e",1)
    result = cut(patch,mask,3)
    result.alpha_composite(erase(body,mask,1))
    return result


def _otter_art(r):
    im = ImageOps.mirror(r.image)
    plain = r.key == "pet_otter"
    fisher = r.key.endswith("pond_fisher")
    if fisher:
        crown = [(75,97),(192,76),(247,86),(231,172),(211,181),(158,181),(131,199),(87,171),(72,157)]
        coat = [(139,167),(223,153),(218,211),(237,239),(254,262),(273,277),
                (272,327),(238,358),(160,363),(121,337),(116,287),(129,234)]
        neck, shoulder, eye = (169,173),(185,235),(121,144)
        heels, tail, pivot = (158,226),257,(212,294)
        skin = "#65453b"
    elif plain:
        crown = [(12,84),(206,75),(197,149),(156,168),(119,202),(35,190)]
        coat = [(95,162),(173,150),(193,238),(257,277),(252,337),
                (214,362),(102,361),(57,331),(62,266)]
        neck, shoulder, eye = (127,165),(125,239),(68,135)
        heels, tail, pivot = (114,200),235,(170,289)
        skin = "#43353d"
    else:
        crown = [(14,11),(234,10),(202,119),(152,130),(105,166),(36,137)]
        coat = [(87,113),(194,96),(204,182),(307,215),(305,302),
                (239,363),(101,362),(53,329),(66,226)]
        neck, shoulder, eye = (131,121),(139,192),(76,102)
        heels, tail, pivot = (118,211),245,(176,279)
        skin = "#cdb59a" if r.key.endswith("shiny") else "#533b3f"
    return im, plain, fisher, crown, coat, neck, shoulder, eye, heels, tail, pivot, skin


def _otter(r):
    im,plain,fisher,crown,coat,neck,shoulder,eye,heels,tail,pivot,skin = _otter_art(r)
    if r.key.endswith("shiny"):
        im = erase(im,[(191,60),(221,60),(221,110),(194,110)])
    body = _chest(im,coat,plain,fisher,skin)
    stations = (97,184,293) if fisher else (44,141,310)
    spine = Ribbon(r,"body",ink(body,1),stations,84,369)
    if fisher:
        bag = ink(cut(im,[(224,205),(266,190),(308,211),(318,305),(275,301),
                           (263,267),(210,252),(207,218)]),1)
        r.part("basket",bag,(237,223),"body_strip1_1",4)
    r.part("head",ink(cut(im,crown),1),neck,"body",6)
    _lid(r,eye,8,skin)
    tail_art = cut(im,[(tail-9,322),(tail+38,318),(386,309),(390,367),(tail-11,358)])
    plume = Ribbon(r,"tail",ink(tail_art,1),(tail-14,tail+47,386),304,370)
    for name,_,_ in plume.triangles:
        r.parts[name].z -= 8
    sleeve, hand = _otter_limbs(skin)
    torso_floor = _floor(r,*(name for name,_,_ in spine.triangles))
    for i,name in enumerate(("paw","far")):
        r.part(name+"_arm", _behind(sleeve) if i else sleeve,(120,91),z=-4 if i else 4)
        r.part(name, _behind(hand) if i else hand,(113,146),z=4.5 if i else 7)
        x = heels[i]
        pad = canvas()
        ImageDraw.Draw(pad).ellipse((x-14,355,x+15,377),fill=skin,outline="#271a18",width=2)
        pad.alpha_composite(cut(im,[(x-26,369),(x-12,362),(x+18,362),(x+19,385),(x-32,386)]))
        r.part("foot_"+str(i),ink(pad,1),(x,366),z=-4 if not i else 1)
        r.part("hip_"+str(i),_behind(sleeve) if not i else sleeve,(120,91),z=-6+i)
    _fishing_kit(r)

    def pose(f):
        m = _Motion(f)
        run, fish, waiting = f.action=="run", f.action=="fish", f.action=="fish_wait"
        holding = fish or waiting or fisher and f.action in ("idle","frozen")
        clock = gait(f,2,.215 if run else .43,40 if run else 28) if m.gait else None
        t = clock.phase if clock else 0
        jab = m.contact if f.action=="attack" else 0
        dive = m.contact if f.action in ("pick","work") else 0
        if clock:
            x,y,pitch,flex = _SWIM(t)
            dx = (27 if fisher else 44) + x
            dy = (-20 if plain else -17) + y
            tilt = (-53 if run else -41) + pitch*(1 if run else .5)
            _flex(f,spine,pivot,dx,dy,tilt,flex,-.61*flex)
            f.set("head",dy=-6+2*ring(12*t,.4),angle=-tilt*.87 - 3*_SWIM(t-.12)[2]/5)
        else:
            dx,dy,tilt = _FISH_BODY(30*m.t) if fish else (0,0,0)
            dx += 12*m.wind*(not fish) - 37*jab - 14*dive + 18*m.hit
            dy += 27*m.rest+3*m.wave - 7*m.cast
            tilt += 8*m.wind*(not fish) - 38*dive - 23*jab + 13*m.hit + 87*m.fall
            tilt += 7*m.cast - 6*m.guard - 5*m.curl
            flex = 7*m.wave + 14*m.wind - 10*dive + 12*m.guard
            _flex(f,spine,pivot,dx,dy,tilt,flex,-.45*flex)
            f.set("head",dx=-9*jab-6*dive,dy=3*m.wave+9*m.rest+7*m.guard,
                  angle=3*m.wave-11*dive-15*m.rest+8*m.release-7*m.hit+
                  13*m.cast-12*m.guard-8*m.curl-6*fish*m.contact)
            if f.action=="idle":
                gaze = pulse(m.t,.08,.38,.84)
                f.offset("head",dx=-4*gaze,dy=-5*gaze,angle=6*gaze-4*pulse(m.t,.46,.65,.88))
        if not m.rest and not m.fall:
            correction = min(0, (364 if clock else 366)-torso_floor(f))
            for name,_,_ in spine.triangles:
                f.offset(name,dy=correction)
        if fisher:
            f.set("basket",angle=-tilt*.32 + 4*sin(tau*t) + (9*ring(30*m.t,15) if fish else 0))

        root = f.point("body_strip1_1",(tail,337))
        lag = _SWIM(t-.16)[2] if clock else 0
        sweep = (23 if clock else 0) + 1.2*lag + 4*m.wave + 9*dive - 13*m.wind - 11*m.hit
        sweep += -24*m.cast - 17*m.guard - 8*m.fall + 8*m.rest
        tail_matrix = joint((tail,337),root[0]-tail,root[1]-337,sweep,1,1)
        columns = [[transform(tail_matrix,p) for p in pair] for pair in plume.bind]
        drag = 2.4*_SWIM(t-.32)[2] if clock else 16*m.release - 17*dive - 19*m.guard
        columns[-1] = [(x,y+drag) for x,y in columns[-1]]
        plume.deform(f,columns)

        if holding:
            wet, sink = 0, 0
            if fish:
                reach,rise,pitch,bend,angle,length = _FISH(30*m.t)
                wet = max(smooth((.17-m.t)/.17),smooth((m.t-.315)/.185))
                sink = 5*ring(30*m.t,15)
            elif waiting:
                tug, slack = _WAIT(24*m.t)
                reach,rise,pitch,bend,angle,length = -9,4+tug,-61+tug,-5+slack,slack,116
                f.offset("head",dy=tug,angle=-4*tug)
                wet,sink = 1,slack
            else:
                reach,rise,pitch,bend,angle,length = 0,0,-39,-6,3*m.wave,90
            bounce = ring(30*m.t,15,1.7,.41) if fish else 0
            grip = f.point("body", (shoulder[0]-(53 if fisher else 37)+reach,shoulder[1]+29+rise))
            _rod(f,grip,pitch,bend+15*bounce,angle-9*bounce,length,wet,sink)
        else:
            for part in ("pole","cane_tip","line","leader","float"):
                f.hide(part)
        for i,name in enumerate(("paw","far")):
            base = f.point("body",(shoulder[0]-i*24,shoulder[1]+i*5))
            if clock:
                x,y,roll = _step(clock,(.13 if run else .5)*i)
                palm = (139+x-26*i,361+y)
                root_x = (176 if fisher else 149) - 11*i
                base = (.55*base[0]+.45*root_x+.19*x,max(275,min(305,palm[1]-46,base[1]+24)))
                angle = .52*roll
            elif holding:
                palm = _along(grip,pitch,21*i-4)
                angle = 32 + pitch*.22
            else:
                palm = f.point("body",(shoulder[0]-29-27*i,shoulder[1]+31+8*i))
                palm = (palm[0]-(48-19*i)*(jab+dive)-36*m.cast,
                        palm[1]+20*dive-39*jab-48*m.cast-31*m.guard)
                angle = -34 + 21*jab + 18*m.guard + 12*dive + 69*m.fall
            if holding or m.guard:
                # Slide the scapula with a raised grip; rotating a fixed,
                # low shoulder would put the sleeve backwards across the neck.
                local = inverse(f.matrix("body"))
                bx, by = transform(local, base)
                px, py = transform(local, palm)
                base = f.point("body", (bx, min(by, py+.24*abs(px-bx))))
            f.place(name,joint((113,146),palm[0]-113,palm[1]-146,angle,.81,.85))
            f.fit(name+"_arm",(120,87),(114,166),base,palm,.78)
            limb = "foot_"+str(i)
            ankle = (heels[i],366)
            if clock:
                x,y,roll = _step(clock,(.44+.1*i) if run else .52+.5*i)
                step = (257+x+29*i,365+y)
                hip = f.point("body_strip1_1",(pivot[0]+15+i*22,pivot[1]+10))
                hip = (hip[0]+.34*x,min(step[1]-43,max(247,hip[1]+16)))
                _plant(f,limb,ankle,step[0],step[1],roll*.4)
            elif m.rest or m.fall:
                f.place(limb,f.matrix("body_strip1_1"))
                f.hide("hip_"+str(i))
                continue
            else:
                step = (heels[i]+(8 if i else -8)*(jab+m.guard),365)
                hip = f.point("body_strip1_1",(heels[i],316))
                hip = (hip[0],min(step[1]-32,hip[1]))
                _plant(f,limb,ankle,*step,0)
            f.fit("hip_"+str(i),(120,91),(114,166),hip,step,.84)
            if holding and not i:
                f.hide("hip_0")
    return pose
