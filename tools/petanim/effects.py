"""Woodcut marks and short, left-facing skill effects for the offline atlas."""

from functools import cache
from math import cos, hypot, pi, sin

from PIL import Image, ImageDraw


_INK = "#1d1b18"
_PAPER = "#dbd6c2"
_GOLD = "#d8b875"
_BRASS = "#997453"
_SCALE = 4
BURST_FRAMES = 6


class _Brush:
    def __init__(self):
        self.tile = Image.new("RGBA", (128 * _SCALE,) * 2)
        self.draw = ImageDraw.Draw(self.tile)

    def mark(self, color, *nodes, edge=_INK, width=3):
        # A pair is a corner. Four coordinates give a quadratic brush turn:
        # control point followed by the next tip.
        points = [nodes[0]]
        for node in nodes[1:]:
            if len(node) == 2:
                points.append(node)
                continue
            x, y = points[-1]
            cx, cy, ex, ey = node
            for i in range(1, 13):
                t = i / 12
                s = 1 - t
                points.append((s*s*x + 2*s*t*cx + t*t*ex, s*s*y + 2*s*t*cy + t*t*ey))
        path = [(round(x * _SCALE), round(y * _SCALE)) for x, y in points]
        self.draw.polygon(path, color)
        if width:
            self.draw.line(path + [path[0]], edge, round(width * _SCALE), joint="curve")

    def wash(self, color, *nodes):
        self.mark(color, *nodes, width=0)

    def flare(self, x, y, r):
        self.mark(_PAPER, (x, y-r), (x+2, y-2), (x+.76*r, y),
                  (x+2, y+2), (x-1, y+r), (x-3, y+2), (x-.8*r, y),
                  (x-3, y-2), width=2)

    def trail(self, points, radius, color, highlight=None, edge=_INK):
        """A pressure-tapered stroke; the paper streak follows its convex bank."""
        if len(points)<2 or radius<.16:
            return
        left, right, glint = [], [], []
        for i,(x,y) in enumerate(points):
            x0,y0 = points[max(0,i-1)]
            x1,y1 = points[min(i+1,len(points)-1)]
            u = i/(len(points)-1)
            pressure = (.06+.94*sin(pi*u)**.72)*(.76+.42*u)
            scale = radius*pressure/max(.001,hypot(x1-x0,y1-y0))
            dx,dy = (y0-y1)*scale,(x1-x0)*scale
            left.append((x+dx,y+dy))
            right.append((x-dx,y-dy))
            glint.append((x+dx*.33,y+dy*.33))
        self.mark(color,*left,*reversed(right),edge=edge,width=min(2.25,radius*.46))
        if highlight and radius>=2:
            self.wash(highlight,*glint,*reversed([(x*.25+u*.75,y*.25+v*.75)
                       for (x,y),(u,v) in zip(glint,left)]))

    def finish(self):
        return self.tile.resize((128, 128), Image.Resampling.LANCZOS)


def _ease(t, a, b):
    u = max(0.,min(1.,(t-a)/(b-a)))
    return u*u*(3-2*u)


def _arc(x,y,rx,ry,start,stop):
    return [(x+rx*cos(a),y+ry*sin(a))
            for a in (start+(stop-start)*i/24 for i in range(25))]


def _bent(a,control,end,start=0,stop=1):
    pts = []
    for i in range(21):
        t = start+(stop-start)*i/20
        pts.append(tuple((1-t)**2*x+2*t*(1-t)*c+t*t*y for x,c,y in zip(a,control,end)))
    return pts


def _facet(b,x,y,length,width,angle,color,light=_PAPER):
    """Asymmetric, two-tone shard. Long axis points down the flight path."""
    u,v = cos(angle),sin(angle)
    tip = x+u*length,y+v*length
    heel = x-u*length*.82,y-v*length*.82
    l = x-v*width-u*length*.27,y+u*width-v*length*.27
    r = x+v*width,y-u*width
    b.mark(color,tip,l,heel,r,width=min(2.,width*.6))
    b.wash(light,tip,(x,y),heel,((r[0]+x)*.5,(r[1]+y)*.5))


def _petal(b,x,y,length,width,angle,color,light):
    if length<.5:
        return
    u,v = cos(angle),sin(angle)
    head = x+u*length,y+v*length
    root = x-u*length,y-v*length
    a = (x-v*width*2,y+u*width*2)
    c = (x+v*width*1.7,y-u*width*1.7)
    b.mark(color,head,(*a,*root),(*c,*head),width=min(2.1,width*.55))
    b.wash(light,head,(x,y),root,(*c,*head))


