"""Press plates for the burrowers, river creatures and small elementals.

All source boxes below are percentages of the trimmed Pal-Craft masters.
Where the bank moves eyes, jaws or limbs separately, the underlying plate
contains just the pelt or scales, not the corresponding feature.
"""
from math import cos, pi, sin

from coat_art import EDGE, GOLD, INK, IVORY, JADE, master, mix


def small(self, c, name):
    from native_paint import soft

    if self.key == "catcoon":
        _cat(self, c, name, soft)
    elif self.key == "otter":
        _otter(self, c, name, soft)
    elif self.key == "mole":
        _mole(self, c, name, soft)
    elif self.key == "grassgekko":
        _grass(self, c, name, soft)
    elif self.key == "saladmander":
        _salamander(self, c, name, soft)
    elif self.key == "lavae":
        _lava(self, c, name, soft)


def _eye(c, shade, shut=False, starry=False):
    if shut:
        c.arc((7, 10, 94, 76), 10, 169, IVORY, 16)
        c.arc((8, 5, 93, 71), 10, 169, INK, 11)
        return
    c.oval((6, 5, 95, 96), shade, INK, 5)
    c.arc((12, 11, 90, 90), 178, 322, mix(shade, INK, .35), 3)
    c.oval((27 if starry else 47, 17, 83, 81), INK, None)
    c.oval((36 if starry else 52, 29, 51 if starry else 64, 46), "#fff9ef", None)
    if starry:
        for x, y, r in ((62, 57, 5), (55, 30, 2), (45, 67, 2), (68, 36, 2), (71, 50, 1)):
            c.oval((x-r, y-r, x+r, y+r), IVORY, None)
    c.arc((13, 14, 88, 88), 33, 146, IVORY, 2.7)


def _claws(c, start, y, span, length, color=IVORY):
    for j in range(3):
        x = start+j*span
        top = y-4*(j == 1)
        c.poly([(x-span*.43, top), (x, top-5), (x+span*.45, top+1),
                (x+span*.71, top+length), (x, top+length*.45)],
               color, INK, 3)
        c.line([(x, top), (x+span*.43, top+length*.55)], mix(color, EDGE, .35), 1.8)


def _jewel(c, x, y, d, stone):
    c.oval((x-d, y-d, x+d, y+d), GOLD, INK, 2)
    c.oval((x-d*.61, y-d*.61, x+d*.61, y+d*.61), stone, INK, 1.5)
    c.oval((x-d*.4, y-d*.4, x-d*.06, y-d*.08), IVORY, None)


def _pelt(p, c, crop, rim, width=2.2, mirror=False):
    c.printed(p.im, crop, rim, p.mid, INK, width, mirror=mirror)


def _rings(c, i, spray):
    for j in range(3):
        y = (i*4+j*31) % 50
        c.arc((4+j*5, y, 96-j*5, 92-j*4), 12+97*j, 152+97*j, "#8ac3bd", 4)
        c.arc((6+j*5, y+4, 94-j*5, 94-j*4), 16+97*j, 106+97*j, IVORY, 2)
    if spray:
        for j in range(6):
            x = 8+16*j
            y = 19+(j*35+i*11) % 54
            c.poly([(x, y), (x+5, y+9), (x+4, y+13), (x, y+15), (x-3, y+11)],
                   "#7bb1b1", "#365c60", 1)
            c.line([(x, y+6), (x+1, y+9)], IVORY, 1.4)


def _raccoon_tail(p, c):
    # The flick turns from a raised crook to a long horizontal brush and back.
    # Stroke the rings normal to the centreline to keep their widths natural.
    aspect = c.w/c.h
    u = min(1, max(0, (aspect-.55)/1.55))
    path = [(84-15*(aspect < .4), 92-31*u), (29+33*u, 72+14*u),
            (94-57*u, -14+19*u), (14, 30+14*u)]

    def curve(t):
        weights = ((1-t)**3, 3*t*(1-t)**2, 3*t*t*(1-t), t**3)
        return tuple(sum(v*w for v, w in zip(axis, weights)) for axis in zip(*path))

    def stroke(t, s):
        x, y = curve(t)
        a, b = curve(t-.005)
        dx, dy = (x-a)*aspect, y-b
        size = (17+7*sin(pi*t)-12*t**12)*min(1, aspect)
        r = size*s/max(.0001, (dx*dx+dy*dy)**.5)
        return x-r*dy/aspect, y+r*dx

    pale = "#efcca0" if p.source == "shiny_catcoon" else "#d4cec4"
    dark = mix(p.dark, INK, .45)
    rim = [stroke(j/55, 1) for j in range(56)]+[stroke(j/55, -1) for j in range(55,-1,-1)]
    c.poly(rim, dark, None)
    for j in range(4):
        t = j*.245+.048
        band = [stroke(t+.025*sin(k*4), k/8) for k in range(-8, 9)]
        band += [stroke(t+.105+.022*sin(k*4), k/8) for k in range(8,-9,-1)]
        c.poly(band, pale, None)
        for k in range(-4, 5):
            c.line([stroke(t-.019, k/5), stroke(t+.032, k/5+.1)], pale, 1)
            c.line([stroke(t+.08, k/5), stroke(t+.13, k/5+.08)], dark, 1)
    c.line([*rim, rim[0]], INK, 3.5)


