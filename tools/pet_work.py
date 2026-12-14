"""Inked work poses drawn on the same canvas as each companion."""
INK = "#261d1a"
WOOD = "#835037"
FIBRE = "#cfac72"


def log(p, y):
    c = p.c
    c.save()
    c.translate(0, y)
    p.path("M 19 -17 L 67 -18 L 74 -28 L 81 -26 L 79 -17 L 176 -18 L 178 17 L 23 17 Q 6 11 19 -17 Z", WOOD, INK, 4)
    p.path("M 18 3 L 45 6 L 91 1 L 83 7 L 166 4 L 177 17 L 24 15 Z", "#533227", None)
    p.path("M 25 -12 L 50 -9 L 89 -13 M 115 -12 L 156 -10", None, FIBRE, 2)
    p.path("M 35 0 L 63 -2 L 54 1 M 95 10 L 147 5 M 20 8 L 52 10", None, INK, 2)
    p.ellipse(176, 0, 17, 18, FIBRE, INK, 4)
    p.ellipse(177, -1, 9, 11, None, WOOD, 2)
    p.path("M 166 12 L 175 1 L 175 5 M 181 -14 L 180 -7", None, INK, 2)
    c.restore()


def cargo(p, key, view, action):
    side = view == "side"
    pig = key == "pigman"
    c = p.c
    c.save()
    if pig and side:
        c.translate(0, 118)
        c.rotate(.22)
        c.translate(0, -9)
        c.scale(.90, .91)
    else:
        x, y = (130, 151) if pig else ((140, 181) if key == "crow" else (80 if side else 128, 155))
        s = .98 if pig else .74
        c.translate(x, y)
        c.scale(s, s)
        c.translate(-102, 0)
    if action == "load":
        p.path("M 31 -42 L 168 -46 L 177 38 L 36 41 Z", WOOD)
        p.path("M 34 -22 L 172 -26 M 33 19 L 171 18 M 61 -39 L 64 38 M 144 -43 L 146 38", None)
        p.path("M 39 -34 L 53 -35 M 148 -34 L 162 -34 M 42 27 L 56 28 M 153 26 L 167 26", None, FIBRE, 4)
        p.path("M 72 -19 L 92 -19 L 141 16 L 120 15 Z", FIBRE, INK, 3)
    else:
        stacked = action == "bundle"
        if stacked:
            log(p, -14)
        log(p, 16 if stacked else 0)
        for x in (44, 126):
            h = 34 if stacked else 19
            p.path(f"M {x} {-h} L {x+11} {-h} L {x+16} {h} L {x+3} {h} Z", FIBRE, INK, 3)
            for y in range(5-h, h, 8):
                p.line([(x+3, y+3), (x+11, y-2)], WOOD, 1.8)
    c.restore()
    if pig:
        for x, y in ([(65, 151)] if side else [(74, 176), (180, 176)]):
            p.path(f"M {x-20} {y+7} Q {x-4} {y-14} {x+16} {y-15} L {x+20} {y+4} Q {x} {y+31} {x-20} {y+7} Z", "#c68c70", INK, 4)
            p.path(f"M {x-17} {y} L {x-14} {y-21} L {x-3} {y-13} L {x+1} {y-23} L {x+16} {y-19} L {x+13} {y+4} Z", "#52352f", INK, 4)


def draw(p, key, view, action):
    if action in ("load", "timber", "bundle"):
        return cargo(p, key, view, action)
    role, phase = action.split("_")
    down = phase == "down"
    c = p.c
    c.translate(143 if view == "side" else 132, 163)
    if role in ("mine", "chop"):
        c.rotate(1.78 if down else .28)
        c.scale(.76, .76)
        p.path("M -9 -115 L 6 -117 L 11 70 L -4 73 Z", WOOD, INK, 4)
        p.line([(1, -90), (5, 61)], FIBRE, 2)
        if role == "chop":
            p.path("M -22 -118 L 21 -116 L 60 -136 Q 81 -94 59 -64 L 16 -88 L -22 -91 Z", "#68787a")
            p.path("M 51 -130 L 60 -136 Q 81 -94 59 -64 L 47 -73 Q 64 -93 51 -130 Z", "#d2cfb6", INK, 3)
        else:
            p.path("M -73 -75 Q -19 -155 72 -86 L 13 -99 L 15 -88 L -18 -87 L -19 -100 Z", "#8c9692")
        if key == "pigman":
            p.path("M -15 9 L -18 -8 L -5 -5 L -6 -18 L 14 -12 L 16 11 Z", "#51362b", INK, 4)
        return
    c.translate(29, 24 if down else -2)
    if role in ("water", "cool", "extinguish"):
        for x, y in [(-18, -25), (29, -13), (9, 11)]:
            p.path(f"M {x} {y-22} Q {x-28} {y+15} {x} {y+13} Q {x+23} {y+14} {x} {y-22} Z", "#80c2ca", INK, 3)
            p.line([(x, y-4), (x-3, y+5)], "#ecf2df", 3)
    elif role in ("kindle", "smelt"):
        p.path("M -14 24 Q -35 4 -18 -25 L -12 -13 L 0 -59 L 18 -18 L 26 -33 Q 42 21 10 24 Z", "#d36236", INK, 4)
        p.path("M -8 17 L 2 -22 L 19 19 Z", "#f9c86e", None)
    elif role == "apiary":
        for x, y in [(0, 0), (-19, -30), (18, -30)]:
            p.poly([(x-19, y), (x-9, y-16), (x+9, y-16), (x+19, y), (x+10, y+16), (x-9, y+16)], "#e6a742", INK, 3)
    else:
        p.path("M 0 26 Q -5 -17 -36 -25 Q -4 -36 2 -7 Q 9 -48 42 -42 Q 37 -7 6 -3 L 4 26 Z", "#87a05a", INK, 4)
        p.ellipse(0, 26, 22, 9, WOOD, INK, 3)