def _life(u):
    # Circular streams cross their spawn seam at zero size, not at full size.
    return min(1.,u*8,(1-u)*8)


def _slash_path(b,t,shadow=False):
    """Three staggered cuts. The dark form leaves branching tears in its wake."""
    for i in range(3):
        p = min(1,max(0,(t-.065*i)/.87))
        if i and not p:
            continue
        strength = (.34+.66*sin(pi*t)**.68)*(_ease(p,0,.1) if i else 1.)
        lead = .23+.77*_ease(p,-.08,.62)
        tail = .83*_ease(p,.32,1.)
        a = 95+8*i, 16+18*i
        c = -19+26*i, 34+16*i
        z = 43+30*i,109-2*i
        path = _bent(a,c,z,tail,lead)
        if shadow:
            # Kinks pull the inner vein apart instead of tinting the metal stroke.
            path = [(x+(0,-3,0,2,1)[j%5],y) for j,(x,y) in enumerate(path)]
            b.trail([(x+6,y-2) for x,y in path],8*strength,"#604469","#a6788e","#3a2844")
            b.trail(path,(12-i)*strength,"#292338","#9c7cac","#1b171f")
            x,y = path[12]
            b.trail([(x+1,y),(x+16,y-2),(x+12,y+7),(min(120,x+23),y+5)],
                    strength*3.2,"#7f5a90","#c197ae")
        else:
            b.trail([(x-5,y-2) for x,y in path[3:16]],1.6*strength,"#53616a")
            b.trail(path,(10-i)*strength,"#a2b7bf","#dcdcd6")
        x,y = path[-1]
        if i==0:
            b.flare(x+3,y-5,5+6*strength)
        for j in range(2):
            x,y = path[4+j*6]
            _facet(b,min(117,x+8+8*j),y-6,4+2*strength,2.3,.6-j,
                   "#72608a" if shadow else "#91a2a2")


def _fire(b,t):
    speed = _ease(t,0,.81)
    expand = .35+.65*sin(pi*t)**.61
    cx,cy = 83-47*speed,78-10*t
    # Flame tongues trail the rolling core, then split into ascending cinders.
    w = (116-cx)*(.94-.62*_ease(t,.67,1))
    h = 46*expand
    bend = .17*sin(13*t)
    def flame(x,y):
        return cx+x*(w if x>0 else 30*expand),cy+y*h
    def turn(x,y,a,d):
        return *flame(x,y),*flame(a,d)
    b.mark("#ad5140",flame(-.91,.04),turn(-1,-.2,-.58,-.54),turn(-.64,-.24,-.26,-.19),
           turn(-.38,-.61,.17,-1+bend),turn(.03,-.62,.37,-.74),
           turn(.56,-.81,.71,-.99-bend),turn(.69,-.63,.51,-.42),
           turn(.77,-.35,1,-.64+bend),turn(.93,-.26,.69,-.13),
           turn(.84,.06,1,.03),turn(.78,.42,.49,.38),flame(.75,.51),
           turn(.36,.69,.08,.54),turn(-.83,.63,-.91,.04),width=2.8)
    b.mark("#d47a49",flame(-.68,.02),turn(-.63,-.24,.05,-.53),
           turn(.03,-.22,.12,-.18),flame(.46,-.48),turn(.29,-.05,.68,.02+bend),
           turn(.5,.26,.23,.22),flame(.4,.36),turn(-.65,.61,-.68,.02),
           edge="#823d30",width=1.6)
    b.wash("#e0bf76",flame(-.43,.15),turn(-.37,-.06,.23,-.21),
           turn(.11,.12,.33,.1),turn(-.13,.43,-.43,.15))
    b.trail(_arc(cx,cy,32*expand,30*expand,1.67,3.3+expand*.95),3*expand,
            "#d09354","#e5c18b","#702f27")
    for i in range(7):
        u = (i*.37+t*.72)%1
        x = cx-4+u*min(112-cx,22+i*9)
        y = cy-(21+27*u)+6*sin(i*4+t*6)
        _petal(b,x,y,(4+3*expand)*_life(u),2.9*_life(u),1.1+sin(i+t*6)*.5,
               "#d27250" if i%2 else "#d49f5e","#e0be78")