def _cat(p, c, name, soft):
    i = p.index
    ornate = p.source != "catcoon_base"
    if name in ("tail", "tail_flick"):
        _raccoon_tail(p, c)
    elif name == "leg":
        if i in (1, 3, 5):
            if i == 5:
                c.vignette(soft([(25, 4), (77, 7), (92, 35), (92, 77),
                                 (54, 92), (11, 74), (8, 39)]), p.light, p.dark, INK, 4)
                _claws(c, 23, 66, 23, 30)
                return
            c.oval((4, 12, 96, 88), mix(p.mid, EDGE, .44), INK, 6)
            for x in (33, 56):
                c.arc((x, 36, x+18, 90), 184, 286, INK, 4)
        else:
            rim = soft([(6, 10), (78, 3), (75, 49), (94, 83), (80, 97),
                        (22, 93), (14, 73), (21, 58)])
            _pelt(p, c, (65, 65, 71, 91), rim, 5)
    elif name == "torso":
        rim = [(4, 47), (13, 27), (33, 12), (31, 8), (47, 11), (57, 4),
               (74, 8), (87, 23), (98, 34), (93, 36), (96, 65), (89, 61),
               (90, 76), (80, 85), (68, 90), (48, 97), (24, 95), (9, 85),
               (2, 70), (7, 68), (2, 61)]
        crop = (25, 44, 71, 97) if ornate else (22, 35, 63, 96)
        _pelt(p, c, crop, soft(rim, 1))
        if not p.back:
            c.inlay(p.im, (60, 52, 78, 78), (68, 25, 96, 87),
                    cut=[(77, 29), (93, 43), (86, 65), (81, 82), (73, 68), (70, 51)])
    elif name == "head":
        if i in (0, 2, 3, 4, 5, 9, 10, 13, 19, 20, 22):
            _cat_front(p, c, ornate, soft)
            return
        shape = [(4, 26), (19, 15), (12, 5), (30, 7), (43, 18), (42, 4), (56, 12),
                 (66, 19), (77, 24), (84, 37), (88, 54), (97, 63), (99, 72), (94, 79),
                 (83, 83), (60, 84), (38, 90), (22, 97), (28, 88), (7, 94),
                 (13, 83), (2, 86), (8, 66), (4, 58)]
        _pelt(p, c, (45, 9, 100, 58), shape)
        if p.shut:
            c.oval((68, 45, 84, 67), mix(p.dark, INK, .6), None)
            c.arc((65, 44, 86, 62), 10, 166, IVORY, 2.6)
        elif i in (11, 12, 14, 15, 16, 17):
            c.oval((58, 79, 93, 94), "#593332", INK, 2)
            c.poly([(62, 80), (69, 80), (66, 90)], IVORY, INK, 1.2)
        for x, y in ((49, 62), (46, 72), (52, 80)):
            c.line([(78, 72), (x, y)], INK, .9)


def _cat_front(p, c, ornate, soft):
    fur = (66, 63, 75, 76) if ornate else (36, 67, 55, 87)
    for s in (-1, 1):
        ear = [(50+s*x, y) for x, y in ((12, 31), (35, 4), (41, 8), (39, 43))]
        c.vignette(ear, p.light, p.dark, INK, 2.5)
        if not p.back:
            c.poly([(50+s*x, y) for x, y in ((20, 32), (34, 13), (35, 34))],
                   "#c39885", EDGE, 1.4)
    rim = [(13, 29), (33, 20), (49, 17), (68, 19), (89, 32), (95, 57),
           (99, 71), (91, 68), (96, 83), (81, 78), (85, 89), (71, 86),
           (55, 94), (40, 93), (23, 85), (14, 88), (16, 80), (3, 85),
           (10, 66), (2, 71), (8, 54)]
    _pelt(p, c, fur, rim)
    c.inlay(p.im, (49, 12, 90, 35) if ornate else (49, 10, 90, 32),
            (13, 10, 86, 46), cut=[(16, 27), (20, 11), (56, 16), (79, 24),
                                   (86, 41), (31, 45), (15, 39)])
    if p.back:
        return
    for s in (-1, 1):
        mask = [(50+s*x, y) for x, y in ((1, 60), (12, 48), (27, 44), (43, 54),
                                          (46, 72), (24, 68), (8, 76))]
        c.poly(soft(mask, 1), mix(p.dark, INK, .72), INK, 1.7)
        x = 50+s*21
        if p.shut:
            c.arc((x-11, 47, x+11, 62), 15, 165, IVORY, 2.7)
        else:
            c.oval((x-10, 49, x+10, 67), IVORY, INK, 1.6)
            c.oval((x-4-s*3, 51, x+5-s*3, 64), INK, None)
            c.oval((x-s*3, 52, x+3-s*3, 55), IVORY, None)
    c.oval((30, 68, 70, 90), "#eee0c7", INK, 1.6)
    c.poly(soft([(40, 71), (60, 71), (50, 81)], 1), INK, None)
    for side in (-1, 1):
        for y in (69, 76, 84):
            c.line([(50+side*11, 77), (50+side*42, y)], INK, .9)
        c.line([(50, 78), (50+side*4, 83), (50+side*9, 81)], INK, 1.2)


