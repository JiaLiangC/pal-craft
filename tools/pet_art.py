"""Original companion art. Coordinates use a 256-square canvas, feet at 232."""
from importlib import import_module
import math
import re
import sys

import cairo
from random import Random
from PIL import Image, ImageColor, ImageChops

GROUPS = {
    "farm": "pigman beefalo lightninggoat rabbit bunnyman",
    "pups": "hound firehound icehound frostfirehound spider_warrior",
    "wild": "otter mole catcoon grassgekko",
    "air": "crow penguin tallbird bee butterfly",
    "magic": "rocky rook leif lavae",
}
KINDS = {key: group for group, keys in GROUPS.items() for key in keys.split()}
INK = "#261d1a"


class Paint:
    def __init__(self):
        self.surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 768, 768)
        self.c = cairo.Context(self.surface)
        self.c.scale(3, 3)
        self.c.set_line_cap(cairo.LINE_CAP_ROUND)
        self.c.set_line_join(cairo.LINE_JOIN_ROUND)
        self.rng = Random(64)

    def color(self, value):
        self.c.set_source_rgba(*(n/255 for n in ImageColor.getcolor(value, "RGBA")))

    def finish(self, fill, stroke, width):
        if fill:
            self.color(fill)
            self.c.fill_preserve()
        if stroke and width:
            self.color(stroke)
            self.c.set_line_width(width)
            self.c.stroke()
        self.c.new_path()

    def path(self, text, fill, stroke=INK, width=5):
        c = self.c
        parts = re.findall(r"[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)", text)
        i = 0
        while i < len(parts):
            command = parts[i]
            size = dict(M=2, L=2, C=6, Q=4, Z=0)[command]
            coords = list(map(float, parts[i+1:i+1+size]))
            i += 1+size
            if command == "Q":
                x, y = c.get_current_point()
                cx, cy, u, v = coords
                c.curve_to((x+2*cx)/3, (y+2*cy)/3, (u+2*cx)/3, (v+2*cy)/3, u, v)
            else:
                dict(M=c.move_to, L=c.line_to, C=c.curve_to, Z=c.close_path)[command](*coords)
        self.finish(fill, stroke, width)

    def ellipse(self, cx, cy, rx, ry, fill, stroke=INK, width=5):
        self.c.save()
        self.c.translate(cx, cy)
        self.c.scale(rx, ry)
        self.c.arc(0, 0, 1, 0, math.tau)
        self.c.restore()
        self.finish(fill, stroke, width)

    def poly(self, pts, fill, stroke=INK, width=5):
        self.c.move_to(*pts[0])
        for pt in pts[1:]:
            self.c.line_to(*pt)
        self.c.close_path()
        self.finish(fill, stroke, width)

    def line(self, pts, color=INK, width=4):
        self.c.move_to(*pts[0])
        for pt in pts[1:]:
            self.c.line_to(*pt)
        self.finish(None, color, width)

    def hatch(self, x, y, dx, dy, n=5, gap=2.4, color="#54332a"):
        for i in range(n):
            a = x + gap*i + self.rng.uniform(-.4,.4)
            b = y + self.rng.uniform(-1.8,1.8)
            f = .52 + .48*math.sin(math.pi*(i+1)/(n+1))
            self.poly([(a,b),(a+dx*f,b+dy*f),(a+self.rng.uniform(.8,1.65),b+.4)], color, None)

    def eye(self, x, y, r, pose):
        r *= .8
        if pose in ("blink", "sleep"):
            self.path(f"M{x-r} {y} Q{x} {y+r*.8} {x+r} {y-.6}", None, INK, max(2, r*.34))
            return
        self.ellipse(x, y, r, r*1.16, "#f2dfb7", INK, max(1.6,r*.29))
        self.ellipse(x+r*.17, y+r*.1, r*.66, r*.88, INK, None)
        self.ellipse(x+r*.06, y-r*.32, r*.16, r*.16, "#f9ebc8", None)


# Keep a fixed grain pattern across poses so surfaces do not shimmer.
_paper = Random(918).randbytes(768*768)
_grain = Image.frombytes("L", (768,768), _paper).point(lambda v: 128+(v-128)*.21)


def render(key, view="front", pose="open", size=256, action=None, **kw):
    paint = Paint()
    paint.action = action
    import_module("pets_"+KINDS[key]).draw(paint, key, view, pose, **kw)
    if action:
        from pet_work import draw
        draw(paint, key, view, action)
    paint.surface.flush()
    im = Image.frombytes("RGBa", (768,768), bytes(paint.surface.get_data()), "raw", "BGRa")
    rgba = im.convert("RGBA")
    rgb = [ImageChops.add(channel, _grain, 1, -128) for channel in rgba.split()[:3]]
    return Image.merge("RGBA", (*rgb, rgba.getchannel("A"))).resize((size,size), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    group = sys.argv[1]
    keys = GROUPS[group].split()
    sheet = Image.new("RGB", (1000,200*len(keys)), "#827669")
    for j, key in enumerate(keys):
        for i, state in enumerate([("front","open"),("side","open"),("back","open"),("front","sleep"),("side","effort")]):
            im = render(key, *state, size=200)
            sheet.paste(im, (200*i,200*j), im)
    sheet.save("/tmp/pet-"+group+".png")
