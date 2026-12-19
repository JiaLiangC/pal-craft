"""Cut-paper rigs for the upright workers, with planted feet and wrist sockets."""

from math import atan2, cos, degrees, hypot, pi, sin
from types import SimpleNamespace

from PIL import Image, ImageDraw, ImageEnhance, ImageOps

from .core import canvas, cut, erase, ink, joint, pulse, smooth
from . import woodcut
from .dynamics import brush, gait, plant, ring
from .mechanics import Path


def facings(species):
    return 6 if species == "shadow_monkey" else 4


def _move(im, dx, dy=0):
    result = canvas()
    result.alpha_composite(im, (round(dx), round(dy)))
    return result


def _round_cut(im, points):
    """Round the overlap at a joint without blurring the original ink."""
    for _ in range(2):
        points = [(a[0] * t + b[0] * (1 - t), a[1] * t + b[1] * (1 - t))
                  for a, b in zip(points, points[1:] + points[:1]) for t in (.75, .25)]
    return cut(im, points, .7)


def _oval(x, y, w, h, color, edge="#251d1a", width=3):
    im = canvas()
    ImageDraw.Draw(im).ellipse((x - w, y - h, x + w, y + h), fill=color, outline=edge, width=width)
    return im


def _over(*layers):
    im = canvas()
    for layer in layers:
        im.alpha_composite(layer)
    return im


def _twin(im, start, stop, center, half):
    """Fold one cheek/shoulder around the centreline of the new view."""
    right = im.crop((start, 0, stop, 400)).resize((half, 400), Image.Resampling.LANCZOS)
    out = canvas()
    out.alpha_composite(right, (center, 0))
    out.alpha_composite(ImageOps.mirror(right), (center - half, 0))
    return out


def _hatch(im, x, y, dx, dy, count, spacing, step, color):
    pen = ImageDraw.Draw(im)
    for i in range(count):
        pen.line((x, y, x + dx, y + dy + (i % 3) * 2), color)
        x, y = x + spacing, y + step