def _earth(p, c, name):
    i = p.index
    night = p.source == "mole_base"
    if name == "shdw":
        c.oval((2, 25, 98, 77), (34, 23, 20, 83), None)
        return
    if name == "wormmovefx":
        rocks = [(49, 50, 46, 45)]
    else:
        # The narrow foreground ledge covers the roots of the digging paws.
        ledge = name == "dirt_base" and i in (3, 4)
        bottom = 59 if ledge else 77
        rocks = [(14, bottom+3, 12, 13), (28, bottom-3, 16, 18),
                 (53, bottom-6, 28, 24), (81, bottom-4, 14, 16),
                 (72, bottom+6, 12, 12), (35, bottom+6, 19, 12)]
    for j, (x, y, w, h) in enumerate(rocks):
        rim = [(x+dx*w, y+dy*h) for dx, dy in
               ((-1, -.26), (-.54, -.91), (.12, -.96), (.81, -.46),
                (1, .21), (.39, .96), (-.69, .79))]
        hue = mix("#68523e", INK, ((i+j)%5)*.11)
        c.vignette(rim, mix(hue, GOLD, .22), hue, INK, 2.2)
        c.inlay(master("mole_base"), (23, 66, 42, 86), (x-w, y-h, x+w, y+h),
                cut=rim, mirror=(i+j)%2)
        c.line([rim[0], rim[1], rim[2]], mix(hue, IVORY, .43), 1.4)
        c.line([(x-w*.6, y+h*.69), (x-w*.39, y+h*.12), (x+w*.42, y-h*.38)], INK, 1.1)
        if not night and (j+i)%3 == 0:
            c.poly([(x-w*.42, y), (x-w*.17, y-h*.39), (x+w*.27, y-h*.43),
                    (x+w*.38, y+h*.09), (x+w*.14, y+h*.33)], GOLD, INK, 1.1)
            c.line([(x-w*.28, y), (x+w*.09, y-h*.31)], IVORY, 1.6)


def _mole(p, c, name, soft):
    night = p.source == "mole_base"
    i = p.index
    pink = "#ce787a" if night else "#dca08e"
    if name in ("shdw", "hill", "dirt_base", "wormmovefx"):
        _earth(p, c, name)
    elif name == "body":
        rim = soft([(1, 62), (8, 30), (34, 4), (65, 3), (89, 27), (97, 68),
                    (84, 94), (60, 99), (29, 90), (9, 95)])
        _pelt(p, c, (27, 25, 43, 51) if night else (34, 17, 46, 36), rim)
        c.inlay(p.im, (24, 8, 51, 58) if night else (1, 18, 58, 76), cut=rim)
        c.line([*rim, rim[0]], INK, 2.3)
    elif name in ("head", "headbase"):
        rim = soft([(3, 36), (20, 15), (37, 4), (74, 10), (98, 38), (94, 68),
                    (73, 86), (33, 98), (7, 71)])
        _pelt(p, c, (45, 38, 57, 56) if night else (46, 37, 58, 58), rim)
        c.inlay(p.im, (47, 1, 79, 33) if night else (45, 1, 80, 31),
                (6, 0, 78, 47), cut=rim)
        if not night:
            c.poly([(71, 30), (85, 19), (93, 30), (85, 53), (77, 65), (62, 58)],
                   GOLD, INK, 2)
            _jewel(c, 80, 39, 5, JADE)
    elif name == "nose":
        # Two fans of fleshy rays are the star-nose, not another pair of eyes.
        for j in range(10):
            a = (j+.28)*pi/5
            r = 47 if j%2 else 39
            dx, dy = cos(a), sin(a)
            ray = [(50+dx*t-dy*v, 50+dy*t+dx*v) for t, v in
                   ((2, -4), (r*.72, -5), (r, -2), (r, 2), (r*.69, 4), (3, 4))]
            c.poly(soft(ray, 1), pink, INK, 2.6)
            c.line([(50+dx*15, 50+dy*15), (50+dx*(r-6), 50+dy*(r-6))],
                   mix(pink, IVORY, .6), 1.8)
        c.oval((36, 36, 64, 64), pink, INK, 2)
        for x in (43, 54):
            c.oval((x, 46, x+5, 55), INK, None)
    elif name == "ear":
        c.oval((7, 5, 93, 94), p.dark, INK, 5)
        c.oval((23, 16, 78, 77), pink, INK, 5)
        c.line([(38, 51), (51, 41), (61, 59)], EDGE, 6)
    elif name == "eye":
        if p.shut:
            _eye(c, IVORY, True)
        else:
            c.oval((4, 3, 96, 97), mix(p.dark, INK, .73), INK, 3)
            c.oval((25, 8, 75, 90), "#fff8ec", "#cdbfa9", 4)
    elif name == "leg":
        rim = soft([(3, 59), (9, 22), (36, 4), (69, 8), (96, 46),
                    (79, 77), (49, 84), (13, 72)])
        c.vignette(rim, p.dark, pink, INK, 4)
        c.oval((27, 20, 90, 73), pink, INK, 3.4)
        _claws(c, 38, 52, 20, 43)
    elif name == "tail":
        spine = [(92, 29), (77, 50), (53, 60), (37, 55), (25, 38), (9, 41)]
        c.line(spine, INK, 18)
        c.line(spine, mix(p.mid, pink, .26), 10)
        c.line(spine[1:-1], p.light, 2)
    elif name == "mouth":
        c.oval((8, 13, 93, 88), "#55232a", INK, 5)
        for x in (18, 49):
            c.poly([(x, 23), (x+30, 23), (x+22, 56), (x+5, 51)], IVORY, INK, 3)


