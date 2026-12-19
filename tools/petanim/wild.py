"""Low-slung foragers and molten crawlers, cut from the project's own plates."""
from math import cos, hypot, sin, tau
from PIL import ImageDraw, ImageEnhance, ImageOps

from .core import FLOOR, canvas, cut, erase, ink, island, joint, pulse, smooth
from .deform import Ribbon
from .dynamics import gait, ring
from .mechanics import Path

# A quick compression under the diagonal support pair, then spring and coast.
_SKITTER = Path((0,.2),(.17,1),(.38,.34),(.71,-1),(.93,-.38),period=1)
_PUMP = Path((0,-.44,.13),(.17,-1,.8),(.35,-.17,1),(.52,.85,.2),
             (.68,1,-.83),(.84,.12,-.57),period=1)


def facings(species):
    return 2


def _eyelid(r, name, point, radius, color, parent="head"):
    x,y = point
    lid = canvas()
    pen = ImageDraw.Draw(lid)
    pen.ellipse((x-radius,y-radius,x+radius,y+radius),color,outline="#291c12",width=2)
    pen.arc((x-radius+1,y-radius//2,x+radius-1,y+radius//3),10,170,fill="#25180f",width=2)
    r.part(name,lid,point,parent,18,False)


def _blink(f):
    return (f.sleep > .6 or f.action == "death" and f.phase > .35 or
            f.action == "idle" and f.frame == 5 or f.action == "hit" and f.phase < .6)


def _leg_piece(start, end, radius, color):
    part = canvas()
    pen = ImageDraw.Draw(part)
    pen.line((start,end),color,width=radius*2)
    for x,y in (start,end):
        pen.ellipse((x-radius,y-radius,x+radius,y+radius),color)
    pen.line((start[0]-2,start[1]+2,end[0]-2,end[1]-3),"#f0c486",width=1)
    return ink(part,2)


def _legs(r, im, hips, toes, tone, radius):
    chains = []
    for i, (x,y) in enumerate(hips):
        far, rear = i > 1, i % 2
        z = (-6 if far else 7) + rear
        tag = str(i)
        knee = x + (22 if rear else -22), y+20
        ankle = x, FLOOR - 11 - 5*far
        foot = cut(im,toes[rear])
        box = foot.getbbox()
        foot = ink(foot.crop(box),1)
        art = (_leg_piece((x,y),knee,radius,tone), _leg_piece(knee,ankle,radius-2,tone),foot)
        if far:
            art = tuple(ImageEnhance.Brightness(im).enhance(.72) for im in art)
        u,l,p = ("thigh"+tag, "shin"+tag, "paw"+tag)
        r.part(u,art[0],(x,y),"body",z)
        r.part(l,art[1],knee,u,z-.1)
        r.part(p,art[2],ankle,l,z+.1,x=x-int(.65*foot.width),y=ankle[1]+11-foot.height)
        chains.append((u,l,p,ankle,(.05,.53,.55,.03)[i],1 if rear else -1))
    return chains


def _lizard(r, im):
    salad = r.species == "saladmander"
    base = r.key == "pet_saladmander"
    if salad:
        # The evolved plates have a second skirt of leaves and much wider toes.
        head = ([(0,0),(193,0),(183,202),(218,265),(171,310),(93,338),(0,344)] if base else
                [(0,0),(169,0),(151,189),(196,207),(214,271),(169,308),(101,327),(0,327)])
        tail = ([(251,0),(405,0),(405,380),(287,347),(281,291),(304,286),(282,245),(305,234),(258,200)]
                if base else [(232,0),(405,0),(405,367),(309,336),(326,278),(306,235),(270,212),(217,193)])
        belly = ([(85,144),(276,146),(316,225),(312,318),(287,344),(192,353),(101,341),(54,310)]
                 if base else [(53,137),(276,137),(305,203),(336,278),(314,327),(243,350),(156,348),(52,316)])
        eye = (96,284) if base else (92,268)
        neck,root = (165,262),(293,277)
        hips = ((185,333),(265,330),(136,331),(233,331)) if base else (
            (186,332),(288,329),(136,331),(239,331))
        toes = ([(165,377),(178,360),(200,358),(208,378),(167,386)],
                [(245,378),(246,360),(272,355),(284,371),(260,382)]) if base else (
            [(158,382),(163,359),(194,355),(208,380),(207,386)],
            [(260,377),(273,354),(305,351),(311,378),(275,385)])
        tone = "#92724e" if not base else "#706644"
    else:
        head = [(0,208),(117,208),(135,279),(98,296),(100,311),(115,328),
                (103,348),(86,357),(14,365)]
        tail = [(252,242),(396,242),(396,389),(247,389),(226,320)]
        belly = [(83,153),(246,153),(259,275),(254,328),(232,337),(212,347),(178,356),
                 (135,353),(75,324),(70,261)]
        eye,neck,root = (50,293),(105,303),(241,313)
        hips = ((141,325),(214,325),(111,326),(199,326))
        toes = ([(93,378),(106,363),(142,364),(143,380),(115,389)],
                [(202,379),(211,363),(249,363),(251,381),(225,390)])
        tone = "#99714e" if r.key.endswith("shiny") else "#857054"

    # Extend contact patches behind joints. No duplicate static leg or tail.
    body = cut(im,belly)
    if salad:
        body = erase(body,[(248,67),(365,67),(357,238),(304,234),(251,190)])
        body = island(body,(202,245))
    crown = cut(im,head)
    tail_art = cut(im,tail)
    body = erase(body,[(0,0),(95,0),(91,240),(103,290),(75,340),(0,350)])
    r.part("body",ink(body,1),(202,294))
    r.part("head",ink(crown,1),neck,"body",13)
    tail_art = ink(tail_art,1)
    if salad:
        base_art = island(cut(tail_art,[(287,179),(400,179),(400,400),(273,400)]),(352,223))
        tip = island(cut(tail_art,[(0,0),(400,0),(400,204),(0,204)]),(324,141))
        joint_tip = (343,191)
    else:
        base_art = cut(tail_art,[(0,0),(319,0),(319,400),(0,400)])
        tip = cut(tail_art,[(292,0),(400,0),(400,400),(292,400)])
        joint_tip = (305,325)
    r.part("tail",base_art,root,"body",-3)
    r.part("tail_tip",tip,joint_tip,"tail",-4)
    _eyelid(r,"lid",eye,26 if salad else 6,"#b58b65" if salad else "#977a46")
    chains = _legs(r,im,hips,toes,tone,10 if salad else 8)
    r.socket("slot_pack","body",(220,256),111)
    r.socket("slot_gear","body",(192,304),62)

    def pose(f):
        a,t = f.action, f.phase
        moving, running = a in ("walk","run"), a == "run"
        cycles = (3 if running or not salad else 2) if moving else 1
        cycle = t * cycles
        wave = sin(cycle*tau)
        motion = gait(f,cycles,.205 if running else .4,23 if running else 16) if moving else None
        load = _SKITTER(cycle*2)[0] if moving else 0
        look = pulse(t,.2,.36,.64) if a=="idle" else 0
        rest = smooth(f.sleep)
        fall = smooth((t-.13)/.8) if a == "death" else 0
        hit = pulse(t,0,.28,.91) if a == "hit" else 0
        busy = a in ("work","pick","tend","dig","attack")
        strike = pulse(t,.32,.5,.79) if busy else 0
        prep = pulse(t,.03,.28,.47) if busy else 0
        follow = ring(f.frame,f.count*.5,1.2,.55) if busy else 0
        raise_head = pulse(t,.01,.32,.50) if a == "cast" else 0
        spit = pulse(t,.32,.50,.83) if a == "cast" else 0
        coil = pulse(t,.01,.46,.97) if a == "guard" else 0
        bite = strike if a == "attack" else 0
        down = strike-bite
        spring = pulse(t,.27,.42,.58) if a=="attack" else 0
        dx = 19*prep - 17*down - 65*bite + 23*hit + 12*raise_head - 25*spit
        dx += (6 if running else 3)*wave + 6*look + 5*follow
        dy = ((13 if running else 7)*load-(12 if running else 5) if moving else 4*wave)
        dy += -8*prep - 19*spring + 14*rest + 18*fall - 3*follow
        dy += 5*coil - 6*raise_head
        tilt = (4*wave if moving else 0) + 6*prep - 2*down - 13*hit + 124*fall + 5*spring
        f.set("body",dx,dy,tilt,1+.051*bite-.047*prep-.033*load,1-.13*rest+.09*coil+.035*load)
        neck_load = -(5 if running else 3)*load if moving else 0
        f.set("head",-8*down-18*bite-14*spit+8*coil,neck_load,
              2*wave + 10*prep - (14 if salad else 21)*down - 10*bite - 12*rest + 18*hit
              + 21*raise_head - 6*spit - 6*coil + 9*look - 6*follow)
        tail_cycle = t*(2 if moving else 1)
        tail_angle = (15 if salad else 7)*sin((tail_cycle-.2)*tau) + 17*prep - 22*strike - 34*rest
        tail_angle -= 22*coil + 16*raise_head + 12*spit
        f.set("tail",angle=tail_angle if salad else min(-3,tail_angle-10-tilt))
        flick = (18 if salad else 8)*sin((tail_cycle-.38)*tau)
        f.set("tail_tip",angle=flick+13*follow-(12 if not salad else 0)*look)
        if busy:
            f.markers["impact"] = f.point("head",(34,303 if salad else 301))
        if _blink(f):
            f.show("lid")
        for i,(u,l,p,ankle,phase,bend) in enumerate(chains):
            sx = sy = curl = 0
            if motion:
                sx,sy,curl = motion.step(phase)
                curl *= .48
            if a == "dig" and i in (0,2):
                rake = (t + (.5 if i else 0)) % 1
                sx -= 21*pulse(rake,.12,.42,.58) - 18*pulse(rake,.45,.65,.92)
                sy -= 19*pulse(rake,.1,.29,.46)
                curl = 32*pulse(rake,.25,.41,.6)
            hip,fold = r.parts[u].pivot, r.parts[l].pivot
            if fall:
                # Fold the whole chain in the parent's space during the roll.
                f.set(u,angle=-bend*39*fall)
                f.set(l,angle=bend*89*fall)
                f.set(p,angle=-bend*54*fall)
                continue
            # Project a splayed knee outwards. Solving this as a flat chain
            # makes the shin flip as the shoulder passes over a planted paw.
            px = ankle[0]+sx-57*bite-14*spit+9*hit+bend*10*rest
            py = ankle[1]+sy-24*spring
            x,y = f.point("body",hip)
            x += .42*sx if moving else 0
            y = min(y,py-50)
            flare = max(6,27-hypot(px-x,py-y)*.21)
            knee = .54*x+.46*px+bend*flare, .52*y+.48*py
            f.fit(u,hip,fold,(x,y),knee)
            f.fit(l,fold,ankle,knee,(px,py))
            f.place(p,joint(ankle,px-ankle[0],py-ankle[1],curl,1,1))
    return pose


def _lava(r, im):
    winged = r.key.endswith("blazing_dragonfly")
    base = r.key == "pet_lavae"
    if winged:
        for i,poly in enumerate(([(184,241),(229,120),(380,131),(356,198),(232,258)],
                                 [(202,242),(313,205),(390,211),(365,275),(265,267)])):
            r.part("wing"+str(i),ink(cut(im,poly),1),(198,247),z=-3-i)
        im = erase(im,[(187,219),(208,144),(386,131),(391,281),(288,278),(254,260),(217,260)])
    eyes = ((70,300),(104,300)) if base else ((52,272),(83,272))
    ribbon = Ribbon(r, "body", im, (0,132,203,273,335,400), 139, 388)
    for i,(x,y) in enumerate(eyes):
        _eyelid(r,"lid"+str(i),(x,y),11,"#331d19","body")
    r.socket("slot_pack","body_strip1_0",(169,245),95)
    r.socket("slot_gear","body_strip1_0",(154,283),56)

    def pose(f):
        a,t = f.action, f.phase
        moving = a in ("run","walk")
        strength = .17 if a == "run" else .116 if moving else .037
        fall = smooth((t-.13)/.8) if a == "death" else 0
        rest = max(smooth(f.sleep),fall)
        hit = pulse(t,0,.25,.9) if a == "hit" else 0
        strike = pulse(t,.33,.5,.74) if a in ("work","attack") else 0
        rear = pulse(t,.03,.31,.47) if a in ("work","attack") else 0
        lunge = strike if a == "attack" else 0
        snap = ring(f.frame,f.count*.5,1.2,.52) if a in ("cast","attack","work") else 0
        if a == "cast":
            rear = pulse(t,.04,.31,.68)
            lunge = .48*pulse(t,.33,.5,.86)
        if a == "guard":
            rest = .68*pulse(t,0,.42,.97)
            rear = pulse(t,.19,.5,.88)*.48
        wiggle = 0 if a == "frozen" else (1-rest*.88)
        columns = []
        for k,((x,top),(_,bottom)) in enumerate(ribbon.bind):
            i = max(0,k-1)
            front = 1-i/4
            # Local compression travels rearwards. A receding crest pulls
            # the next section forward while the base stays on the ground.
            curl,pressure = _PUMP((2 if moving else 1)*t-i*.19)
            pressure *= wiggle
            curl *= wiggle
            compress = (rear*.25 - strike*.18 + hit*.14 - .055*snap)*front
            dx = curl*(15 if moving else 3) + front*(19*rear + 24*hit - 69*lunge)
            bend = (13*rear-24*strike+17*hit)*front + (10 if moving else 4)*pressure
            sy = 1 + pressure*strength + compress - (.36+.18*fall)*rest
            lift = front*(max(0.,pressure)*(11 if moving else 0)+16*rear+10*lunge)
            columns.append(((x+dx+bend,bottom-(bottom-top)*sy-lift),(x+dx,bottom-lift)))
        ribbon.deform(f,columns)
        f.ground_lock = True
        f.markers["impact"] = f.point("body",(41,300))
        if winged:
            for i in range(2):
                x,y = f.point("body_strip1_0",(198,247))
                flap = (t*(4 if moving else 2)-i*.063)*tau
                f.set("wing"+str(i),x-198,y-247,23*sin(flap)+14*strike+27*rest,
                      1,1-.25*(.5+.5*cos(flap)))
        if _blink(f):
            f.show("lid0")
            f.show("lid1")
    return pose


def build(r):
    im = ImageOps.mirror(r.image)
    pose = _lava(r,im) if r.species == "lavae" else _lizard(r,im)
    r.action("cast",pose)
    r.action("guard",pose)
    return pose
