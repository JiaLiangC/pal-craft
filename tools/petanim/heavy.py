"""Heavy companions: articulated shell, ram, spider and tree silhouettes."""
from math import cos, sin, tau

from PIL import Image, ImageDraw, ImageOps

from .core import canvas, compose, cut, erase, ink, joint, pulse, smooth, transform
from .dynamics import gait, ring
from .mechanics import Path


def facings(species):
    return 4 if species in ("spider_warrior", "leif") else 2


def build(r):
    pose = {"rocky": _lobster, "rook": _rook, "spider_warrior": _spider, "leif": _tree}[r.species](r)
    r.action("cast", pose)
    r.action("guard", pose)
    return pose


class _Beat:
    """Separate the wind-up, contact and follow-through, including loop boundaries."""

    def __init__(self, f):
        t = self.t = f.phase
        self.step = {"walk": 1, "haul": .8, "run": 1.55}.get(f.action, 0)
        self.rest = f.sleep
        self.fall = smooth((t-.12)/.62) if f.action == "death" else 0
        self.hit = pulse(t, 0, .23, .87) if f.action in ("hit", "death") else 0
        self.wave = sin(tau*t) if f.action in ("idle", "sleep_loop") else 0
        self.sway = self.step * sin(tau*t)
        self.bounce = self.step * (cos(2*tau*t)-1)
        force = {"attack": 1, "mine": 1, "chop": 1, "dig": .85, "work": .7,
                 "pick": .55, "tend": .65}.get(f.action, 0)
        self.wind = force * pulse(t, .02, .30, .49)
        self.drive = force * pulse(t, .31, .50, .78)
        self.follow = force * pulse(t, .55, .78, 1)
        self.cast = pulse(t, .29, .5, .86) if f.action == "cast" else 0
        self.guard = pulse(t, .10, .50, .95) if f.action == "guard" else 0
        self.coil = pulse(t, 0, .29, .5) if f.action in ("cast", "guard") else 0
        self.echo = pulse(t, .52, .72, .95) if f.action == "cast" else 0
        if ((self.rest > .46 or self.fall > .4 or self.hit > .87
             or f.action == "idle" and .69 <= t < .79) and "lids" in f.rig.parts):
            f.show("lids")


def _lid(r, parent, x, y, shade):
    cover = canvas()
    draw = ImageDraw.Draw(cover)
    draw.ellipse((x-16, y-17, x+15, y+16), fill=shade, outline="#211b18", width=2)
    draw.arc((x-17, y-14, x+16, y+6), 0, 175, fill="#1e1915", width=4)
    draw.arc((x-12, y-13, x+12, y+9), 192, 266, fill="#c4a282", width=1)
    for i in range(4):
        draw.line((x-10+5*i, y+7, x-7+5*i, y+11), fill="#372a25", width=1)
    r.part("lids", cover, (x, y), parent, 4, visible=False)