def _rush(p, c, name):
    # One inked spray per animated blade, rather than a whole plant at every
    # hinge. The crown is upright; the long plumes sweep out to the left.
    vertical = c.h > c.w
    ornate = p.source != "grassgekko_base"
    tuft = p.index in (0, 1, 2) and name == "grass"
    if vertical:
        edge = [(49, 97), (39, 79), (13, 64), (17, 50), (6, 34), (9, 7),
                (21, 18), (37, 25), (43, 11), (40, 3), (70, 21), (84, 37),
                (91, 60), (80, 81), (62, 96)]
        crop = (69, 24, 81, 44) if tuft else (45, 4, 60, 34)
        if p.index == 0:
            crop = (78, 19, 89, 44)
        _pelt(p, c, crop, edge, 3)
        c.line([(54, 94), (60, 67), (52, 45), (32, 24)], EDGE, 3)
        c.line([(59, 67), (74, 44)], mix(p.light, IVORY, .5), 2)
    else:
        edge = [(97, 55), (87, 78), (63, 91), (46, 93), (55, 83), (24, 88),
                (7, 70), (28, 68), (14, 52), (4, 21), (21, 37), (39, 44),
                (19, 17), (44, 22), (30, 7), (66, 13), (81, 27)]
        crop = (0, 48, 38, 96) if name == "tail" else (18, 41, 40, 69)
        _pelt(p, c, crop, edge, 3)
        c.line([(97, 55), (62, 58), (34, 53), (17, 41)], EDGE, 2.2)
        c.line([(82, 50), (68, 40), (53, 32)], IVORY, 1.4)
        c.line([(73, 64), (53, 70), (31, 69)], IVORY, 1.4)
        if ornate and name == "grass" and p.index in (6, 10, 11):
            c.oval((25, 41, 39, 72), GOLD, INK, 2.2)
            c.oval((28, 46, 33, 59), "#fff9da", None)