def _ice(b,t):
    spread = _ease(t,0,.68)
    strength = .25+.75*sin(pi*t)**.62
    x = 96-49*spread
    for i in range(5):
        h = (i-2)*19
        path = _bent((116,65+h*.24),(89,60+h*.95),(x-21,64+h),
                     .65*_ease(t,.4,1),1)
        b.trail(path,(3.6+i%2)*strength,"#7299a8","#c5d6d4","#344455")
    for j in range(6):
        angle = j*pi/3+.23+.3*t
        u,v = cos(angle),sin(angle)
        r = 7+15*spread+9*t
        cx,cy = x+r*u,64+r*v
        length = (15+j%3*2)*strength
        _facet(b,cx,cy,length,7*strength,angle,"#759db9","#d8dfe0")
        b.trail([(cx-7*v,cy+7*u),(cx-6*u,cy-6*v),(cx+9*v,cy-9*u)],
                3.4*strength*(1-_ease(t,.58,.81)),"#a0c8d1","#d6e1df")
        _facet(b,x+(r+6)*u-5,64+1.45*r*v,5,2.8,angle+.65,"#87b2bc")
    b.flare(x,64,6+13*strength)


def _lightning(b,t):
    # First leader travels to ground; the return stroke branches back upstream.
    reach = .22+.78*_ease(t,-.03,.42)
    gain = .28+.72*sin(pi*t)**.69
    path = [(108,13),(68,28),(86,36),(42,49),(60,61),(32,71),(52,80),(27,105)]
    flick = 5*sin(34*t)
    path = [(108+(x-108)*reach+flick*sin(i*pi*.7),12+(y-12)*reach)
            for i,(x,y) in enumerate(path)]
    b.trail([(x+5,y+3) for x,y in path],3*gain,"#9a7057","#ddbb76","#5f473c")
    b.trail(path,7.8*gain,"#c48f48","#e5d9a4","#48333a")
    for k,nodes in ((1,((-21,6),(-15,-5),(-46,9))),
                    (3,((32,-2),(24,7),(64,2))),
                    (5,((33,12),(25,22),(55,27)))):
        x,y = path[k]
        spread = min(gain,(119-x)/max(1,nodes[-1][0]))
        branch = [(x,y)]+[(x+spread*u,y+spread*v) for u,v in nodes]
        b.trail(branch,4.3*gain,"#d2ae62","#ede1ba")
    x,y = path[-1]
    b.flare(x,y,5+9*gain)
    for i in range(4):
        a = 3.46+i*.83
        _facet(b,x+15*cos(a),y+14*sin(a),3+3*gain,2.6,a,_GOLD)


def _sprout(b,t):
    drawn = _ease(t,0,.65)
    x = 73-20*drawn
    for i in range(3):
        path = _bent((113-i*14,30+i*30),(48+21*i,3+i*26),(x,95))
        u = min(1.,t*1.32+i*.1)
        for j in range(0,19,4):
            if j<19*u:
                b.trail(path[j:j+3],2.6,_GOLD)
        j = round((len(path)-1)*u)
        catch = 1-_ease(u,.76,1)
        _petal(b,*path[j],9*catch,4.5*catch,t*5-i*2,"#67987c","#b1c383")
    stem = 16+43*drawn
    b.trail(_bent((x,108),(x+13,86),(x-3,106-stem)),4.8,"#669474","#b6c885")
    for side in (-1,1):
        span = 7+17*drawn
        y = 88-stem*.49+side*7
        _petal(b,x+side*span*.64,y,span,span*.48,-side*.58+.12*sin(9*t),
               "#658e72","#b5c883")
    b.flare(x-3,93-stem,8+6*drawn)
    release = _ease(t,.56,1)
    if release:
        for i in (-1,1):
            _facet(b,x+27*i*release,93-stem-18*release,6*release,3*release,
                   .7*i,_GOLD)