def _eyepair(r, parent, x, y, w, h, gap, color):
    cover = canvas()
    pen = ImageDraw.Draw(cover)
    for sign in (-1, 1):
        cx = x + sign*gap
        pen.ellipse((cx-w, y-h, cx+w, y+h), fill=color)
        pen.arc((cx-w, y-h, cx+w, y+h//2), 0, 180, fill="#201918", width=4)
    r.part("lids", cover, (x, y), parent, 4.5, visible=False)


def _joint(image, box, shade="#564537"):
    """Complete the hidden socket under a piece removed from a flat woodcut."""
    under = canvas()
    pen = ImageDraw.Draw(under)
    pen.ellipse(box, fill=shade, outline="#231b19", width=4)
    l, t, r, b = box
    for i in (6, 11, 17):
        if r-l > 2*i and b-t > 2*i:
            pen.arc((l+i, t+i, r-i, b-i), 4, 153, fill="#342820", width=2)
    under.alpha_composite(image)
    return under


# In a 30-exposure mine cycle the legs drive first. The pick stays buried
# through the body's overshoot, then the wrist pries it loose heel first.
_MASS = Path(
    (0, 0, 0, 0), (3, 8, 8, -2), (8, 23, 1, 8), (10, 21, -12, 10),
    (13, -6, -9, -1), (15, -31, 4, -11), (17, -38, 13, -15),
    (21, -25, 6, -8), (24, -7, 1, -3), (27, 2, 4, 2))
_PICK = Path(
    (0, 200, 305, -41, 4), (3, 221, 310, -48, -5),
    (7, 270, 203, 13, 45), (10, 268, 134, 46, 76),
    (11, 244, 123, 47, 70), (13, 150, 168, 5, 25),
    (14, 104, 212, -38, 32), (15, 79, 267, -83, 51),
    (19, 79, 267, -83, 51), (21, 96, 250, -74, 46),
    (23, 137, 238, -57, 27), (26, 176, 290, -46, 16))
_PLATE = Path((0, 8), (4, -10), (8, -44), (11, -14), (14, 47),
              (16, 53), (20, 44), (23, 61), (28, 18))


def _mining(f, grip, edge):
    t = 30*f.phase
    dx, dy, tilt = _MASS(t)
    x, y, angle, curl = _PICK(t)
    recoil = ring(t, 15, 1.73, .49)
    f.set("body", dx, dy+3*recoil, tilt)
    f.set("face", 5*recoil, .6*dy, .48*_MASS(t-1.6)[2] + 7*recoil)
    f.set("fang", angle=-.60*_MASS(t-2.4)[2] + 13*ring(t, 16))
    f.set("far_claw", dy=-12*pulse(t, 10, 16, 24), angle=-.63*tilt)
    tool = joint(grip, x-grip[0], y-grip[1], angle, 1, 1)
    f.place("claw", joint(grip, x-grip[0], y-grip[1], curl+4*recoil, 1, 1))
    f.place("slot_tool", tool)
    f.show("slot_tool")
    f.set("grip", angle=5*recoil, visible=True)
    f.markers["impact"] = transform(tool, edge)
    # The rounded plate rolls over the joint. Its projected length can vanish
    # during the lift, so do not derive its angle from a near-zero segment.
    sx, sy = f.point("body", (265, 190))
    ex, ey = f.point("claw", (263, 237))
    f.place("upper", joint((254, 227), (sx+ex)/2-254, (sy+ey)/2-227,
                           _PLATE(t)[0]+5*recoil, 1, 1))
    f.show("upper")


def _lobster(r):
    im = ImageOps.mirror(r.image)
    guard = r.key.endswith("rock_guard")
    crystal = r.key.endswith("enlightened_lobster")
    # The far guard claw is fully exposed; the other builds show only its tip.
    if guard:
        far = [(67, 240), (111, 244), (137, 251), (157, 301), (144, 368), (73, 369)]
        claw = [(253, 228), (289, 204), (320, 235), (329, 289), (290, 333),
                (228, 370), (209, 370), (213, 342), (195, 343), (201, 287)]
    else:
        far = [(115, 281), (133, 282), (160, 306), (116, 332)]
        claw = [(203, 253), (246, 217), (289, 218), (326, 253), (318, 304),
                (278, 334), (250, 351), (192, 361), (193, 323), (177, 306)]
        if crystal:
            claw = [(213, 258), (235, 235), (306, 227), (323, 277), (289, 332),
                    (248, 352), (194, 361), (185, 353), (201, 304)]
    face = [(55, 72), (136, 91), (175, 125), (198, 162), (180, 200), (160, 237),
            (124, 257), (80, 243), (61, 192)]
    mouth = [(51, 209), (87, 201), (109, 211), (128, 229), (126, 281), (121, 295),
             (111, 307), (54, 310)]
    if guard:
        mouth = [(56, 206), (89, 195), (131, 224), (127, 251), (94, 252), (67, 266)]
    legs = ([(162, 316), (199, 330), (280, 328)] if guard
            else [(150, 312), (183, 329), (265, 330)])
    shell = erase(erase(erase(erase(im, face), mouth), far), claw)
    toes = []
    for x, y in legs:
        poly = [(x-16, y), (x+17, y), (x+22, 389), (x-31, 389)]
        toe = cut(shell, poly)
        socket = canvas()
        pen = ImageDraw.Draw(socket)
        pen.polygon([(x-14, y-38), (x+6, y-41), (x+11, y-12), (x+6, y+15), (x-5, y+18)],
                    fill=im.getpixel((170, 258)), outline="#231b19", width=3)
        pen.line([(x-9, y-24), (x+8, y-18), (x-4, y-8)], fill="#33261e", width=2)
        socket.alpha_composite(toe)
        toes.append(socket)
        shell = erase(shell, poly)
    shell = erase(shell, [(163, 340), (328, 329), (327, 394), (165, 394)])
    mantle = cut(im, [(130, 100), (217, 75), (285, 165), (292, 261), (278, 320),
                      (190, 335), (155, 313), (122, 255)])
    mantle.alpha_composite(shell)
    shell = ink(mantle, 1)
    r.part("body", shell, (199, 274))
    r.part("face", ink(erase(cut(im, face), mouth)), (164, 193), "body", 2)
    _lid(r, "face", 124 if guard else 121 if crystal else 119,
         185 if guard else 183 if crystal else 190, im.getpixel((142, 174)))
    r.part("fang", ink(cut(im, mouth)), (105, 221), "face", 3)
    r.part("far_claw", ink(cut(im, far)), (128, 260), "body", -2)
    r.part("claw", ink(cut(im, claw)), (263, 237), "body", 6)
    upper = cut(im, [(220, 181), (275, 172), (298, 219), (285, 268), (252, 287), (211, 261)])
    r.part("upper", ink(upper), (258, 193), "body", 5, visible=False)
    if not guard:
        # The portrait shows only the far tip. Unfold the matching arm behind the shield.
        r.part("shield_arm", ink(cut(im, claw)), (161, 244), "body", -1, visible=False, x=-102, y=7)
    supports = []
    for i, (foot, pivot) in enumerate(zip(toes, legs)):
        r.part(f"peg_{i}", ink(foot, 1), pivot, "body", -3-i)
        alpha = foot.getchannel("A").point(lambda v: 255 if v > 96 else 0)
        floor = alpha.getbbox()[3]
        left, _, right, _ = alpha.crop((0, floor-3, 400, floor)).getbbox()
        supports.append(((pivot[0]-5, pivot[1]-34), ((left+right)/2, floor)))
    pick = ImageOps.contain(r.props["work_pickaxe"], (188, 212), Image.Resampling.LANCZOS)
    grip = (229, 306) if guard else (215, 313)
    px, py = grip[0]-round(.32*pick.width), grip[1]-round(.79*pick.height)
    r.part("slot_tool", pick, grip, "claw", 7, visible=False, x=px, y=py)
    alpha = pick.getchannel("A").point(lambda v: 255 if v > 96 else 0)
    edge_x = alpha.getbbox()[0]
    _, y1, _, y2 = alpha.crop((edge_x, 0, edge_x+2, pick.height)).getbbox()
    edge = (px+edge_x, py+(y1+y2)/2)
    finger = [(grip[0]+x, grip[1]+y) for x, y in
              ((-22, 12), (-12, -4), (4, -13), (28, -10), (20, 10), (-3, 16))]
    r.part("grip", ink(cut(im, finger)), grip, "claw", 8, visible=False)

    def pose(f):
        m = _Beat(f)
        wind, strike, recover = m.wind, m.drive, m.follow
        fall, rest = m.fall, m.rest
        dx = 15*wind - 46*strike + 20*m.hit
        dy = 2*m.bounce + 3*m.wave + 20*rest + 6*wind + 7*strike
        tilt = 2*m.sway + 6*wind - 10*strike + 12*m.hit + 86*fall
        f.set("body", dx, dy, tilt)
        f.set("face", -8*strike + 9*rest, 8*rest, 2*m.wave - 7*m.hit - 14*rest + 7*wind - 9*strike)
        f.set("fang", angle=6*sin(2*tau*m.t) + 18*wind - 20*strike + 14*rest)
        f.set("far_claw", -18*strike, -7*rest - 9*strike, 6*m.sway + 16*wind + 24*strike)
        f.set("claw", -42*strike + 8*wind, -12*strike - 15*wind - 10*rest,
              -7*m.sway + 3*m.wave - 33*wind + 43*strike + 8*recover + 17*rest + 13*m.hit)
        if f.action in ("cast", "guard"):
            shield, cast = m.guard, m.cast
            tilt = 6*m.coil - 4*shield + 5*cast
            f.set("body", -14*shield, 9*shield - 6*cast, tilt)
            f.set("face", 16*shield - 7*cast, 8*shield, 17*cast - 20*shield - 7*m.coil)
            f.set("fang", angle=24*cast - 11*m.echo + 19*shield)
            f.set("claw", -47*shield - 22*cast, -20*shield - 17*cast - 7*m.coil,
                  58*shield - 21*m.coil + 72*cast - 12*m.echo,
                  sx=1+.12*shield, sy=1+.09*shield)
            if guard:
                f.set("far_claw", -6*shield, -17*shield, 47*shield - 17*cast - 8*m.coil)
            if not guard and shield > 0:
                f.set("shield_arm", 50*(1-shield), -18*shield, 46*shield,
                      sx=.55+.25*shield, sy=.63+.22*shield, visible=True)
        cycle = None
        if f.action == "mine":
            _mining(f, grip, edge)
        elif m.step:
            cycle = gait(f, 3 if f.action == "walk" else 2, .59, 13*m.step)
            w = tau*cycle.phase
            f.set("body", 3*sin(w), 3*cos(2*w)-3, 2.5*sin(w-.7)-2*m.step)
            f.set("face", dy=3*cos(2*w-.9), angle=4*sin(w-1.1))
            f.set("claw", dy=-4*m.step, angle=12*sin(w-1.7))
            f.set("fang", angle=6*cos(w-2))
        for i, (hip, toe) in enumerate(supports):
            x, y, _ = cycle.step(i/3) if cycle else (0, 0, 0)
            target = (toe[0]+x-14*(i == 2), 379+y-4*(i == 0))
            amount = max(rest, fall)
            if amount:
                loose = f.point("body", (toe[0], toe[1]-13))
                target = tuple(a+(b-a)*amount for a, b in zip(target, loose))
            f.fit(f"peg_{i}", hip, toe, f.point("body", hip), target)

    return pose


_CHASSIS = Path(
    (0, 0, 0, 0), (4, 8, 1, 4), (8, 23, -5, 6), (11, 16, 6, 3),
    (14, -25, -7, -6), (15, -47, -13, -10), (17, -57, -6, -12),
    (21, -37, -7, -8), (25, -3, -1, -3), (28, 3, 2, 1))
_RAM = Path((0, 0, 0), (5, 11, -9), (9, 7, -12), (12, -8, -4), (15, -35, 8),
            (18, -32, 12), (21, -29, 5), (25, -12, -2), (28, 5, 0))


def _rook(r):
    im = ImageOps.mirror(r.image)
    shadow = r.key.endswith("shadow_rook")
    horn = [(34, 12), (208, 12), (205, 92), (160, 97), (169, 167), (185, 196),
            (155, 226), (120, 249), (77, 243), (42, 202)]
    stack = [(190, 5), (358, 5), (341, 142), (303, 162), (260, 136), (229, 133), (204, 148)]
    jaw = [(37, 217), (84, 220), (88, 256), (124, 270), (201, 276), (232, 257),
           (261, 211), (292, 214), (269, 302), (230, 329), (169, 361), (104, 349), (39, 330)]
    if shadow:
        jaw = [(39, 219), (89, 221), (90, 254), (123, 271), (205, 275), (237, 254),
               (263, 200), (289, 215), (265, 308), (230, 332), (180, 350), (120, 354), (39, 333)]
    boot = [(253, 307), (276, 300), (345, 300), (365, 390), (246, 390)]
    shoulder = [(246, 220), (262, 205), (307, 185), (360, 217), (358, 313),
                (325, 305), (272, 302), (246, 314)]
    chassis = cut(im, [(93, 138), (358, 131), (357, 345), (90, 346)])
    for piece in (horn, stack, boot, shoulder, jaw):
        chassis = erase(chassis, piece)
    chassis = erase(chassis, [(0, 215), (133, 208), (133, 265), (0, 260)])
    chassis = _joint(chassis, (126, 151, 209, 223), im.getpixel((178, 176)))
    chassis = _joint(_joint(chassis, (131, 229, 296, 352), "#50332d"),
                     (211, 180, 325, 307), "#604536")
    r.part("body", chassis, (210, 289))
    x = 226 if r.key == "pet_rook" else 223 if r.key.endswith("iron_rook") else 219
    _lid(r, "body", x, 184, "#655446")
    ram = ink(cut(im, horn))
    r.part("ram", ram, (136, 187), "body", 3)
    alpha = ram.getchannel("A").point(lambda v: 255 if v > 96 else 0)
    rim = [(box[0], y) for y in range(20, 181, 2) if (box := alpha.crop((0, y, 260, y+1)).getbbox())]
    r.part("stacks", ink(erase(cut(im, stack), horn)), (260, 140), "body", -1)
    r.part("jaw", ink(erase(erase(cut(im, jaw), horn), shoulder)), (255, 243), "body", 4)
    r.part("pauldron", ink(cut(im, shoulder)), (279, 222), "body", 7)
    shank = canvas()
    draw = ImageDraw.Draw(shank)
    draw.polygon([(264, 254), (308, 247), (324, 322), (270, 328)],
                 fill="#634b40", outline="#231b19", width=4)
    for y in range(263, 317, 13):
        draw.line([(271, y), (310, y-4)], fill="#281e1c", width=4)
        draw.line([(272, y+3), (310, y-1)], fill="#a78662", width=2)
    r.part("piston", ink(shank, 1), (286, 254), "body", 5)
    r.part("far_piston", ink(shank, 1), (286, 254), "body", -4)
    hoof = ink(cut(im, boot))
    r.part("rear", hoof, (296, 312), "body", 6)
    r.part("fore", hoof, (153, 312), "body", -3, x=-143)
    sole = hoof.getchannel("A").point(lambda v: 255 if v > 96 else 0).getbbox()[3]

    def pose(f):
        m = _Beat(f)
        crouch = m.rest + .6*m.fall
        charge = m.drive + .25*max(0, m.step-1)
        tilt = -10*charge + 6*m.wind + 2*m.sway + 9*m.hit + 83*m.fall
        dx = 32*m.wind - 66*m.drive + 19*m.hit
        dy = 4*m.bounce + 2*m.wave + 17*crouch - 8*charge + 5*m.wind
        f.set("body", dx, dy, tilt)
        f.set("ram", -18*charge, 4*m.wave + 9*crouch,
              13*m.wind - 34*charge + 7*m.follow - 4*m.sway + 12*m.hit - 14*crouch)
        f.set("jaw", -9*m.drive, -3*m.wave,
              -15*m.wind + 11*charge - 5*m.follow - 3*m.sway - 12*m.hit + 9*crouch)
        f.set("stacks", angle=9*charge + 7*m.sway + 4*m.wave - 8*m.hit,
              sy=1 + .09*m.sway + .07*m.wave - .13*charge)
        f.set("pauldron", dy=-3*m.bounce + 5*m.wave + 6*m.wind,
              angle=6*m.sway + 9*m.wind - 14*charge - 9*m.hit)
        cycle = None
        if m.step:
            cycle = gait(f, 2 if f.action == "walk" else 3, .57, 22*m.step)
            q = tau*cycle.phase
            f.set("body", 3*sin(q), 4*cos(2*q)-5, -3*m.step+3*sin(q-.38))
            f.set("ram", dy=-4*cos(2*q-.7), angle=-10*(m.step-1)+4*sin(q-1.02))
            f.set("jaw", angle=4*cos(2*q-1.08))
            f.set("stacks", angle=6*sin(q-1.44)+4*m.step, sy=1+.046*cos(2*q-1.12))
            f.set("pauldron", -12*cos(q), -6*sin(q), -8*sin(q-.2))
        elif f.action in ("chop", "attack"):
            t = m.t*30
            x, y, tilt = _CHASSIS(t)
            punch = f.action == "attack"
            jolt = ring(t, 15, 1.42, .48)
            f.set("body", x-15*charge*punch, y+4*jolt, tilt-2*jolt)
            angle, jaw_angle = _RAM(t)
            f.set("ram", -14*charge, 0, angle)
            if not punch and 15 <= t <= 19:
                # The nose is braced against the trunk while the piston compresses.
                braced = compose(joint((210, 289), -47, -13, -10, 1, 1),
                                 joint((136, 187), -14, 0, -35, 1, 1))
                f.place("ram", braced)
                f.markers["impact"] = min(transform(braced, p) for p in rim)
            else:
                f.markers["impact"] = min(f.point("ram", p) for p in rim)
            f.set("jaw", -8*charge, 0, jaw_angle+4*jolt)
            f.set("stacks", angle=-.43*_CHASSIS(t-2)[2]+12*ring(t, 16), sy=1-.11*charge)
            f.set("pauldron", -13*charge, -8*m.wind, 7*m.wind-13*charge-5*jolt)
        if f.action in ("cast", "guard"):
            # Open the upper valve and vent through the stacks, or interlock both jaws.
            tilt = 3*m.coil - 5*m.guard
            f.set("body", -10*m.guard, -8*m.cast + 7*m.guard, tilt)
            f.set("ram", -4*m.cast, -10*m.cast + 10*m.guard,
                  -12*m.coil + 23*m.cast - 31*m.guard - 9*m.echo)
            f.set("jaw", -12*m.guard, -11*m.guard, 8*m.coil - 8*m.cast + 15*m.guard)
            f.set("stacks", angle=-9*m.cast + 6*m.echo + 14*m.guard,
                  sy=1+.34*m.cast-.17*m.coil-.24*m.guard)
            f.set("pauldron", -12*m.guard, 8*m.guard - 5*m.cast,
                  -21*m.guard + 12*m.cast + 7*m.coil)
        for i, hoof in enumerate(("rear", "fore")):
            x, y, roll = cycle.step(.5*i) if cycle else (0, 0, 0)
            if f.action in ("chop", "attack"):
                # The leading boot lands before the ram. Retract only once
                # the back leg has lifted and re-established support.
                lift, plant = (.27, .43) if i else (.45, .60)
                reset = .81 if i else .63
                x -= (34 if i else 20)*(smooth((m.t-lift)/(plant-lift))-smooth((m.t-reset)/.16))
                y -= (14 if i else 7)*(pulse(m.t, lift, (lift+plant)/2, plant)
                                        + pulse(m.t, reset, reset+.08, reset+.16))
            anchor = (296-143*i, sole)
            if m.fall or m.rest:
                f.set(hoof, dy=-12*m.rest, sx=1-.12*i, sy=1-.08*i-.12*crouch)
            else:
                f.place(hoof, joint(anchor, x, 380-sole+y-4*i, roll*.48, 1-.12*i, 1-.08*i))
            at = f.point("body", (159, 190)) if i else f.point("pauldron", (285, 231))
            to = f.point(hoof, (298-143*i, 320))
            f.fit("far_piston" if i else "piston", (286, 254), (297, 322), at, to, .81 if i else 1)

    return pose


def _abdomen(r):
    """Continue the forehead tufts over the rear hemisphere hidden by the mask."""
    if "void_spider" in r.key:
        shade, mid, light = "#241822", "#613c51", "#b08484"
    elif r.key.endswith("shiny"):
        shade, mid, light = "#482421", "#a26159", "#e5cda9"
    else:
        shade, mid, light = "#372a23", "#a7843d", "#d5b955"
    shell = canvas()
    pen = ImageDraw.Draw(shell)

    pen.ellipse((99, 157, 301, 333), fill=shade, outline="#20191a", width=5)
    for y, width in ((279, 70), (245, 93), (212, 92), (184, 67), (163, 35)):
        for i in range(-width, width+1, 13):
            x = 200+i
            lean = round(i*.23 + 3*sin(x))
            root = round(y + (i/width)**2*14)
            tip = round(y + 52 - 18*(i/width)**2 + 6*sin(i*13))
            tuft = [(x-10, root+8), (x, root-6), (x+9, root+3), (x+lean+5, tip-9),
                    (x+lean+2, tip-15), (x+lean, tip), (x-8, root+19)]
            pen.polygon(tuft, fill=mid if y < 270 else shade, outline="#271c1d", width=2)
            pen.line([(x-4, root+4), (x-1, root+12), (x+lean, tip-5)], fill=light, width=2)
            pen.line([(x+3, root+2), (x+lean+1, tip-10)], fill=shade, width=1)
    pen.ellipse((178, 215, 222, 264), fill=light, outline="#291b18", width=3)
    pen.ellipse((190, 212, 229, 253), fill=shade, outline="#291b18", width=3)
    return shell


_POUNCE = Path(
    (0, 0, 0, 0), (3, 8, 8, 3), (6, 19, 24, 5), (7, 16, 26, 4),
    (9, -22, -34, 9), (10, -49, -53, 3), (12, -83, -8, -10),
    (13, -84, 12, -11), (15, -70, 10, -4), (19, -19, -6, 4), (22, -2, 1, 0),
    period=24)
# A six-exposure sprint has only three airborne samples per foot. Express
# travel in world steps so the three grounded samples cancel root velocity.
_SKITTER = Path((0, -1, 0), (1, 0, 0), (2, 1, 0), (3, .62, -15),
                (4, 0, -21), (5, -.62, -12), period=6)


def _spider(r):
    im = r.image
    side, back = r.view == "side", r.view == "back"
    web = r.key.endswith(("web_sentry", "shiny"))
    void = "void_spider" in r.key
    head = [(99, 117), (302, 117), (318, 194), (294, 255), (264, 290), (251, 326),
            (202, 341), (149, 325), (135, 290), (99, 253), (84, 199)]
    fangs = [(144, 305), (149, 273), (169, 250), (199, 242), (231, 250), (251, 273), (254, 306)]
    bib = [(123, 312), (151, 310), (184, 320), (222, 320), (253, 308),
           (277, 314), (271, 338), (197, 361), (135, 346)]
    r.part("body", _abdomen(r), (200, 263), z=5 if back else 0, x=49 if side else 0)
    if not back:
        r.part("mask", ink(cut(im, head)), (200, 244), "body", 3)
        _eyepair(r, "mask", 200, 217 if void else 221 if web else 228,
                 17 if web or void else 21, 16, 24 if web or void else 29,
                 "#683a50" if void else "#a46f58" if r.key.endswith("shiny") else "#ac8d40")
        r.part("fangs", ink(cut(im, fangs)), (200, 251), "mask", 4)
        if web:
            r.part("web", ink(cut(im, bib), 1), (200, 312), "mask", 5)
    # All eight chains share the same shin and femur, mirrored in pairs.
    thigh = [(41, 252), (70, 216), (107, 210), (117, 255), (87, 245), (68, 266), (49, 270)]
    shin = [(43, 241), (56, 238), (71, 253), (51, 300), (41, 356), (11, 358), (14, 281)]
    if void:
        shin = [(36, 239), (59, 236), (70, 254), (52, 283), (43, 354), (9, 358), (20, 274)]
    links = []
    for sign in (-1, 1):
        source = im if sign == -1 else ImageOps.mirror(im)
        flip = (lambda p: p) if sign == -1 else ImageOps.mirror
        upper = flip(ink(cut(source, thigh)))
        lower = flip(ink(cut(source, shin)))
        for i in range(4):
            n = len(links)
            if side:
                hip = (139 + 40*i, 269)
                foot = (48 + 95*i + 14*sign, 374 + 6*sign)
                z = 7+i if sign > 0 else -7-i
                bend = 1 if i < 2 else -1
            else:
                hip = (200 + sign*(92-i*19), 255 + 10*i)
                foot = (200 + sign*(169-i*45), 354+i*8)
                z = (i-2)*2 if not back else 4-i*2
                bend = -sign
            knee = (hip[0]+sign*57, hip[1]+21)
            toe = (knee[0]+sign*(24 if r.key == "pet_spider_warrior" else 20), knee[1]+109)
            x, y = hip[0]-(107 if sign == -1 else 293), hip[1]-230
            a, b = f"leg_{n}", f"shin_{n}"
            r.part(a, upper, hip, "body", z, x=x, y=y)
            r.part(b, lower, knee, a, z+.1, x=x, y=y)
            links.append((a, b, toe, foot, bend, i, sign))

    def pose(f):
        m = _Beat(f)
        wind, strike, recover = m.wind, m.drive, m.follow
        pounce = f.action == "attack"
        cycle = None
        if m.step:
            cycle = gait(f, 3 if f.action == "run" else 2, .4 if f.action == "run" else .57, 23*m.step)
        rest, fall = m.rest, m.fall
        dx = (20*wind-62*strike if side else 2*m.sway) + 15*m.hit
        dy = 2*m.bounce + 4*m.wave + 23*wind + 14*recover + 34*rest
        dy += 14*m.guard + 12*m.coil - 16*m.cast
        pitch = 8*wind - 12*strike + 9*m.cast - 6*m.echo if side else 0
        if pounce:
            dx, dy, pitch = _POUNCE(f.frame)
            if not side:
                dx, pitch = 0, 0
        elif cycle:
            q = tau*cycle.phase
            dx, dy, pitch = 2*sin(q), 2.5*cos(2*q)-2, 2.5*sin(q-.65)
        f.set("body", dx, dy, 11*m.hit + 151*fall + pitch)
        if not back:
            f.set("mask", -47-11*strike+19*m.guard-12*m.cast if side else 0,
                  -4*m.wave + 9*strike - 6*wind - 9*m.cast,
                  -9*rest + 3*m.sway - 4*strike - 9*m.guard, sx=.78 if side else 1)
            f.set("fangs", dy=7*strike, angle=2*m.wave, sx=1+.15*wind+.17*m.cast,
                  sy=1+.19*strike+.28*m.cast)
            if web:
                tuck = 18*pulse(f.frame, 10, 13, 17) if pounce and side else 0
                f.set("web", dy=-2*m.bounce-8*m.guard-tuck, angle=-5*m.sway)
            if pounce:
                brake = ring(f.frame, 12, 1.6, .63)
                f.offset("mask", -8*strike if side else 0, 5*brake, 6*brake)
                f.offset("fangs", dy=5*strike, angle=4*brake)
                f.markers["impact"] = f.point("fangs", (163 if side else 200, 296))
        for a, b, toe, (x, y), bend, i, sign in links:
            if cycle:
                # A metachronal wave travels backwards. Contralateral feet are
                # half a cycle apart, but adjacent feet never swing together.
                step, rise, _ = cycle.step(.415*i + .5*(sign > 0))
                hx, hy = r.parts[a].pivot
                if side:
                    if f.action == "run":
                        span, rise = _SKITTER(f.frame + (0, 2, 5, 1)[i] + 3*(sign > 0))
                        step = span*cycle.travel/6
                    x = hx + .29*(x-hx) + step
                else:
                    y += -.09*step if back else .09*step
                    x += sign*.07*step
                y += rise
            elif pounce:
                t = f.frame
                delay = .60*i
                air = pulse(t, 6.7+delay, 9.2+delay, 12.3+delay)
                follow = pulse(t, 7+delay, 12+delay, 22+delay)
                y -= (72-7*i)*air
                if side:
                    x -= (86-6*i)*follow
                else:
                    x += sign*18*air
                    y += (-8 if back else 3)*follow
            elif side:
                x -= strike*(36 if i < 2 else 17)
            # Keep the two rear pairs planted while the forelegs gather or fan out.
            x += (200-x)*.38*m.guard
            if i < 2:
                x += (-49 if side else sign*31)*m.cast
                y -= (106-32*i)*m.cast + (26-8*i)*m.guard
            elif m.cast:
                x += (200-x)*.21*m.cast
            x += sign*(14*wind-33*rest)
            if fall:
                hx, hy = r.parts[a].pivot
                # Curl in the rotating body's coordinates. A linear blend of
                # screen-space targets can pass through the hip on a half roll.
                curl = (x+(hx+9*bend-x)*fall, y+(hy+57-y)*fall)
                x, y = transform(joint((200, 263), dx*fall, dy*fall,
                                       (151+11*m.hit)*fall, 1, 1), curl)
            f.ik(a, b, toe, (x, y), bend)

    return pose


_TRUNK = Path(
    (0, 0, 0, 0), (4, 10, 6, 7), (7, 16, -8, 11), (9, 6, -9, 5),
    (12, -21, 9, -20), (14, -26, 18, -23), (17, -16, 11, -13),
    (21, 2, 0, 2), period=24)
_BRANCH = Path((0, 0, 0), (6, -34, 11), (8, -31, 22), (10, 38, -9),
               (12, 111, -12), (14, 120, 5), (17, 59, 21), (21, -9, -8), period=24)


def _tree(r):
    im = r.image
    side, back = r.view == "side", r.view == "back"
    crown = [(122, 13), (278, 13), (267, 143), (222, 132), (172, 136), (126, 144)]
    face = [(146, 175), (172, 154), (229, 152), (254, 178), (245, 201), (216, 225),
            (201, 219), (180, 224), (152, 202)]
    limb = [(84, 199), (124, 193), (157, 206), (141, 250), (132, 316), (119, 331), (84, 320)]
    claw = [(82, 265), (114, 252), (141, 269), (126, 330), (86, 334)]
    root = [(144, 320), (170, 291), (201, 310), (197, 390), (116, 390), (120, 350)]
    trunk = erase(erase(im, crown), face)
    limbs = []
    for i in range(2):
        branch, fingers, foot = [[(400-x if i else x, y) for x, y in p] for p in (limb, claw, root)]
        leaves = cut(im, branch)
        trunk = erase(erase(trunk, branch), foot)
        upper = cut(erase(leaves, fingers), [(78, 190), (321, 190), (319, 268), (84, 268)])
        limbs.append((upper, cut(leaves, fingers), cut(im, foot)))
    # Rear-facing bark is a second layer of the original lower boughs.
    bough = im.crop((200, 223, 248, 305)).resize((60, 95), Image.Resampling.LANCZOS)
    under = canvas()
    under.paste(ImageOps.mirror(bough), (140, 141))
    under.paste(bough, (200, 141))
    under.alpha_composite(cut(trunk, [(100, 92), (300, 92), (269, 270),
                                       (246, 304), (200, 323), (149, 303)]))
    trunk = ink(under, 1)
    r.part("body", trunk, (200, 290))
    overlap = cut(im, [(124, 10), (270, 10), (268, 145), (226, 166), (155, 160), (127, 144)])
    r.part("crown", ink(overlap.crop((0, 63, 400, 167)), 1), (200, 128), "body", -1, y=63)
    r.part("spire", ink(overlap.crop((0, 0, 400, 83)), 1), (200, 72), "crown", -2)
    if not back:
        r.part("face", ink(cut(im, face), 1), (201, 180), "body", 2)
        plain = r.key == "pet_leif"
        _eyepair(r, "face", 209 if plain else 199, 180 if plain else 168, 8, 9, 14, "#764d32")
    soles = []
    for i, (arm, hand, foot) in enumerate(limbs):
        z = 5 if side and i else -2
        r.part(f"arm_{i}", ink(arm, 1), (144+112*i, 216), "body", z)
        r.part(f"tip_{i}", ink(hand, 1), (116+168*i, 264), f"arm_{i}", z+1)
        foot.alpha_composite(cut(im, [(142+50*i, 266), (203+50*i, 266),
                                       (199+50*i, 323), (144+50*i, 321)]))
        bark = ink(foot.crop((0, 260, 400, 357)), 1)
        root = ink(foot.crop((0, 333, 400, 395)), 1)
        soles.append(333+root.getchannel("A").point(lambda v: 255 if v > 90 else 0).getbbox()[3])
        r.part(f"bark_{i}", bark, (170+60*i, 287), "body", -4+i, y=260)
        r.part(f"root_{i}", root, (170+60*i, 345), "body", -6+i, y=333)

    def pose(f):
        m = _Beat(f)
        reach = m.drive * (1.3 if f.action == "tend" else 1)
        rest, fall = m.rest, m.fall
        tilt = 3*m.wave + 4*m.sway + 15*m.hit + 83*fall
        if side:
            tilt += 11*m.wind - 22*reach - 10*rest + 6*m.coil - 9*m.cast - 8*m.guard
        dy = 3*m.wave + 5*m.bounce + 16*reach + 43*rest + 27*m.cast - 10*m.coil + 18*m.guard
        dx = -31*reach if side else 0
        cycle = None
        swing_time = 24*m.t
        attack = f.action == "attack"
        if attack:
            dx, dy, tilt = _TRUNK(swing_time)
            if not side:
                dx, tilt = .11*dx, .23*tilt
        elif m.step:
            cycle = gait(f, 2, .56, 21*m.step)
            q = tau*cycle.phase
            tilt = 4*sin(q-.54) - (4*m.step if side else 0)
            dx, dy = 9*sin(q) if not side else 3*cos(q), 5*cos(2*q)-6
        f.set("body", dx, dy, tilt, sx=.88 if side else 1)
        lag = sin(tau*(m.t-.13)) if m.step or f.action == "idle" else 0
        bend = -13*m.coil + 17*m.cast - 14*m.echo + 5*m.guard
        flex = 7*lag - 17*m.wind + 20*reach - 19*m.follow + 12*rest + bend
        tip = 4*lag + .4*bend
        if attack:
            flex = .72*(_TRUNK(swing_time-1.6)[2]-tilt) - 11*ring(swing_time, 13, 1.1, .37)
            tip = .52*(_TRUNK(swing_time-3)[2]-tilt) - 13*ring(swing_time, 14, 1.18, .31)
        elif cycle:
            flex, tip = 4*sin(q-1.53), 5*sin(q-2.39)
        f.set("crown", angle=flex)
        f.set("spire", angle=tip)
        if not back:
            f.set("face", -30 if side else 0, 6*reach + 5*rest, -3*lag, sx=.79 if side else 1)
        for i in range(2):
            sign = 2*i-1
            swing = 17*sign*m.sway if side else -5*m.sway
            turn = (-30*m.wind + 65*reach - 11*m.follow)*(1 if side else -.32*sign)
            turn += ((96 if f.action == "cast" else 28)*m.coil + 20*m.cast + 39*m.echo)*(1 if side else -sign)
            turn += (78 if side else 75*sign)*m.guard
            curl = sign*(8*lag + 18*m.wind - 14*m.follow) - 21*reach + 28*m.guard
            if attack:
                arm, end = _BRANCH(swing_time - (.81 if side and not i else 0))
                turn = arm if side else -.61*arm*sign
                curl = (end + 12*ring(swing_time, 12.7))*(1 if side else -sign)
            if cycle:
                swing = sign*19*sin(q-.6) if side else -8*sin(q-.6)
                curl = sign*11*sin(q-1.58)
            f.set(f"arm_{i}", -sign*36-27*reach if side else 0, 3*m.wave,
                  swing + turn + sign*(3*lag - 8*m.hit - 11*rest), sy=1+.23*reach+.19*m.cast,
                  z=4 if not back and (reach or m.guard or m.cast) else None)
            f.set(f"tip_{i}", angle=curl,
                  z=5 if not back and (m.guard or m.cast) else None)
            x, y, roll = cycle.step(.5*i) if cycle else (0, 0, 0)
            foot = f"root_{i}"
            root_x = 170+60*i
            if fall or rest:
                f.set(foot, -sign*19 if side else 0, -18*rest, sy=1-.31*rest)
            else:
                shift = x-sign*19 if side else 0
                lift = y if side else y + (-.11 if back else .11)*x
                spread = .13*m.cast + .08*m.guard
                f.place(foot, joint((root_x, soles[i]), shift, lift+380-soles[i],
                                    .45*roll if side else 0, 1+spread, 1))
            top = (root_x, 273)
            ankle = (root_x, 345)
            f.fit(f"bark_{i}", top, ankle, f.point("body", top), f.point(foot, ankle))
        if attack or f.action == "tend":
            f.markers["impact"] = f.point("tip_1", (278, 317))

    return pose