def _grass(p, c, name, soft):
    i = p.index
    ornate = p.source != "grassgekko_base"
    if name in ("tail", "grass"):
        _rush(p, c, name)
    elif name == "body":
        rim = soft([(3, 52), (18, 25), (41, 3), (62, 2), (82, 28),
                    (98, 40), (98, 67), (81, 79), (60, 97), (23, 91), (3, 76)])
        _pelt(p, c, (33, 29, 74, 79), rim)
        c.poly(soft([(6, 66), (24, 74), (68, 78), (94, 59), (83, 79),
                     (65, 91), (35, 93), (17, 86)]), mix(p.light, IVORY, .44), INK, 1.6)
        c.arc((22, 55, 78, 88), 33, 151, EDGE, 1.1)
    elif name == "head":
        rim = soft([(3, 8), (39, 5), (76, 3), (91, 15), (99, 47),
                    (93, 68), (59, 82), (12, 98), (7, 65)])
        _pelt(p, c, (58, 42, 69, 66), rim)
        crop = (68, 32, 94, 53) if ornate else (66, 26, 94, 51)
        c.inlay(p.im, crop, (1, 0, 43, 46), cut=rim)
        c.line([(11, 78), (33, 73), (49, 61)], mix(p.dark, INK, .45), 1.5)
    elif name == "mouth":
        if i == 2:
            c.oval((9, 14, 90, 83), "#643633", INK, 4)
            c.oval((34, 56, 79, 77), "#b76658", INK, 2)
            return
        if i == 1:
            c.oval((19, 27, 81, 72), mix(p.light, IVORY, .28), INK, 3)
            c.arc((21, 25, 79, 57), 23, 157, INK, 4.6)
            c.poly([(28, 52), (33, 31), (39, 54)], IVORY, INK, 2.4)
            return
        rim = soft([(8, 47), (33, 35), (76, 32), (97, 38), (95, 51),
                    (74, 65), (32, 84), (17, 74)])
        c.vignette(rim, IVORY, mix(p.mid, IVORY, .54), INK, 4)
        c.line([(12, 44), (31, 37), (57, 33), (95, 38)], INK, 4)
        c.poly([(27, 36), (32, 7), (37, 35)], IVORY, INK, 2.4)
        c.oval((80, 13, 86, 23), INK, None)
    elif name == "eye":
        _eye(c, IVORY, p.shut)
    elif name == "nose":
        for x in (23, 63):
            c.oval((x, 36, x+12, 63), INK, None)
    elif name == "leg":
        rim = soft([(8, 23), (28, 1), (72, 3), (84, 39), (65, 68), (84, 98),
                    (31, 99), (17, 77), (31, 53)])
        _pelt(p, c, (54, 38, 59, 62), rim, 5)
        c.line([(31, 17), (35, 30), (49, 41)], mix(p.light, IVORY, .5), 3)
    elif name == "foot":
        c.oval((2, 8, 84, 79), mix(p.mid, EDGE, .42), INK, 5)
        _claws(c, 29, 43, 22, 52)


def _salamander(p, c, name, soft):
    i = p.index
    ornate = p.source != "saladmander_lunar"
    mint = p.source == "shiny_saladmander"
    scale = "#b2ceaf" if mint else ("#b0654e" if ornate else "#a4a96c")
    pearl = "#efe2cd" if mint else "#e0d884"
    if name == "eye":
        _eye(c, pearl, p.shut, True)
    elif name == "head":
        rim = [(6, 53), (16, 38), (10, 23), (32, 24), (29, 12), (53, 15),
               (76, 22), (89, 35), (94, 56), (96, 88), (88, 82), (70, 91),
               (44, 95), (21, 88), (27, 81), (11, 73), (15, 61)]
        _pelt(p, c, (55, 54, 66, 71) if ornate else (51, 53, 64, 72), rim)
        # Stop before the first pixel of the eye, even for the wider
        # two-eyed frontal impression.
        crop = (47, 13, 96, 49) if ornate else (48, 10, 93, 46)
        crest = [(9, 42), (19, 31), (10, 15), (30, 19), (37, 3), (58, 16),
                 (79, 3), (83, 21), (96, 35), (69, 31), (40, 34), (17, 47)]
        c.inlay(p.im, crop, (8, 1, 97, 47), cut=crest)
        c.line([(13, 47), (23, 38), (38, 34), (64, 30), (87, 34)], INK, 2)
        for x, y in ((18, 55), (21, 66), (28, 73)):
            c.line([(x, y), (x+6, y+4)], mix(p.mid, INK, .48), 1.2)
    elif name.startswith("torso_"):
        rim = [(3, 47), (17, 31), (8, 20), (32, 22), (29, 7), (47, 13),
               (68, 6), (64, 19), (89, 15), (85, 37), (97, 51), (87, 75),
               (92, 88), (71, 83), (49, 97), (30, 90), (9, 96), (13, 73), (3, 76)]
        if name == "torso_top":
            crop = (24, 24, 57, 82) if ornate else (25, 32, 56, 85)
        else:
            crop = (33, 22, 59, 44) if ornate else (32, 33, 55, 56)
        _pelt(p, c, crop, rim, 3)
        c.line([(17, 31), (24, 26), (37, 25)], mix(scale, IVORY, .54), 2.6)
        c.line([(13, 77), (19, 61), (11, 53)], EDGE, 1.8)
    elif name == "tail":
        if c.w <= c.h:
            rim = [(91, 96), (56, 91), (24, 76), (8, 51), (9, 29), (25, 12),
                   (46, 4), (73, 6), (87, 15), (89, 27), (82, 40), (76, 26),
                   (63, 23), (49, 28), (44, 42), (48, 54), (68, 63), (91, 65)]
            _pelt(p, c, (0, 0, 36, 80), soft(rim, 1), 3)
            c.arc((16, 12, 82, 57), 189, 334, mix(scale, IVORY, .55), 2)
        else:
            rim = [(95, 25), (97, 78), (63, 96), (32, 91), (12, 78),
                   (3, 52), (9, 25), (25, 8), (17, 32), (21, 55), (46, 61), (71, 46)]
            _pelt(p, c, (2, 29, 16, 68), soft(rim, 1), 3)
            c.line([(8, 38), (14, 68), (40, 83), (74, 74)], scale, 4)
    elif name == "mouth":
        if i in (5, 6, 7, 8, 9):
            c.vignette(soft([(5, 8), (58, 4), (97, 21), (72, 32),
                             (44, 46), (82, 74), (87, 91), (39, 86), (11, 67)]),
                       "#321c20", "#ad5343", INK, 4)
            c.poly([(15, 67), (34, 56), (48, 59), (67, 78), (42, 75)], "#da8a76", INK, 2)
            c.poly([(30, 14), (53, 16), (45, 40)], IVORY, INK, 3)
        else:
            c.line([(8, 51), (34, 40), (51, 54), (72, 39), (91, 57)], INK, 8)
            c.line([(33, 61), (51, 69), (68, 60)], mix(p.light, IVORY, .48), 4)
    elif name in ("leg1", "leg2"):
        rim = soft([(13, 3), (76, 8), (71, 37), (89, 71), (68, 87), (24, 82), (8, 58)])
        _pelt(p, c, (51, 78, 57, 92), rim, 5)
        _claws(c, 28, 60, 21, 35, mix(p.light, IVORY, .37))
    elif name == "cheek":
        c.oval((14, 32, 86, 67), mix(scale, IVORY, .18), EDGE, 3)
    elif name == "dragon_fx_small":
        _flare(c, i, mint)