def _ward(b,t):
    power = .23+.77*sin(pi*t)**.7
    kick = _ease(t,0,.37)-.32*_ease(t,.42,.72)
    x = 70-33*kick
    # Three curved, translucent scales spring out to catch the hit on the left.
    for j in (-1,1,0):
        a = j*.76
        r = 45+8*power
        cx,cy = x+r*(1-cos(a)),64+r*sin(a)
        def tile(u,v):
            return cx+u*cos(a)+v*sin(a),cy-u*sin(a)+v*cos(a)
        h = 7+15*power
        corners = [tile(u*power,v*h) for u,v in
                   ((-7,0),(-2,-1),(17,-1),(31,-.55),(24,.72),(3,1))]
        b.mark("#477a74c4",*corners,edge="#273735",width=2.5)
        b.trail([corners[1],corners[0],corners[-1]],4.6*power,_GOLD,_PAPER)
        b.wash("#7eae99",tile(3,0),tile(8,-.76*h),tile(19,-.68*h))
    radius = 21+34*_ease(t,.1,1)
    b.trail(_arc(x+29,64,radius,radius,2.08,4.2),3.8*power,"#a3c7b3",_PAPER)
    for j in (-1,1):
        b.trail([(x,64),(x-14,64+8*j),(x-10,64+14*j),(x-26,64+26*j)],
                3*power,"#c89959",_PAPER)
    b.flare(x-7,64,6+11*power)


def _debris(b,t,stone=False):
    # Gravity and spin are evaluated at the actual bake time, not a frame index.
    gain = .37+.63*sin(pi*t)**.67
    x = 77
    y = 98
    if stone:
        for j in (-1,1):
            d = 12+30*_ease(t,0,.6)
            b.trail([(x,y),(x+j*d*.46,y+4),(x+j*d*.53,y+11),(x+j*d,y+8)],
                    4*gain,"#768489","#b4bbaa")
    else:
        b.trail(_bent((109,71),(91,99),(44,106)),5*gain,_BRASS,_GOLD)
    for i,(vx,vy) in enumerate(((-61,87),(-47,130),(-21,151),(18,129),
                                (41,81),(-33,73),(31,63),(-54,55))):
        u = .13+.85*t
        cx,cy = x+vx*u,y-vy*u+67*u*u
        spin = i*.83+u*(5 if i%2 else -4)
        radius = (14-i*.92)*gain
        if i<5:
            pts = [(x+vx*v,y-vy*v+67*v*v) for v in
                   (max(0,u-.3),max(0,u-.14),u)]
            b.trail(pts,2.2*gain,"#8298a1" if stone else _GOLD)
        if stone:
            u0,v0 = radius*cos(spin),radius*sin(spin)
            corners = [(cx+u*u0-v*v0,cy+u*v0+v*u0)
                       for u,v in ((-1,-.3),(-.5,-.9),(.6,-.77),(1,.2),(.3,.89),(-.72,.61))]
            b.mark("#6d7e88",*corners,width=2.1)
            b.wash("#b5c4c1",corners[0],corners[1],corners[2],(cx,cy))
            b.wash("#454d58",corners[3],corners[4],corners[5],(cx,cy))
        else:
            _facet(b,cx,cy,radius*1.32,radius*.4,spin,"#b67554","#e1b373")
    b.flare(x,y,5+9*gain)


def _bloom(b,t):
    rise = _ease(t,0,.88)
    gain = .24+.76*sin(pi*t)**.7
    for i in range(2):
        w = 13+39*_ease(t,-.3*i,.95-.27*i)
        y = 95-i*13-15*rise
        b.trail(_arc(64,y,w,w*.28,1.7+t,7.43+t),5*gain,
                "#57937d","#b7d392","#29493e")
    for i in range(6):
        u = (i/6+t*.86)%1
        x = 63+(-1 if i%2 else 1)*(21+16*sin(5*u+i))
        y = 102-84*u
        _petal(b,x,y,(8*gain+2)*_life(u),5*gain*_life(u),-1.45+sin(i+6*t)*.4,
               _GOLD,"#e2d299")
    y = 85-50*rise
    for i in range(5):
        a = i*2*pi/5+t*.8
        span = 8+11*rise
        _petal(b,63+cos(a)*span,y+sin(a)*span,13*gain,8*gain,a,
               "#c5985f","#e2cb8a")
    b.flare(63,y,9+11*gain)


