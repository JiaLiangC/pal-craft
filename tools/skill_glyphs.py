"""Original cut-ink motifs for the small parchment skill seals."""
from math import cos, pi, sin

from PIL import Image, ImageDraw, ImageFont


SCALE = 4
INK = "#1D1B18"
IVORY = "#FFF2CE"
ICE = "#B1DFDC"
BLUE = "#4F8DA3"
DEEP = "#305669"
GOLD = "#D6A557"
RUST = "#983E2F"
FIRE = "#DC713A"
BROWN = "#784630"


def _path(start, *segments):
    """Two coordinates draw a line; six give two controls and a cubic end."""
    points = [start]
    for segment in segments:
        if len(segment) == 2:
            points.append(segment)
            continue
        x, y = points[-1]
        a, b, c, d, e, f = segment
        for i in range(1, 17):
            t = i / 16
            u = 1-t
            points.append((x*u**3 + 3*a*t*u*u + 3*c*t*t*u + e*t**3,
                           y*u**3 + 3*b*t*u*u + 3*d*t*t*u + f*t**3))
    return points


def _line(pen, points, color=INK, width=4):
    pen.line([(round(x*SCALE),round(y*SCALE)) for x,y in points], color,
             width=round(width*SCALE), joint="curve")


def _shape(pen, color, *points, width=5):
    pen.polygon([(round(x*SCALE),round(y*SCALE)) for x,y in points], color)
    if width:
        _line(pen, (*points, points[0]), width=width)


def _oval(pen, box, color, width=4):
    pen.ellipse(tuple(n*SCALE for n in box), fill=color, outline=INK, width=width*SCALE)


def _breath(pen):
    _shape(pen, BLUE, (11,90), (37,57), (43,22), (57,40), (73,7), (82,34),
           (111,20), (102,47), (123,53), (104,71), (117,87), (76,90), (64,104), (23,101))
    _shape(pen, ICE, (15,92), (51,65), (48,37), (65,59), (73,17), (83,55),
           (106,36), (93,63), (111,75), (76,75), (36,96), width=0)
    _line(pen, ((9,81), (25,65), (34,39)), DEEP, 5)
    _line(pen, ((17,110), (45,113), (56,108)), DEEP, 5)
    for colour, w in ((DEEP, 10), (IVORY, 5)):
        for i in range(3):
            a = i*pi/3
            x, y = 24*cos(a), 24*sin(a)
            _line(pen, ((78-x,60-y), (78+x,60+y)), colour, w)
    _line(pen, _path((12,94), (26,83,44,85,55,72)), INK, 5)
    _line(pen, ((25,97),(44,95),(54,90)), IVORY, 4)


def _hammer(pen):
    _shape(pen, BROWN, (11,105), (71,35), (90,49), (28,119), (15,117))
    _line(pen, ((22,105),(68,53)), GOLD, 5)
    _line(pen, ((20,95),(34,106)), width=5)
    _shape(pen, BLUE, (35,36), (55,10), (71,9), (117,46), (115,61), (94,86),
           (79,81), (35,48))
    _shape(pen, ICE, (38,36), (57,13), (72,13), (111,45), (85,70), width=0)
    _shape(pen, DEEP, (83,74), (106,45), (117,46), (115,61), (94,86), width=4)
    _line(pen, ((42,38),(54,23),(69,25),(88,41)), IVORY, 6)
    _line(pen, ((82,22),(70,42),(78,44),(60,66)), width=6)
    _shape(pen, BLUE, (55,80), (74,99), (56,94), width=3)
    _shape(pen, ICE, (107,95), (122,86), (117,101), width=3)
    _line(pen, ((49,105),(84,102),(77,114),(106,107)), DEEP, 6)


def _shield(pen):
    _shape(pen, GOLD, *_path((64,14),(111,31),(107,85,96,100,64,121),
                             (32,100,21,85,17,31)))
    _shape(pen, DEEP, *_path((64,24),(102,38),(98,78,91,94,64,111),
                             (37,94,30,78,26,38)), width=3)
    for x, direction in ((34,-1),(94,1)):
        _shape(pen, BLUE, (64,99),(x,71),(x-direction*2,47),(x-direction*17,55), width=4)
        _line(pen, ((x-direction*3,55),(x-direction*8,70),(64,97)), ICE, 4)
    _shape(pen, ICE, (64,5), (81,38), (72,81), (64,98), (56,81), (47,38))
    _shape(pen, BLUE, (64,48), (78,39), (66,88), width=0)
    _line(pen, ((50,37),(64,48),(79,37)), DEEP, 4)
    _line(pen, ((64,13),(64,44)), IVORY, 5)
    _line(pen, ((64,49),(64,90)), DEEP, 3)


def _bites(pen):
    # Two opposing bites with a deliberate paper gap between the fangs.
    for flip in (False, True):
        def jaw(colour, *points, width=5):
            if flip:
                points = [(128-x,128-y) for x,y in points]
            _shape(pen, colour, *points, width=width)
        jaw(RUST, (10,58), (20,39), (12,22), (37,29), (45,9), (58,24),
            (79,21), (70,30), (103,40), (96,49), (63,45), (32,51), (19,67))
        jaw(FIRE, (19,49), (32,39), (23,32), (41,36), (46,22), (56,34),
            (87,39), (44,42), width=0)
        jaw(IVORY, (73,44), (96,47), (78,69), width=4)
        jaw(GOLD, (45,47), (62,45), (53,61), width=4)
    _line(pen, ((103,25),(113,37)), RUST, 5)
    _line(pen, ((25,103),(15,91)), RUST, 5)