def _flare(c, i, blue):
    for j in range(4):
        x, y = 16+j*21, 6+(17*j+9*i)%36
        c.poly([(x-10, 80), (x-13, 52), (x-1, y+18), (x-5, y), (x+8, y+9),
                (x+13, 48), (x+6, 61), (x+15, 78), (x, 96)],
               "#609ab5" if blue else "#cc4c25", INK, 1.5)
        c.poly([(x-8, 77), (x+2, 47), (x+3, 63), (x+8, 77), (x, 91)],
               "#d7ffff" if blue else "#ffd954", None)


def _lava(p, c, name, soft):
    i = p.index
    wing = p.source.endswith("blazing_dragonfly")
    blue = p.source == "shiny_lavae"
    simple = p.source == "lavae_base"
    heat = "#86d5eb" if blue else "#ffcb36"
    ash = "#345061" if blue else "#a73c20"
    if name == "lava":
        wave = [(1, 80), (9, 73), (24, 68), (49, 60), (75, 61), (94, 72),
                (97, 85), (96, 91), (85, 89), (67, 98), (47, 89), (19, 95),
                (8, 93), (14, 87), (4, 88)]
        if i in (3, 4, 5, 6, 7, 11):
            rim = soft([(15, 55), (25, 32), (51, 24), (68, 21), (81, 45),
                        (87, 64), (72, 79), (51, 68), (32, 80), (13, 74)])
            c.vignette(rim, heat, ash)
            c.inlay(p.im, (2, 78, 97, 95), (13, 20, 87, 83), cut=rim)
            c.line([*rim, rim[0]], INK, 2.7)
            return
        # Only the outside lava and the wing are printed here. The three
        # chitin plates and the glowing eyes above it pivot independently.
        rim = [(3, 81), (19, 66), (29, 37), (41, 23), (52, 15), (65, 23),
               (78, 41), (83, 68), (96, 82)]+wave[7:]
        rim = soft(rim)
        c.vignette(rim, heat, ash, INK, 2)
        c.inlay(p.im, (13, 77, 89, 91), (12, 18, 86, 91), cut=rim)
        c.line([*rim, rim[0]], INK, 2)
        left = [(0, 93), (0, 0), (44, 0), (47, 16), (46, 26),
                (43, 39), (39, 58), (42, 70), (58, 80)]
        if simple:
            left[2:4] = [(49, 15), (54, 23)]
        c.inlay(p.im, (0, 0, 100, 100), cut=left)
        c.inlay(p.im, (0, 77, 100, 100), (0, 68, 100, 100), cut=soft(wave))
        c.line([(38, 47), (38, 58), (41, 66), (50, 72), (59, 74)], heat, 1.3)
        c.line([(5, 82), (15, 81), (23, 86), (38, 84), (53, 87), (64, 83),
                (71, 85), (83, 79), (91, 82)], heat, 1.4)
        if wing:
            c.inlay(p.im, (0, 0, 55, 49), (6, 0, 56, 46))
    elif name in ("head", "segment", "butt"):
        front = name == "head"
        rim = soft([(4, 46), (11, 26), (24, 16), (64, 13), (87, 25), (97, 54),
                    (90, 78), (67, 94), (34, 96), (13, 79)])
        crop = (61, 45, 69, 69) if wing else (55, 40, 64, 67)
        _pelt(p, c, crop, rim, 3)
        c.arc((8, 18, 72, 92), 106, 248, heat, 4.7)
        c.arc((64, 22, 93, 80), 293, 423, mix(heat, EDGE, .32), 2.6)
        if front and not p.back:
            crown = ((55, 17, 95, 45) if wing else
                     (49, 6, 91, 33) if simple else (47, 10, 94, 42))
            c.inlay(p.im, crown, (3, 0, 96, 41),
                    cut=[(3, 40), (8, 16), (46, 12), (50, 1), (89, 1),
                         (88, 21), (95, 39), (68, 29), (30, 32)])
        if not front:
            for x in (41, 51, 61):
                c.line([(x, 30), (x-3, 52), (x+2, 73)], mix(heat, INK, .17), 1.4)
    elif name == "face":
        for x in ((50,) if c.w < c.h*1.23 else (24, 77)):
            w = 19 if c.w < c.h*1.23 else 13
            if p.shut:
                c.arc((x-w, 20, x+w, 75), 7, 173, IVORY, 8)
            else:
                c.oval((x-w, 9, x+w, 92), "#fffdf0", INK, 3)
                c.arc((x-w+3, 17, x+w-3, 89), 30, 144, mix(heat, IVORY, .58), 4)
    elif name == "cheeks":
        for x in (18, 74):
            c.oval((x-10, 46, x+11, 61), mix(ash, heat, .54), INK, 2)
    elif name == "frozen_rock":
        rim = [(4, 69), (17, 13), (45, 4), (83, 21), (96, 73), (69, 96), (26, 93)]
        c.vignette(rim, "#d7f3f4", "#426981", INK, 3)
        c.line([(17, 13), (43, 42), (69, 96)], "#689eb5", 3)
        c.line([(47, 46), (85, 24)], IVORY, 4)
    elif name == "lava_splash":
        _flare(c, i, blue)