def _moon(b,t):
    gain = .3+.7*sin(pi*t)**.68
    spread = _ease(t,0,.84)
    cx,cy = 79-23*spread,68-8*t
    # A cold ray pierces the opening in the crescent. Two bands of crystals
    # orbit in opposite directions after the ring breaks.
    b.trail(_bent((106,9),(cx+3,cy),(23,115),.61*_ease(t,.56,1),.42+.58*spread),
            7*gain,"#88b7cc","#d6dee0","#2d455d")
    b.trail(_arc(cx,cy,30*gain,34*gain,1.05+t*.7,5.2+t*.7),
            11*gain,"#a2c9d6","#d8ddda","#273e55")
    r = 18+28*spread
    for i in range(2):
        start = i*pi+2*t
        b.trail(_arc(cx,cy,r,r*.68,start,start+2.68),3.1*gain,
                "#88bfcc","#c9dbdd","#31536d")
    for i in range(7):
        a = i*2*pi/7-t*2.4
        _facet(b,cx+r*cos(a),cy+r*.7*sin(a),10*gain,5*gain,a+.73,
               "#6897b9","#d7e3df")
    b.flare(cx+6,cy-5,6+10*gain)


def _sound(b,t):
    # The travelling crests are broken to leave a quiet channel between waves.
    strength = .35+.65*sin(pi*t)**.74
    for i in range(3):
        phase = .13+(2-i)*.17+.52*t
        w = 10+78*phase
        h = 10+51*phase
        x = 102-6*t
        start = 1.83+.11*i
        end = 4.47-.14*i
        pulse = strength*(.76+.24*sin(t*2*pi-i*1.2))
        b.trail(_arc(x,64,w,h,start,end),8*pulse,
                "#cb9350" if i%2 else _GOLD,"#e2d19f","#5b4030")
        b.trail(_arc(x,64,w-8,h-9,2.3,3.62),2*pulse,
                "#d6ac65",_PAPER,"#75553b")
        _facet(b,x+w*cos(start),64+h*sin(start)-4,4*strength,2.4,.22,_GOLD)
    b.flare(98-8*t,64,7+12*strength)
    for i in range(3):
        x = 88+i*13-16*t
        b.trail([(x,31),(x+2,44-i*4),(x+7,47-i*3)],2.8*strength,_GOLD)


def _incense(b,t):
    strength = .26+.74*sin(pi*t)**.68
    cx = 87-31*t
    for i in range(3):
        points = []
        for j in range(22):
            u = .46*t+(1-.42*t)*j/21
            x = cx+sin(7*u+t*4+i*.72)*(9+15*u)+10*(i-1)
            y = 111-u*(62+21*t+5*i)
            points.append((x,y))
        b.trail(points,(10-i*2)*strength,("#b78873","#c1a18c","#d4bb96")[i],
                "#ded0ad","#70504b")
    for i in range(7):
        u = (i/7+.64*t)%1
        x = 61+39*sin(8*u+i*.43+t*3)
        y = 109-94*u
        _petal(b,x,y,(10*strength+2)*_life(u),6*strength*_life(u),3*u+i+t*4,
               "#ac5962","#dc9a8a")
    b.flare(cx-26,80-36*t,5+6*strength)


def _splash(b,t):
    for i in range(2):
        radius = 13+43*t-9*i
        for start,stop in ((.1,2.9),(3.6,5.7)):
            b.trail(_arc(64,76+6*i,radius,.25*radius,start,stop),
                    4-2*t,"#90c1bd","#f1e6cb")
    for i in (-2,-1,1,2):
        x = 64+i*(7+16*t)
        y = 71-abs(i)*28*sin(t*pi)+11*t
        _petal(b,x,y,9-5*t,4-2*t,-pi*.5+i*(.21+t*.45),"#90c1bd","#fff2db")


_BURSTS = {
    "slash": _slash_path, "ember": _fire, "frost": _ice, "bolt": _lightning,
    "leaf": _sprout, "guard": _ward, "chips": _debris,
    "shards": lambda b,t: _debris(b,t,stone=True), "heal": _bloom,
    "shadow": lambda b,t: _slash_path(b,t,shadow=True), "lunar": _moon,
    "aura": _sound, "mist": _incense, "splash": _splash,
}


def burst(symbol: str, t: float) -> Image.Image:
    """Bake one normalized frame. Keep a little ink on the first and last tick."""
    if not 0<=t<=1:
        raise ValueError("the burst phase must be in [0,1]")
    b = _Brush()
    _BURSTS[symbol](b,t)
    image = b.finish()
    opacity = .74+.26*_ease(t,0,.23)-.57*_ease(t,.66,1)
    if opacity<1:
        image.putalpha(image.getchannel("A").point(lambda a: round(a*opacity)))
    return image


@cache
def sprites() -> dict[str, list[Image.Image]]:
    return {key:[burst(key, i/(BURST_FRAMES-1)) for i in range(BURST_FRAMES)]
            for key in _BURSTS}