def _storm(pen):
    _shape(pen, RUST, *_path((18,49), (27,38,36,39,31,19), (44,26),
                             (61,19,65,15,62,4), (89,17,78,35,100,25), (99,42),
                             (123,45,102,65,83,71), (68,114), (43,87), (34,59)))
    _shape(pen, GOLD, *_path((42,51), (43,35,63,42,69,19), (76,34,71,35,84,33),
                             (80,50), (68,65)), width=0)
    _shape(pen, FIRE, *_path((15,35), (20,66,93,46,114,34),
                             (118,67,12,88,15,35)))
    _line(pen, _path((28,53), (45,62,92,48,107,42)), IVORY, 5)
    _shape(pen, FIRE, *_path((26,72), (53,78,91,62,100,56),
                             (99,87,31,105,26,72)))
    _line(pen, _path((39,79),(53,84,83,73,91,66)), GOLD, 5)
    _shape(pen, RUST, *_path((44,98), (65,97,85,84,90,79),
                             (89,103,52,104,70,121), (49,116,56,105,44,98)), width=4)


def _counter(pen):
    _shape(pen, GOLD, *_path((27,64), (6,14,80,-6,104,35), (119,22),
                             (115,60),(80,48),(94,41), (73,15,22,26,27,64)), width=4)
    for i in range(3):
        x, y = 40+i*21, 43+i*6
        _shape(pen, RUST, *_path((x+3,y), (x-10,y+22,x+1,y+44,x+18,y+58),
                                 (x-12,y+49,x-31,y+16,x+3,y)), width=4)
        _line(pen, _path((x-6,y+12),(x-13,y+25,x-3,y+36,x+4,y+43)), GOLD, 3)


def _pounce(pen):
    for start, end in (((10,85),(38,62)), ((21,103),(45,80)), ((41,113),(57,95))):
        _line(pen, (start,end), BROWN, 6)
    _shape(pen, BROWN, *_path((43,78), (31,59,60,49,76,49), (98,50,91,69,102,82),
                              (116,99,94,111,77,98), (63,84,50,95,43,78)))
    _shape(pen, GOLD, *_path((52,73), (50,55,85,53,82,70), (70,61,66,76,52,73)), width=0)
    for x,y in ((33,41),(57,25),(88,25),(110,51)):
        _oval(pen, (x-12,y-9,x+11,y+15), BROWN)
        _line(pen, ((x-6,y+2),(x,y-3)), GOLD, 4)
        _shape(pen, INK, (x-2,y-6), (x+8,y-20), (x+8,y-7), width=0)


def _stomp(pen):
    _shape(pen, ICE, *_path((94,18), (27,-21,-16,66,42,85),
                            (14,46,57,4,94,18)), width=5)
    _shape(pen, DEEP, (40,32), (93,14), (98,54), (115,81), (109,90), (82,92),
           (70,68), (61,92), (32,91), (30,82), (47,54))
    _shape(pen, GOLD, (40,32), (93,14), (96,33), (43,49), width=4)
    _line(pen, ((51,36),(83,24)), IVORY, 4)
    _line(pen, ((50,59),(43,79),(54,78)), ICE, 5)
    _line(pen, ((90,50),(98,76),(88,79)), BLUE, 5)
    _line(pen, ((69,56),(70,73)), width=6)
    _line(pen, ((15,97),(109,97)), DEEP, 6)
    _line(pen, ((64,97),(53,110),(70,109),(63,121)), width=5)
    _line(pen, ((47,97),(34,110)), width=4)
    _line(pen, ((83,97),(94,108)), width=4)


# Extra clearance on the 128px seal where diagonal tips approach the wax.
GLYPHS = {
    "cold_breath": (_breath, 6), "ice_smash": (_hammer, 10), "crystal_burst": (_shield, 0),
    "flame_combo": (_bites, 7), "fire_storm": (_storm, 0), "instinct_strike": (_counter, 7),
    "pack_pounce": (_pounce, 8), "moon_stomp": (_stomp, 2),
}


def drawings():
    for key, (paint, inset) in GLYPHS.items():
        drawing = Image.new("RGBA", (128*SCALE, 128*SCALE))
        paint(ImageDraw.Draw(drawing))
        yield key, drawing, inset


def preview(icons, path):
    labels = {
        "cold_breath": "寒流吐息", "ice_smash": "碎冰重击", "crystal_burst": "晶霜爆裂",
        "flame_combo": "炽焰连袭", "fire_storm": "烈焰风暴", "instinct_strike": "本能反击",
        "pack_pounce": "群猎扑击", "moon_stomp": "月震重踏",
    }
    try:
        font = ImageFont.truetype("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc", 18)
    except OSError:
        font = ImageFont.load_default()
        labels = {key: key for key in labels}
    sheet = Image.new("RGB", (704, 292), "#29221D")
    pen = ImageDraw.Draw(sheet)
    for i, (key, tile) in enumerate(icons.items()):
        x, y = 176*(i%4)+88, 146*(i//4)+60
        pen.rounded_rectangle((x-79, y-52, x+79, y+76), radius=10, fill="#42352A", outline="#806243")
        sheet.paste(tile, (x-58, y-31), tile)
        small = tile.resize((32,32), Image.Resampling.LANCZOS)
        sheet.paste(small, (x+22, y-15), small)
        pen.text((x,y+52), labels[key], font=font, fill=IVORY, anchor="mm")
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path, "WEBP", lossless=True)