def _otter(p, c, name, soft):
    base = p.source == "otter_base"
    fisher = p.source.endswith("pond_fisher")
    i = p.index
    white = p.source == "shiny_otter"
    fur = "#d2bda0" if white else "#514755"
    cream = "#f0dbc0" if white else "#edc9ac"
    coat = (55, 63, 72, 85) if base else (49, 51, 58, 58) if fisher else (52, 45, 60, 54)
    if name in ("water_ripple", "ripple", "splash"):
        _rings(c, i, name == "splash")
    elif name == "body":
        _otter_body(p, c, soft, coat, fur, cream, base, fisher)
    elif name == "tail":
        rim = soft([(1, 8), (16, 3), (36, 21), (66, 27), (91, 48), (99, 70),
                    (95, 84), (73, 91), (49, 79), (21, 72), (3, 54)], 1)
        crop = (0, 78, 38, 91) if base else (0, 79, 31, 94) if not fisher else (0, 79, 32, 93)
        _pelt(p, c, crop, rim, 3.4)
        c.line([(8, 51), (15, 61), (29, 66), (70, 79)], cream, 2.3)
    elif name == "hand":
        rim = soft([(7, 24), (28, 9), (63, 5), (86, 26), (94, 63), (90, 89),
                    (69, 94), (40, 87), (13, 61)])
        crop = (75, 53, 82, 65) if base else (62, 54, 72, 61) if not fisher else (60, 59, 65, 66)
        _pelt(p, c, crop, rim, 4)
        for x in (37, 56, 73):
            c.line([(x, 53), (x+6, 66), (x+7, 82)], INK, 3.5)
    elif name == "head":
        rim = soft([(1, 55), (8, 25), (25, 7), (49, 6), (74, 17), (91, 36),
                    (99, 52), (92, 71), (57, 87), (26, 98), (5, 88)])
        _pelt(p, c, coat, rim, 2.7)
        c.arc((7, 10, 93, 104), 185, 313, mix(fur, INK, .56), 3)
        if not p.back:
            crest = ((54, 1, 90, 14) if base else
                     (41, 1, 77, 18) if fisher else (53, 1, 92, 21))
            c.inlay(p.im, crest, (2, 0, 85, 35),
                    cut=[(5, 6), (54, 1), (77, 8), (85, 22), (68, 20), (49, 26),
                         (34, 34), (15, 35)])
            c.line([(9, 35), (24, 26), (54, 16), (73, 16)],
                   GOLD if not base else JADE, 3.5)
    elif name == "ear":
        c.oval((6, 6, 94, 92), fur, INK, 6)
        c.oval((16, 17, 79, 71), cream, INK, 3.5)
        c.arc((33, 28, 66, 60), 169, 340, EDGE, 3.6)
        c.line([(34, 48), (52, 41), (60, 48)], "#a97062", 4.5)
    elif name == "eye":
        if p.shut:
            _eye(c, IVORY, True)
        else:
            c.oval((19, 4, 80, 94), INK, None)
            c.oval((41, 17, 62, 55), "#fff9f1", None)
            c.line([(8, 82), (31, 66), (69, 69), (89, 65)], INK, 5)
    elif name == "nose":
        c.poly(soft([(4, 18), (49, 10), (96, 16), (89, 49), (55, 92),
                     (38, 84), (13, 48)]), "#e7a59a", INK, 6)
        c.line([(24, 30), (44, 25), (66, 30)], IVORY, 5)
    elif name == "whisker":
        left = i in (0, 5)
        for j in range(5):
            path = [(93, 21+j*4), (61, 20+j*7), (27, 14+j*12), (4+j*7, 11+j*20)]
            c.line([(100-x if left else x, y) for x, y in path],
                   mix(fur, IVORY, .74) if j == 1 else INK, 2.6)
    elif name == "cheek":
        c.oval((6, 16, 94, 87), cream, INK, 3)
        for x, y in ((25, 51), (52, 59), (68, 41)):
            c.oval((x, y, x+4, y+5), INK, None)
    elif name == "jaw":
        if i in (2, 3, 4, 5, 6, 20, 21):
            rim = soft([(8, 25), (23, 12), (78, 12), (92, 26), (78, 78),
                        (51, 95), (20, 78)])
            c.vignette(rim, INK, "#913f39", INK, 3)
            c.oval((28, 58, 72, 81), "#da8777", INK, 2)
            for x in (18, 65):
                c.poly([(x, 19), (x+16, 20), (x+7, 42)], IVORY, INK, 2)
        else:
            side = i in (9, 10, 11, 26, 27)
            rim = ([(6, 55), (23, 28), (48, 16), (86, 3), (96, 23),
                    (82, 51), (54, 72), (32, 80), (20, 99)] if side else
                   [(5, 36), (18, 18), (49, 10), (81, 13), (98, 35), (82, 66),
                    (50, 78), (21, 68)])
            c.vignette(soft(rim), IVORY, cream, INK, 2.7)
            line = ([(49, 33), (69, 33), (89, 23)] if side else
                    [(32, 38), (43, 45), (55, 38), (65, 44), (78, 35)])
            c.line(line, INK, 2.6)
            for j in range(4):
                x = 20+j*6
                c.line([(x, 55), (x+8, 43-j*2)], mix(cream, EDGE, .55), 1.3)