def _panel(cx, cy, w, h, leather):
    """Back of a canvas bib, hidden in the source three-quarter view."""
    im = canvas()
    pen = ImageDraw.Draw(im)
    hem = [(cx - w, cy - h * .53), (cx, cy - h), (cx + w, cy - h * .53),
           (cx + .87 * w, cy + h * .55), (cx + .70 * w, cy + h * .74),
           (cx, cy + h * .83), (cx - .70 * w, cy + h * .74), (cx - .87 * w, cy + h * .55)]
    pen.polygon(hem, fill=leather, outline="#251c14", width=3)
    pen.line(hem[3:8], "#b08453", width=3)
    pen.line((cx - w * .47, cy - h * .4, cx + w * .47, cy - h * .4), "#382217", 4)
    for sign in (-1, 1):
        x = cx + sign * w
        pen.line((x, cy - h // 2, cx - sign * w * .6, cy + h * .68), "#1f1410", 22)
        pen.line((x, cy - h // 2, cx - sign * w * .6, cy + h * .68), "#704733", 15)
        pen.line((x - sign * 5, cy - h // 2, cx - sign * w * .6 - sign * 5, cy + h * .68), "#c89c65", 2)
        _hatch(im, cx + sign * 9, cy + h * .48, 3, 9, w // 17, 5 * sign, -1, "#38241f")
        _hatch(im, cx + sign * .83 * w, cy, -9 * sign, 8, 7, 0, 3, "#34231d")
        for i in range(1, 6):
            t = i / 6
            px, py = cx + sign * w * .66 * t, cy + h * (.77 - .08 * t)
            pen.line((px, py, px + sign * 3, py - 1), "#dec196", 1)
    pen.rounded_rectangle((cx - 12, cy - 7, cx + 12, cy + 14), radius=3, fill="#422b20",
                          outline="#241910", width=3)
    pen.rectangle((cx - 9, cy - 4, cx + 9, cy + 11), outline="#c89550", width=3)
    return im


def _side_vest(im, top, waist, edge, leather):
    """The far seam is revealed only when the shoulder turns into a punch."""
    pen = ImageDraw.Draw(im)
    x, y = top
    u, v = waist
    pen.polygon([(x, y), (x + 13, y + 5), (x + 29, y + 50), (edge, v - 29),
                 (u + 23, v + 3), (u - 10, v + 6), (u + 2, v - 28), (x + 7, y + 46)],
                fill=leather, outline="#302018", width=3)
    pen.line((x + 10, y + 6, x + 24, y + 51, edge - 4, v - 27, u + 21, v + 1),
             "#af8458", 2)
    _hatch(im, u + 8, v - 18, 5, -9, 6, 3, -1, "#422b20")


def _lid(eyes, color, dark=False):
    im = canvas()
    pen = ImageDraw.Draw(im)
    for x, y, w, h in eyes:
        pen.ellipse((x - w, y - h, x + w, y + h), color)
        pen.arc((x - w, y - h, x + w, y + h // 2), 6, 175, "#e5ddc8" if dark else "#261913", 3)
    return im


def _pig_head(r, a, mask, brow, eye, half, crown, ear):
    face = cut(a.src, mask)
    if r.key.endswith("shiny"):
        face = erase(face, [(60, 59), (81, 59), (81, 81), (60, 81)])
    x, y, w, h = eye
    if r.view == "side":
        if r.key == "pet_pigman_base":
            outline,hinge = [(174,78),(194,68),(217,92),(271,70),(288,115),
                             (237,143),(200,172),(184,116)],(197,132)
        elif a.foreman:
            outline,hinge = [(161,78),(166,68),(190,81),(205,111),(180,133),
                             (176,113),(159,96)],(177,117)
        else:
            outline,hinge = [(166,52),(172,46),(197,57),(217,89),(190,113),
                             (185,87),(166,78)],(190,99)
        flap = cut(face,outline)
        # Close the socket beneath the animated ear instead of leaving a
        # second ear printed on the head when the tip swings away.
        alpha = face.getchannel("A")
        ImageDraw.Draw(face).polygon(outline,a.skin)
        face.putalpha(alpha)
        if r.key == "pet_pigman_base":
            face = erase(face,[(219,90),(255,0),(307,0),(307,196),(238,184),(215,142)])
        head = face
        eyes = [eye]
    else:
        left, right = brow
        cx, cy = a.cx, y + 4
        a.neck = (cx, y + 41)
        if r.view == "front":
            head = _over(_oval(cx, cy - 6, half - 12, 70, a.skin),
                         _twin(face, left, right, cx, half))
            factor = half / (right - left)
            eyes = [(cx + s * round((x - left) * factor), y, round(w * factor), h) for s in (-1, 1)]
            muzzle = cy + 20
            snout = _oval(cx, muzzle, 29, 17, a.skin)
            d = ImageDraw.Draw(snout)
            d.arc((cx - 26, muzzle - 14, cx + 26, muzzle + 15), 15, 170, a.shade, 3)
            for s in (-1, 1):
                mx = cx + s * 10
                d.ellipse((mx - 3, muzzle - 7, mx + 3, muzzle + 7), "#2c1a17")
            head.alpha_composite(snout)
        else:
            head = _oval(cx, cy - 1, half - 9, 72, a.skin)
            # Keep the same ears, braided band and crown fibres when turning away.
            sides = cut(face, ear)
            cap = cut(face, crown)
            head.alpha_composite(_twin(_over(sides, cap), left, right, cx, half))
            pen = ImageDraw.Draw(head)
            band = "#5d402e" if a.foreman else "#25463b"
            curve = [(cx + i, cy - 10 - i * i / 480) for i in range(-75, 76, 5)]
            pen.line(curve, "#241c18", width=18, joint="curve")
            pen.line(curve, band, width=12, joint="curve")
            for px, py in curve[1::2]:
                pen.line((px - 4, py - 5, px + 3, py + 4), "#b19357", 3)
                pen.line((px, py - 5, px + 7, py + 4), "#251b18", 2)
            for s in (-1, 1):
                _hatch(head, cx + 30 * s, cy + 48, s * 9, -10, 6, s * 6, -2, a.shade)
                _hatch(head, cx + 74 * s, cy + 21, -3 * s, 18, 5, s * 4, -3, a.shade)
                _hatch(head, cx + s * 6, cy + 38, 8 * s, 18, 4, s * 4, -2, a.shade)
            eyes = []
        head = _round_cut(head, [(cx - half, cy - 108), (cx + half, cy - 108),
                                 (cx + half, cy + 27), (cx, cy + 104),
                                 (cx - half, cy + 27)])
    r.part("head", ink(head, 1), a.neck, "body", z=6)
    if a.side:
        r.part("ear",flap,hinge,"head",z=6.1)
    if eyes:
        r.part("lids", _lid(eyes, a.skin), a.neck, "head", z=7, visible=False)


def _limbs(r, a, upper, lower, arm, offset, hip, sole, leg, knee=None, shin=None, toes=None):
    """Use the unobscured foreground limb as the donor for its foreshortened mate."""
    shoulder, elbow, hand = arm
    a.arms, a.legs = {}, {}
    for name, side in (("far", -1), ("near", 1)):
        mirror = side < 0 and r.view != "side"
        sx = shoulder[0] if r.view == "side" else a.cx + offset // 2
        if side < 0:
            sx -= offset
        lx = hip[0] if side > 0 else 2 * a.cx - hip[0]

        def arm_point(p):
            return sx + (-1 if mirror else 1) * (p[0] - shoulder[0]), p[1]

        def leg_point(p):
            return lx + (-1 if mirror else 1) * (p[0] - hip[0]), p[1]

        def copy(im, pivot, x):
            if mirror:
                im = ImageOps.mirror(im)
            if side < 0 and r.view == "side":
                im = ImageEnhance.Brightness(im).enhance(.78)
            return _move(im, x - (400 - pivot[0] if mirror else pivot[0]))

        z = -4 if side < 0 and r.view == "side" else 4
        if r.view == "back":
            z = -3
        a.arms[name] = tuple(map(arm_point, arm))
        r.part(name + "_arm", copy(upper, shoulder, sx), arm_point(shoulder), "body", z=z)
        forearm = cut(lower,[(89,217),(219,217),(219,300),(112,290)]) if a.monkey else lower
        r.part(name + "_wrist", copy(forearm, shoulder, sx), arm_point(elbow), name + "_arm",
               z=z + 1 if z < 0 else 9)
        if a.monkey:
            fingers = cut(lower,[(51,214),(118,214),(102,278),(134,290),(139,333),(52,330)])
            r.part(name+"_fingers",copy(fingers,shoulder,sx),arm_point(hand),name+"_wrist",z=z+1.5 if z<0 else 9.1)
        a.legs[name] = (leg_point(hip), leg_point(sole))
        leg_art = copy(leg,hip,lx)
        if a.pig:
            ankle = (lx,sole[1]-14)
            shank = cut(leg_art,[(0,0),(400,0),(400,ankle[1]+6),(0,ankle[1]+6)])
            tip = cut(leg_art,[(0,ankle[1]-5),(400,ankle[1]-5),(400,400),(0,400)])
            r.part(name+"_thigh",shank,leg_point(hip),z=-6.3+side,visible=False)
            r.part(name+"_leg",shank,leg_point(hip),z=-6+side)
            r.part(name+"_foot",tip,ankle,name+"_leg",z=-5.8+side)
        elif a.rabbit:
            lap = (lx,328)
            ankle = leg_point((230,363))
            thigh = cut(leg_art,[(0,0),(400,0),(400,340),(0,340)])
            shin = cut(leg_art,[(0,315),(400,315),(400,369),(0,369)])
            paw = cut(leg_art,[(0,355),(400,355),(400,400),(0,400)])
            r.part(name+"_leg",shin,lap,z=-6+side)
            r.part(name+"_thigh",thigh,leg_point(hip),name+"_leg",z=-5.9+side)
            r.part(name+"_foot",paw,ankle,name+"_leg",z=-5.8+side)
        else:
            r.part(name + "_leg", leg_art, leg_point(hip), z=-6 + side)
        if knee:
            r.part(name + "_ankle", copy(shin, hip, lx), leg_point(knee), name + "_leg", z=-5 + side)
            r.part(name + "_foot", copy(toes, hip, lx), leg_point(sole), z=-4 + side)


def _pig_body(r, a, torso):
    # Overlap beneath the belt. The hips stay on the feet while the chest turns.
    hinge = a.cx,a.waist
    top = cut(torso,[(0,0),(400,0),(400,a.waist+21),(0,a.waist+21)])
    pelvis = cut(torso,[(0,a.waist-20),(400,a.waist-20),(400,400),(0,400)],1)
    r.part("body",top,hinge)
    r.part("belt",pelvis,hinge,"body",1)


def _pig(r, a):
    im = a.src
    if r.key == "pet_pigman_base":
        a.cx, a.waist, a.neck = 237, 281, (183, 173)
        a.skin, a.shade = "#c68b82", "#825149"
        mane = cut(im, [(157, 12), (373, 8), (374, 205), (336, 241), (201, 216), (137, 101)])
        chest = cut(im, [(151, 191), (249, 158), (264, 259), (257, 319),
                         (171, 321), (177, 298), (155, 268)])
        fringe = cut(im, [(179, 301), (208, 313), (254, 315), (255, 360), (164, 363)])
        torso = _over(_oval(244, 192, 103, 131, a.skin), mane, chest, fringe,
                      _move(ImageOps.mirror(fringe), 91))
        if r.view != "side":
            torso = _twin(torso, 243, 353, a.cx, 102)
        _pig_body(r,a,torso)
        _pig_head(r, a, [(16, 55), (148, 50), (204, 43), (231, 75), (281, 69),
                         (280, 126), (225, 137), (193, 172), (186, 208), (168, 226),
                         (133, 232), (93, 228), (34, 213)],
                  (61, 278), (103, 137, 12, 15), 129,
                  [(53, 39), (249, 42), (232, 143), (145, 124), (67, 113)],
                  [(163, 72), (228, 60), (230, 135), (195, 171)])
        upper = _round_cut(im, [(246, 185), (260, 170), (286, 155), (321, 159), (346, 186),
                                (344, 228), (329, 253), (288, 267), (268, 245), (266, 217)])
        lower = _round_cut(im, [(268, 237), (288, 214), (325, 218), (342, 229), (339, 248),
                                (326, 272), (303, 295), (288, 320), (279, 336), (263, 332),
                                (259, 319), (263, 289), (269, 261)])
        arm, offset, hip = ((294, 194), (302, 246), (275, 317)), 121, (269, 327)
        leg = cut(im, [(258, 358), (285, 358), (284, 391), (254, 391)])
        leg = _over(_oval(270, 349, 13, 26, a.skin), leg)
    elif r.key.endswith("moon_pig"):
        a.cx, a.waist, a.neck = 204, 280, (150, 146)
        a.skin, a.shade = "#bda29a", "#846962"
        torso = cut(im, [(90, 184), (123, 96), (148, 14), (320, 0), (321, 141),
                         (262, 130), (215, 177), (220, 223), (251, 248), (262, 305),
                         (270, 320), (302, 360),
                         (107, 364), (121, 286), (121, 260), (101, 234), (81, 224)])
        pelt = _oval(211, 194, 87, 101, a.skin)
        _hatch(pelt, 226, 146, 10, 14, 9, 6, -1, a.shade)
        _hatch(pelt, 252, 231, 12, 9, 8, 3, -3, a.shade)
        _side_vest(pelt, (215, 138), (250, 254), 281, "#77543e")
        braid = cut(im, [(240, 247), (257, 242), (271, 265), (281, 320),
                         (259, 343), (242, 325)])
        torso = _over(pelt, torso, braid)
        if r.view != "side":
            torso = _twin(torso, 176, 287, a.cx, 94)
            if r.view == "back":
                torso.alpha_composite(_panel(a.cx, 216, 76, 83, "#715036"))
        _pig_body(r,a,torso)
        _pig_head(r, a, [(45, 88), (80, 22), (190, 12), (247, 75), (237, 112),
                         (192, 123), (166, 154), (136, 171), (85, 165), (55, 141)],
                  (78, 235), (107, 105, 11, 12), 116,
                  [(64, 22), (235, 10), (239, 103), (85, 86)],
                  [(172, 45), (236, 57), (207, 121)])
        upper = cut(im, [(211, 167), (262, 133), (311, 129), (353, 171),
                         (349, 232), (302, 254), (258, 247), (224, 222)])
        lower = _round_cut(im, [(262, 229), (303, 207), (335, 225), (326, 274), (304, 290),
                                (294, 313), (283, 321), (271, 319), (270, 291), (258, 264)])
        arm, offset, hip = ((267, 174), (293, 231), (282, 302)), 136, (251, 326)
        leg = cut(im, [(237, 356), (264, 357), (268, 392), (237, 392)])
        leg = _over(_oval(251, 351, 13, 24, a.skin), leg)
    else:
        a.foreman = True
        a.cx, a.waist, a.neck = 224, 279, (159, 149)
        a.skin, a.shade = (("#d6c199", "#986e4d") if r.key.endswith("shiny")
                           else ("#bd867d", "#825046"))
        # Rebuild the nape and far shoulder under the original, painted-on mallet.
        back = _oval(219, 172, 94, 127, a.skin)
        _hatch(back, 146, 159, 11, 23, 20, 5, -3, a.shade)
        _hatch(back, 206, 78, 3, 15, 11, 4, 1, a.shade)
        _hatch(back, 281, 152, 4, 17, 5, 4, 6, a.shade)
        _side_vest(back, (218, 96), (254, 249), 298, "#684332")
        coat = cut(im, [(130, 189), (159, 183), (197, 180), (223, 145), (243, 133),
                        (215, 209), (263, 235), (284, 271), (292, 298), (338, 336),
                        (316, 352), (293, 359), (232, 358), (220, 372), (181, 360),
                        (126, 358), (132, 325), (152, 313), (165, 302), (158, 273),
                        (124, 267), (138, 231)])
        mane = cut(im, [(143, 47), (153, 14), (210, 27), (261, 72), (229, 91),
                        (199, 75), (177, 62), (150, 58)], 2)
        straps = cut(im, [(195, 193), (201, 181), (220, 139), (241, 122),
                          (221, 172), (212, 199)])
        torso = _over(back, mane, straps, coat)
        if r.view != "side":
            torso = _twin(torso, 192, 309, a.cx, 105)
            if r.view == "back":
                torso.alpha_composite(_panel(a.cx, 204, 85, 87, "#5b402f"))
        _pig_body(r,a,ink(torso,1))
        _pig_head(r, a, [(56, 51), (150, 32), (222, 88), (225, 112), (202, 144),
                         (189, 174), (155, 183), (101, 183), (87, 170), (65, 165)],
                  (83, 228), (107, 121, 10, 12), 116,
                  [(78, 41), (145, 28), (219, 86), (222, 110), (90, 94)],
                  [(153, 63), (205, 85), (202, 119), (179, 134)])
        upper = _round_cut(im, [(220, 164), (240, 129), (255, 115), (284, 102), (306, 107),
                                (320, 117), (343, 139), (373, 186), (373, 219), (336, 249),
                                (291, 246), (256, 218), (237, 185)])
        lower = _round_cut(im, [(275, 221), (307, 192), (355, 208), (348, 247), (332, 276),
                                (322, 291), (303, 309), (291, 297), (280, 246)])
        arm, offset, hip = ((282, 158), (312, 222), (306, 289)), 128, (275, 326)
        leg = cut(im, [(262, 357), (288, 358), (289, 391), (264, 391)])
        leg = _over(_oval(274, 350, 13, 25, a.skin), leg)
    elbow = arm[1]
    joint = _oval(*elbow, 31, 24, a.skin, width=1)
    _limbs(r, a, ink(_over(joint, upper), 1), ink(_over(joint, lower), 1),
           arm, offset, hip, (hip[0], 378), leg)
    axe = ImageOps.mirror(r.props["work_axe"])
    h = 210 if a.foreman else 201
    axe = axe.resize((round(axe.width * h / axe.height), h), Image.Resampling.LANCZOS)
    a.grip = (axe.width * .775, h * .794)
    r.part("slot_tool", axe, a.grip, z=8, visible=False)
    r.part("slot_sweep",brush(),(20,0),z=7,visible=False)
    grip = _oval(21, 20, 17, 14, "#51372e")
    pen = ImageDraw.Draw(grip)
    pen.line((8, 20, 18, 22, 25, 19, 31, 20), "#211713", 3)
    pen.line((11, 14, 19, 16, 29, 13), "#a18264", 2)
    r.part("grip", grip, (21, 20), z=10, visible=False)
    r.part("brace", ImageEnhance.Brightness(grip).enhance(.78), (21, 20), z=10, visible=False)
    r.socket("slot_gear","body",(a.cx-(22 if a.side else 0),a.waist-49),76)
    r.socket("slot_pack","body",(a.cx+(68 if a.side else 0),a.waist-80),139)
    r.action("chop",lambda f:woodcut.draw(f,a))
    if a.foreman:
        for key in ("idle","walk","run","hit","frozen","attack"):
            r.action(key,lambda f:woodcut.draw(f,a))


def _rabbit(r, a):
    # The garden forms share the same anatomy, printed a few pixels higher.
    plain = r.key == "pet_bunnyman"
    if plain:
        im, skin, waist = a.src, "#dcc9b8", 255
    else:
        im = _move(a.src, 4 if r.key.endswith("shiny") else 3, 5)
        skin = "#a99495" if r.key.endswith("shiny") else "#cfb6a5"
        waist = 258
    a.cx, a.waist, a.neck = 204, waist, (179, 173)
    a.skin = skin

    ruff = cut(im, [(166, 159), (192, 125), (228, 148), (250, 204), (227, 210),
                    (207, 189), (194, 211), (166, 226), (152, 184)])
    flank = _oval(196, 236, 44, 62, skin)
    _hatch(flank, 170, 249, 5, 16, 8, 6, 1, "#634943")
    if plain:
        skirt = cut(im, [(173, 267), (193, 265), (243, 243), (255, 263), (244, 301),
                         (217, 311), (176, 307)])
        tail = cut(im, [(247, 277), (280, 249), (282, 310), (247, 308)])
    else:
        skirt = cut(im, [(137, 252), (173, 247), (193, 256), (239, 235), (257, 257),
                         (258, 308), (216, 333), (129, 339), (154, 302)])
        tail = cut(im, [(249, 271), (270, 236), (298, 304), (249, 303)])
    if r.view != "side":
        flank = _move(flank, 8)
        ruff = _twin(ruff, 176, 248, a.cx, 51)
        skirt = _twin(skirt, 171 if not plain else 187, 252, a.cx, 55)
        if r.view == "back" and not plain:
            flank.alpha_composite(_panel(a.cx, 234, 41, 45, "#755337"))
    r.part("body", _over(flank, ruff, skirt), (a.cx, a.waist))
    tail_xy = (250, 284)
    if r.view == "back":
        tail, tail_xy = _move(tail, -58, 4), (192, 288)
    if r.view == "front":
        tail, tail_xy = _move(tail, -58, -30), (192, 254)
    r.part("tail", ink(tail, 1), tail_xy, "body", z=8 if r.view == "back" else -8)

    head = cut(im, [(116, 89), (197, 113), (234, 75), (278, 85), (256, 144),
                    (213, 140), (197, 165), (165, 178), (129, 170)])
    if r.key.endswith("shiny"):
        head = erase(head, [(116, 112), (137, 112), (137, 133), (116, 133)])
    ear = cut(im, [(150, 14), (191, 14), (195, 117), (180, 116), (178, 80)])
    other = cut(im, [(114, 22), (140, 21), (164, 58), (174, 93), (173, 117), (151, 112)])
    if r.view == "side":
        eyes = [(156, 136, 8, 9)]
        pivots = ((180, 116), (164, 112))
    else:
        a.neck = (a.cx, 166)
        pivots = ((218, 116), (190, 116))
        ear = _move(ear, 38)
        other = _move(ImageOps.mirror(ear), 8)
        head = _over(_oval(a.cx, 140, 43, 35, skin), _twin(head, 139, 222, a.cx, 59))
        eyes = [(a.cx + s * 13, 136, 7, 9) for s in (-1, 1)]
        if r.view == "back":
            cap = cut(head, [(124, 74), (279, 69), (269, 133), (140, 127)])
            head = _over(_oval(a.cx, 140, 43, 35, skin), cap)
            _hatch(head, 175, 146, 10, 13, 8, 6, 1, "#755548")
    r.part("head", ink(head, 1), a.neck, "body", z=6)
    if r.view != "back":
        r.part("lids", _lid(eyes, skin), a.neck, "head", z=7, visible=False)
    for name,image,pivot,layer in (("ear",ear,pivots[0],5),("other_ear",other,pivots[1],4)):
        art = ink(image,1)
        root = cut(art,[(0,61),(400,61),(400,400),(0,400)])
        tip = cut(art,[(0,0),(400,0),(400,75),(0,75)])
        left,_,right,_ = art.crop((0,65,400,72)).getbbox()
        r.part(name,root,pivot,"head",z=layer)
        r.part(name+"_tip",tip,((left+right)*.5,68),name,z=layer+.1)

    upper = _round_cut(im, [(197, 179), (216, 168), (241, 189), (252, 223),
                            (224, 235), (215, 214), (203, 201)])
    lower = _round_cut(im, [(174, 248), (194, 228), (220, 215), (243, 213), (245, 236),
                            (234, 243), (204, 259), (180, 267), (174, 262)])
    if not plain:
        lower = cut(lower, [(171, 230), (244, 197), (246, 226), (223, 237),
                            (203, 242), (190, 250), (180, 254), (162, 254)])
        lower = _over(_oval(185, 249, 9, 8, skin, width=2), lower)
    arm = ((212, 190), (227, 226), (184, 256))
    if plain:
        leg = cut(im, [(193, 270), (241, 256), (257, 293), (244, 322),
                       (240, 347), (251, 386), (203, 389), (217, 346), (199, 317)])
    else:
        leg = cut(im, [(221, 316), (253, 296), (239, 346), (255, 378),
                       (197, 380), (218, 344)])
        leg = _over(_oval(226, 311, 16, 31, skin), leg)
    _limbs(r, a, ink(upper, 1), ink(lower, 1), arm, 54, (227, 288), (230, 377), leg)
    # Separate the metal spade from the seed pouch in the prop drawing.
    tool = ImageOps.mirror(r.props["work_trowel"]).resize((126, 156), Image.Resampling.LANCZOS)
    tool = cut(tool, [(29, 0), (77, 0), (84, 58), (126, 78), (126, 156),
                      (91, 151), (78, 129), (74, 110), (63, 86), (59, 65), (51, 52)])
    a.grip = (58, 38)
    r.part("slot_tool", ink(tool, 1), a.grip, z=8, visible=False)


def _monkey(r, a):
    plain = r.key == "pet_shadow_monkey"
    im = _move(a.src, 0, -8 if plain else 1)
    a.cx, a.waist, a.neck = 212, 228, (135, 178)
    light = r.key.endswith("shiny")
    color = "#8c8186" if light else "#493639"
    back = cut(im, [(107, 130), (176, 88), (223, 107), (262, 151), (291, 205), (291, 231),
                    (266, 245), (211, 237), (168, 232), (139, 203)])
    plume = cut(im, [(274, 251), (304, 211), (306, 192), (246, 133), (249, 80),
                     (276, 29), (389, 9), (396, 261), (280, 282)])
    head = cut(im, [(7, 28), (168, 37), (168, 81), (207, 105), (170, 135),
                    (168, 170), (139, 218), (96, 210), (60, 224), (18, 190)])
    eyes = [(48, 172, 13, 15), (96, 172, 22, 22)]
    tail_xy = (276, 261)
    if r.view == "side":
        a.cx = 202
    else:
        a.neck = (200, 202)
        a.cx = 200
        back = _twin(back, 182, 304, 200, 82)
        head = _twin(head, 62, 162, 200, 86)
        eyes = [(200 + s * 30, 172, 19, 22) for s in (-1, 1)]
        if r.view == "back":
            head = _over(_oval(200, 157, 78, 57, color),
                         _twin(cut(im, [(117, 25), (210, 60), (190, 122),
                                        (124, 155), (48, 133), (65, 92)]), 78, 183, 200, 91))
            fur = cut(im, [(166, 135), (201, 119), (256, 170), (236, 200), (182, 225)])
            head.alpha_composite(_twin(fur, 176, 256, 200, 78))
            plume, tail_xy = _move(plume, -37, 7), (239, 268)
        else:
            plume, tail_xy = _move(plume, -36), (240, 261)
    r.part("body", _over(_oval(a.cx, 204, 63, 46, color), back), (a.cx, a.waist))
    r.part("head", ink(head, 1), a.neck, "body", z=6)
    if r.view != "back":
        r.part("lids", _lid(eyes, "#302729", dark=True), a.neck, "head", z=7, visible=False)
    plume = ink(plume,1)
    z = 11 if r.view=="back" else -8
    stem = cut(plume,[(0,149),(400,149),(400,400),(0,400)])
    tip = cut(plume,[(0,0),(400,0),(400,172),(0,172)])
    left,_,right,_ = plume.crop((0,151,400,167)).getbbox()
    r.part("tail",stem,tail_xy,"body",z=z)
    r.part("tail_tip",tip,((left+right)*.5,157),"tail",z=z+.1)
    upper = _round_cut(im, [(139, 182), (174, 190), (188, 231), (207, 274), (181, 295),
                            (167, 266), (150, 230)])
    lower = cut(im, [(68, 268), (85, 251), (95, 226), (147, 244), (175, 254),
                     (202, 282), (178, 295), (149, 278), (109, 264), (96, 283),
                     (122, 306), (99, 327), (64, 304)])
    arm = ((162, 200), (185, 273), (101, 246))
    thigh = _round_cut(im, [(218, 238), (249, 217), (294, 243), (272, 290), (236, 318),
                            (247, 334), (203, 321), (206, 298), (214, 274)])
    shin = cut(im, [(215, 294), (290, 303), (308, 357), (267, 358),
                    (248, 342), (228, 328), (209, 327)])
    toes = cut(im, [(210, 351), (246, 354), (270, 344), (317, 348), (319, 386), (210, 389)])
    if plain:
        toes = _move(toes, 0, 8)
    hip = (251, 242) if r.view == "side" else (240, 242)
    _limbs(r, a, ink(upper, 1), ink(lower, 1), arm, 53 if r.view == "side" else 118,
           hip, (275, 354), ink(thigh, 1), (218, 309), ink(shin, 1), ink(toes, 1))


def _blend(a, b, weight):
    return tuple(x + (y - x) * weight for x, y in zip(a, b))


def _silhouette(part):
    # The extrema of each narrow column suffice to project the ink onto the floor.
    alpha = part.image.getchannel("A").point(lambda v: 255 if v >= 64 else 0)
    x0 = part.center[0] - alpha.width / 2
    y0 = part.center[1] - alpha.height / 2
    edge = []
    for x in range(0, alpha.width, 5):
        bounds = alpha.crop((x, 0, x + 5, alpha.height)).getbbox()
        if bounds:
            edge.extend(((x0 + x + 2, y0 + bounds[1]), (x0 + x + 2, y0 + bounds[3])))
    return edge


def _bottom(f, a, name):
    _, b, _, d, _, y = f.matrix(name)
    return y + max(b * u + d * v for u, v in a.edge[name])


_BOUND = Path((0,7,-13,0),(.11,19,-18,-5),(.24,0,-15,3),
              (.43,-38,-8,7),(.56,-50,-4,5),(.72,-34,-5,-2),(.92,-4,-11,-4),period=1)
_LOPE = Path((0,-6,7),(.13,15,3),(.28,2,-8),(.44,-19,-12),
             (.62,-29,-2),(.78,-16,6),(.94,-2,8),period=1)
_BOX = Path((0,67,145),(.12,36,126),(.22,15,105),(.30,40,129),(.41,110,158),
            (.50,152,182),(.56,157,186),(.68,106,151),(.83,63,125),period=1)


def _feet(f, a, p):
    motion = None
    if p.move:
        if a.pig:
            motion = gait(f,2,.335 if p.run else .57,36 if p.run else 23)
        elif a.rabbit:
            motion = gait(f,2,.318 if p.run else .54,75 if p.run else 29)
        else:
            motion = gait(f,2,.26 if p.run else .47,81 if p.run else 39)
    for i, name in enumerate(("near", "far")):
        hip, sole = a.legs[name]
        x, y = f.point("body", hip)
        x0, y0 = sole
        # A flat stance advances the foot by the travelling distance of the actor.
        step = up = roll = 0
        if motion:
            lag = .057 if a.rabbit and p.run else .13 if a.monkey and p.run else .5
            step,up,roll = motion.step(i*lag)
        spread = (1 if not i else -1) * ((31 if a.pig else 18)*p.rest)
        if a.monkey and a.side:
            x0 = 242 - 36*i
        tx = x0 + p.base + spread + (step if a.side else step*.08)
        ty = y0 + up + (0 if a.side else min(0,(-1 if a.back else 1)*step*.17))
        if a.rabbit and p.move:
            if a.side:
                x += .26*step
            y = min(y,ty-80)
        tx, ty = _blend((tx, ty), f.point("body", sole), p.fall)
        leg = name + "_leg"
        if a.monkey and not p.fall:
            # Compress through the heel. Extending the same rigid shin at
            # maximum reach used to make both feet drift with the torso.
            hinge = f.rig.parts[name+"_ankle"].pivot
            toe = name+"_foot"
            if a.side and p.run:
                # Follow the passing foot with the hip, not the planted toe.
                x += .28*step
            x,y = x,min(y,ty-81)
            vx,vy = tx-x,ty-y
            bend = (1 if a.side or not i else -1)*max(17,69-.33*hypot(vx,vy))
            knee = x+.52*vx-bend,y+.42*vy+.13*bend
            f.fit(leg,hip,hinge,(x,y),knee)
            f.fit(name+"_ankle",hinge,sole,knee,(tx,ty))
            f.place(toe,joint(sole,tx-sole[0],ty-sole[1],roll*.8 if a.side else 0,1,1))
        elif a.monkey:
            dx, dy = x - hip[0], y - hip[1]
            f.ik(leg, name + "_ankle", sole, (tx - dx, ty - dy), bend=1 if a.side or not i else -1)
            u, v = f.matrix(leg)[:2]
            f.set(leg, dx=dx, dy=dy, angle=degrees(atan2(v, u)))
            foot_x, foot_y = f.point(name + "_ankle", sole)
            f.set(name + "_foot", dx=foot_x - sole[0], dy=foot_y - sole[1],
                  angle=.62 * up + 78 * p.fall)
        else:
            # Scale only the shank to keep the toes planted as the hips turn.
            dx, dy = tx - x, max(16 * (1 - p.fall), ty - y)
            angle = degrees(atan2(-dx, dy))
            length = hypot(dx, dy) / (sole[1] - hip[1])
            if not (p.fall or p.rest):
                plant(f,name,hip,(x,y),(tx,ty),roll if a.side else 0,44 if a.pig else 0)
            else:
                f.place(leg,joint(hip,x-hip[0],y-hip[1],angle,1,max(.55,min(2.05 if a.pig else 1.5,length))))


def _reach(f, a, name, target, advance=0, drop=0):
    """Turn the shoulder around the chest before solving elbow and wrist."""
    bend = -1 if name == "near" or a.side else 1
    arm, wrist = name + "_arm", name + "_wrist"
    hand = a.arms[name][2]
    if advance or drop:
        m = f.matrix("body")
        tx = target[0] + advance * m[0] - drop * m[2]
        ty = target[1] + advance * m[1] - drop * m[3]
        f.ik(arm, wrist, hand, (tx, ty), bend)
        local = f.local[arm]
        f.set(arm, dx=-advance, dy=drop, angle=degrees(atan2(local[1], local[0])))
    else:
        f.ik(arm, wrist, hand, target, bend)


def _spell(f, a):
    """Cup the charge and push it out, or draw both forearms up into a brace."""
    t, guard = f.phase, f.action == "guard"
    gather = pulse(t, 0, .29, .5)
    contact = pulse(t, .31, .5, .91)
    rebound = pulse(t, .5, .65, .92)
    hold = smooth(t / .44) * smooth((1 - t) / .34)
    base = 200 - a.cx
    if guard:
        strength = .78 * hold + .22 * contact
        dx = 12 * contact - 4 * gather
        dy = (19 if a.pig else 38) * strength - 7 * gather
        tilt = 8 * contact - 5 * gather
        nod = -18 * strength + 5 * rebound
    else:
        strength = contact
        dx = 14 * gather - (29 if a.pig else 20) * contact + 7 * rebound
        dy = 11 * gather - (17 if a.rabbit else 11) * contact + 8 * rebound
        tilt = 8 * gather - (14 if a.monkey else 9) * contact
        nod = -11 * gather + 16 * contact - 7 * rebound
    if not a.side:
        dx, tilt, nod = 0, 0, nod * .36
    torso = dict(dx=base + dx, angle=tilt, sy=1 - (.09 if guard else .025) * strength)
    f.set("body", dy=dy, **torso)
    if a.pig:
        dy -= max(0, _bottom(f, a, "body") - 354 - (11 * strength if guard else 0))
        f.set("body", dy=dy, **torso)
    f.set("head", dy=6 * gather + (9 if guard else -6) * strength, angle=nod)
    if not a.back and (guard and .39 < t < .58 or not guard and .23 < t < .34):
        f.show("lids")
    if a.rabbit:
        flick = (38 * hold if guard else -18 * gather + 24 * contact) - 12 * rebound
        f.set("ear", angle=flick + (0 if a.side else 27))
        f.set("other_ear", angle=.68 * flick - (5 if a.side else 27) - 9 * rebound)
        f.set("tail", angle=-.65 * flick)
    if a.monkey:
        f.set("tail", angle=(-22 * hold if guard else 14 * gather - 21 * contact) + 14 * rebound)
    _feet(f, a, SimpleNamespace(move=False, run=False, base=base, wind=gather,
                                reach=strength, rest=0, fall=0))

    for name, side in (("near", 1), ("far", -1)):
        shoulder, _, palm = a.arms[name]
        if a.side:
            relaxed = f.point("body", palm)
            charge = (132 + 24 * side, 210 if a.pig else 188)
            if guard:
                left = 64 if a.pig else 118 if a.rabbit else 56
                height = 182 if a.pig else 156 if a.rabbit else 124
                result = (left + side * 31, height + 21 * side)
            else:
                left = 3 if a.pig else 65 if a.rabbit else 15
                result = (left + side * 16, 227 + side * (22 if a.pig else 15))
            slide = (106 if a.pig else 31 if a.rabbit else 19) if name == "near" else 0
            advance = slide * (.45 * gather + strength)
        else:
            relaxed = f.point("body", (shoulder[0] + side * 12, palm[1] + (52 if a.monkey else 0)))
            width = 56 if a.rabbit else 103
            charge_width = width if a.back or (guard and a.monkey) else 19
            charge = (200 + side * charge_width, 246 if a.pig else 217)
            if guard:
                if a.back:
                    result = (200 + side * (width + 45), 102)
                elif a.pig:
                    result = (200 + side * 19, 196 + side * 7)
                else:
                    result = (200 + side * 68, 203 if a.rabbit else 99)
            else:
                result = (200 + side * (width + 41 if a.back else width * .44),
                          (148 if a.back else 224) + 9 * side)
            advance = 0
        target = _blend(_blend(relaxed, charge, gather), result, strength)
        if a.back or (guard and a.monkey and not a.side):
            # Keep the palms outside the shoulder pivot on the way up and down.
            clearance = 34 if a.back else 48
            target = (target[0] + clearance * side * sin(pi * strength), target[1])
        _reach(f, a, name, target, advance, (-.1 if guard else .35) * advance)


def _arms(f, a, p):
    for near, name in ((True, "near"), (False, "far")):
        side = 1 if near else -1
        shoulder, _, hand = a.arms[name]
        advance = 0
        rhythm = f.phase*2
        velocity = cos(2 * pi * (rhythm - .04)) * (1.46 if p.run else 1) if p.move else 0
        if a.side:
            swing = 40 if a.pig else 32
            x = hand[0] + side * velocity * swing
            y = hand[1] - abs(velocity) * 8 - p.breath * 3
            if a.monkey:
                x += 39 + 25 * velocity * side
                y += 13 - side * 34 * velocity
            if not near and a.pig:
                x -= 13
        else:
            x = shoulder[0] + side * (39 if a.pig else 9)
            y = hand[1] + side * velocity * 18 - p.breath * 3
            if a.monkey:
                x = shoulder[0] + side * 18
                y += 52
        target = f.point("body", (x, y))
        if a.rabbit and a.side and p.attack:
            if near:
                upper,lower = _BOX(f.phase)
                f.set("near_arm",dx=-23*p.reach,dy=5*p.reach,angle=upper-67)
                f.set("near_wrist",angle=lower-145-(upper-67))
                f.markers["impact"] = f.point("near_wrist",hand)
            else:
                f.set("far_arm",angle=22*p.wind-24*p.reach)
                f.set("far_wrist",angle=33*p.wind+16*p.reach)
            continue
        if a.monkey and p.move:
            # The long forelimbs catch the leap, then push back into a fold.
            path = gait(f,2,.21 if p.run else .35,72 if p.run else 43)
            lead = (.49 if p.run else .26) + (0 if near else (.12 if p.run else .5))
            step,lift,roll = path.step(-lead)
            elbow = a.arms[name][1]
            root = f.point("body",shoulder)
            if a.side:
                x,y = 117+side*21+step,301+lift-(0 if near else 7)
            else:
                x,y = 200+side*(78-.18*lift),303+lift+min(0,step*.19)
            ex = root[0]*.46+x*.54 + (36 if a.side else side*18)
            if a.side:
                # Keep clearance for the wrist as the long fingers pass under the chest.
                ex = max(x+48,ex) + (6 if p.run else 0)
            else:
                ex = x+side*max(51,abs(ex-x))
            knee = ex,max(root[1]+42,.55*root[1]+.45*y+19+.18*lift)
            f.fit(name+"_arm",shoulder,elbow,root,knee)
            f.fit(name+"_wrist",elbow,hand,knee,(x,y))
            f.place(name+"_fingers",joint(hand,x-hand[0],y-hand[1],roll*.46,1,1))
            continue
        if p.attack:
            if a.side:
                target = _blend(target, f.point("body", (shoulder[0] + 64, shoulder[1] + 32)), p.wind)
                if near:
                    advance = (107 if a.pig else 34) * p.reach
                    target = _blend(target, (-64, 259 if a.pig else 246), p.reach)
                    if a.pig or a.monkey:
                        # A shallow underhand arc avoids folding onto the shoulder.
                        drop = 37 if a.pig else 24
                        target = target[0],target[1]+drop*pulse(f.phase,.13,.29,.46)
                else:
                    target = _blend(target, (112, 279), p.reach)
            else:
                target = _blend(target, (200 + side * 30, 242), p.reach)
        elif p.job:
            if a.side:
                reach = 100 if a.rabbit else 70
                height = 309 if a.monkey else 335 if p.pick else 291
                target = _blend(target, (reach + (14 if near else -18), height), p.reach)
            else:
                target = _blend(target, (200 + side * 29, 237 if a.back else 317 if a.monkey else 330), p.reach)
            if p.lift:
                # Bring both hands back together before releasing the load.
                center = (127 if a.pig else 147) if a.side else 200
                target = _blend(target, (center + side * 25, 246 if a.pig else 232), p.lift)
            if a.rabbit:
                tool_angle = 112 + 26 * p.reach
        if p.rest:
            offset = (67 if a.pig else 38) if a.side else side * 34
            drop = 38 if a.monkey else 103 if a.pig else 72
            target = _blend(target, f.point("body", (shoulder[0] - offset, shoulder[1] + drop)), p.rest)
        if p.fall:
            target = _blend(target, f.point("body", (shoulder[0] - 42, shoulder[1] + 49)), p.fall)
        _reach(f, a, name, target, advance, .34 * advance)
        trowel = a.rabbit and f.action in ("tend", "dig")
        if near and trowel and p.rest < .15 and p.fall < .21:
            x, y = f.point("near_wrist", hand)
            f.set("slot_tool", dx=x - a.grip[0], dy=y - a.grip[1], angle=tool_angle-67,
                  z=-4 if a.back else 8, visible=True)


def _pose(f, a):
    t, action = f.phase, f.action
    move = action in ("walk", "run")
    run = action == "run"
    attack = action == "attack"
    job = action in ("work", "pick", "tend", "haul", "dig")
    pick = action in ("pick", "haul", "dig")
    wave = 2 * pi * t * (2 if move else 1)
    breath = sin(wave)
    impact = pulse(t, .18, .50, .92 if job else .83)
    reach = impact if job or attack else 0
    wind = pulse(t, 0, .2, .49) if attack else 0
    lift = pulse(t, .5, .75, 1) if pick else 0
    rest = smooth(f.sleep)
    fall = smooth((t - .13) / .73) if action == "death" else 0
    knock = pulse(t, 0, .22, .81) if action in ("hit", "death") else 0
    if action == "frozen":
        breath = 0
    base = 200 - a.cx
    p = SimpleNamespace(move=move, run=run, attack=attack, job=job, pick=pick, lift=lift,
                        wind=wind, reach=reach, rest=rest, fall=fall, base=base, breath=breath)
    nod = breath * 2
    tilt = 1.6 * breath
    dx, dy = 0, -3.5 * breath
    if move:
        gait = cos(2*wave-.8) if a.pig else sin(2 * wave - .32)
        dy = (-15 if a.pig and run else -3) + gait * (17 if run else 9)
        dx = 4 * sin(wave) if a.side else 10 * sin(wave)
        tilt = -5 - 4 * gait if a.side else 4 * cos(wave)
        nod = (6 if a.pig else 4) * cos(2 * wave + .3)
        if a.pig:
            cfg = getattr(f,"direction",{})
            dy += (cfg.get("bounce_y",1)-1)*(17 if run else 9)*(gait-1)
            tilt += cfg.get("sway_degrees",0)*sin(wave)
        if a.rabbit and run:
            dy,tip,nod = _BOUND(t*2)
            tilt = tip if a.side else .2*tip
        elif a.monkey and run:
            dy,tip = _LOPE(t*2)
            tilt = tip if a.side else .24*tip
            nod = 5*sin(wave-.6)-.6*tilt
    if a.side:
        dx += 16 * wind + 25 * knock - (48 if attack else 27) * reach
        tilt += 11 * wind - (28 if job else 10) * reach + 16 * knock - (9 if a.pig else 22) * rest
        nod += 7 * wind + (7 if attack else -4) * reach - (29 if a.pig else 18) * rest + 12 * knock
        tilt += 10 * lift
        dx += 8 * lift
        nod += 6 * lift
    else:
        tilt += 6 * wind - 6 * reach + 7 * knock + 6 * rest
        dx += 6 * wind - 9 * reach + 9 * knock
        nod += 6 * reach - 9 * rest
    dy += (27 if job else 14) * reach - 9 * wind - 17 * knock - 14 * lift
    dy += (32 if a.pig else 56 if a.rabbit else 82) * rest
    if fall:
        dx, dy, tilt = _blend((dx, dy, tilt), (-50, 16 if a.pig else 56, 81), fall)
        nod += 12 * fall
    torso = dict(dx=base + dx, angle=tilt, sy=1 - .09 * rest - (.1 if job else .04) * reach)
    f.set("body", dy=dy, **torso)
    if a.pig:
        if job:
            f.set("belt",angle=-.69*tilt,sy=1-.13*reach)
        low = max(_bottom(f,a,"body"),_bottom(f,a,"belt"))
        dy -= max(0, low - 361 - 16 * rest) * (1 - fall)
        f.set("body", dy=dy, **torso)
    f.set("head", dy=-2 * breath + (24 if a.pig else 13) * rest, angle=nod)
    if a.pig and a.side:
        f.set("ear",angle=-(7 if move else 3)*sin(2*wave-1.3)+13*knock
              + (13*ring(t*24,12) if attack else 0) + 18*rest)
    if not a.back and (rest > .38 or fall > .34 or knock > .51 or
                       (action == "idle" and .66 < t < .74)):
        f.show("lids")
    if a.rabbit:
        pitch = (19 if run else 9) * sin(wave - .57)
        if run and a.side:
            pitch += 17
        snap = ring(t*f.count,f.count*.5) if attack or job else 0
        f.set("ear", angle=pitch + 13 * reach + 47 * rest + (0 if a.side else 27))
        f.set("other_ear", angle=.6 * pitch - 5 * cos(wave) + 31 * rest - (0 if a.side else 27))
        f.set("ear_tip",angle=(17 if run else 8)*sin(wave-1.6)+16*snap)
        f.set("other_ear_tip",angle=(13 if run else 7)*sin(wave-2.1)+10*snap)
        f.set("tail", angle=-pitch - 10 * reach)
    elif a.monkey:
        f.set("tail", angle=(14 if move else 6) * sin(wave - .7) + 19 * reach + 36 * rest)
        f.set("tail_tip",angle=(17 if move else 9)*sin(wave-1.63)-13*reach)
    _feet(f, a, p)
    _arms(f, a, p)
    if fall or rest:
        floor = max(_bottom(f, a, name) for name in a.edge)
        adjust = (380 - floor) * min(1, 3 * (fall or rest))
        if adjust < 0 or fall:
            f.set("body", dy=dy + adjust, **torso)
            _feet(f, a, p)


def build(r):
    a = SimpleNamespace(src=ImageOps.mirror(r.image), pig=r.species == "pigman",
                        rabbit=r.species == "bunnyman", monkey=r.species == "shadow_monkey",
                        side=r.view == "side", back=r.view == "back", foreman=False)
    if a.pig:
        _pig(r, a)
    elif a.rabbit:
        _rabbit(r, a)
    else:
        _monkey(r, a)
    a.edge = {name: _silhouette(part) for name, part in r.parts.items() if part.visible}

    def spell(f):
        _spell(f, a)

    r.action("cast", spell)
    r.action("guard", spell)
    if a.rabbit:
        r.socket("slot_head", "head", (174 if a.side else a.cx, 115), 75)

    def pose(f):
        _pose(f, a)

    return pose