def _otter_body(p, c, soft, coat, fur, cream, base, fisher):
    i = p.index
    if c.w > c.h*1.13 or min(c.size) < 90 or i in (4, 35):
        if i == 7:
            rim = soft([(1, 34), (16, 8), (45, 17), (78, 39), (96, 73),
                        (81, 91), (36, 84), (14, 98), (2, 87)])
        elif i == 8:
            rim = soft([(1, 28), (34, 14), (77, 29), (96, 59), (99, 98),
                        (76, 94), (34, 85), (7, 72)])
        else:
            rim = soft([(1, 47), (15, 21), (44, 11), (70, 16), (97, 51),
                        (89, 75), (71, 90), (38, 92), (12, 77)])
        _pelt(p, c, coat, rim, 2.9)
        c.arc((11, 16, 89, 86), 34, 138, mix(fur, cream, .67), 3)
        for x in (14, 22, 29):
            c.line([(x, 63), (x+7, 69), (x+15, 70)], EDGE, 1.3)
        return
    rim = soft([(19, 3), (64, 1), (80, 20), (75, 35), (91, 60), (93, 77),
                (72, 95), (33, 98), (8, 88), (2, 61), (26, 41), (32, 28)])
    _pelt(p, c, coat, rim)
    if not p.back:
        chest = soft([(49, 4), (72, 8), (73, 29), (82, 48), (90, 66),
                      (84, 81), (66, 93), (55, 91), (62, 66), (56, 38)])
        c.vignette(chest, IVORY, cream, EDGE, 1.4)
        for j in (0, 5, 9):
            c.line([(51+j, 14), (55+j, 25), (56+j, 33)], mix(cream, fur, .35), 1.1)
    if base:
        c.inlay(p.im, (37, 55, 76, 91), (5, 37, 75, 90), cut=rim)
    elif fisher:
        c.inlay(p.im, (24, 39, 69, 91), (3, 28, 80, 92), cut=rim)
    else:
        plate = [(6, 37), (37, 38), (50, 43), (53, 64), (86, 61), (90, 80),
                 (68, 92), (23, 91), (8, 82), (3, 68)]
        c.inlay(p.im, (26, 45, 88, 91), (2, 33, 93, 93), cut=plate)
    if i in (0, 14, 29):
        for x in (27, 70):
            c.oval((x-11, 90, x+13, 99), mix(fur, INK, .33), INK, 1.7)
            c.line([(x+3, 94), (x+6, 98)], INK, 1.1)
