"""Illustrated parts for the project's native-bank costumes.

The recipes are defined in art space. Each species uses its own facial plate,
coat, appendages and branch details. They are printed once, never composited in
Lua. Every print is made from blank paper and the project's own illustrations.
"""
from functools import lru_cache
from math import sin, cos, pi
from PIL import Image, ImageOps, ImageDraw
from coat_art import Canvas, master, fragment, mix, INK, IVORY, JADE, GOLD, EDGE
from native_catalog import bank_tracks, sockets, routed
from vanilla_skin import ident

# Hand-cut outer ink lines. Four points of overlap are left around articulation
# seams so a sleeve covers its shoulder even when the bank pitches it forwards.
HEAD = [(3,40),(10,22),(19,13),(33,6),(59,3),(75,10),(91,24),(98,45),(97,64),
        (87,80),(66,92),(37,96),(20,88),(8,73)]
TORSO = [(11,17),(21,9),(42,3),(68,6),(81,10),(91,26),(98,55),(92,75),
         (78,91),(53,97),(26,94),(11,80),(2,61),(4,34)]
FEATHER = [(3,13),(21,5),(39,4),(55,12),(75,31),(93,64),(98,95),(78,84),
           (79,91),(60,76),(56,81),(39,62),(24,44),(11,38)]
FLANK = [(7,37),(21,14),(35,8),(32,3),(54,10),(74,6),(84,15),(90,31),(96,37),
         (91,39),(98,65),(92,61),(89,76),(72,89),(57,96),(58,89),(38,94),(21,81),
         (14,83),(15,76),(7,72),(10,67),(3,61)]
PAW = [(9,4),(73,4),(76,40),(87,52),(96,72),(91,90),(74,92),(66,96),(41,93),
       (24,95),(11,87),(4,67),(12,55)]
PIPE = [(15,4),(75,3),(92,24),(80,58),(95,83),(72,96),(25,94),(7,76),(14,43),(5,23)]
ROCK = [(5,32),(25,8),(64,3),(89,18),(98,46),(94,76),(64,94),(27,91),(3,69)]
TAIL = [(2,39),(11,16),(26,25),(45,36),(65,35),(82,24),(96,9),(92,39),
        (75,73),(57,87),(41,95),(51,82),(30,84),(7,69)]
RUMP = {
    "pigman":(6,16,61,84), "bunnyman":(16,42,77,80),"rabbit":(9,46,60,86),
    "bee":(12,34,64,74), "catcoon":(25,32,70,87),"mole":(19,34,60,74),
    "otter":(46,42,84,90), "grassgekko":(42,27,72,68),"penguin":(26,38,70,91),
    "leif":(13,49,85,97),"lightninggoat":(3,62,56,89),"shadow_monkey":(26,38,69,69),
    "lavae":(22,24,60,76),"saladmander":(31,39,61,77),"rocky":(21,14,62,62),
    "crow":(44,42,75,79),"spider_warrior":(24,24,78,89),"rook":(13,46,72,92),
    "tallbird":(22,18,74,57),"butterfly":(68,66,87,91),"moonmoth":(54,68,75,89),
    "cave_bat":(32,41,69,85),
}


@lru_cache(maxsize=30)
def directions(key):
    """Infer rear-only sockets and blink variants from the named poses.

    Never flip the actual actor or alter its authored turns.
    """
    b = sockets(key)
    tracks,_=bank_tracks(key)
    usage, dark, mirrored, impressions = {}, set(), {}, set()
    for action,info in routed(key).items():
        for mask,(_,poses) in tracks[info['name']].items():
            for _,items in poses:
                for code,num,layer,a,bb,c,d,*_ in items:
                    name=b.names.get(code)
                    if not name: continue
                    row=next((r for r in b.frames[name] if r[0]<=num<r[0]+r[1]),None)
                    if not row: continue
                    token=(name,row[0])
                    if action in ("idle","walk","run"):
                        impressions.add(token)
                        usage[token] = usage.get(token,0) | mask
                        if mask & 1: mirrored.setdefault(token,a < 0 and a*d-bb*c < 0)
                    elif action in ("sleep_loop","death","hit"):
                        dark.add(token)
    rear={t for t,m in usage.items() if (m & 50) and not (m & 205)}
    return rear,dark-impressions,mirrored


def iris(c,shut=False,*,hollow=False,sole=False):
    if shut:
        c.arc((7,-11,93,76),4,176,INK,8)
        c.arc((16,-5,88,84),23,148,IVORY,3)
        return
    c.oval((7,8,94,93),"#f9efde",INK,6)
    c.arc((17,14,86,86),199,325,"#c5a977",3)
    if not hollow:
        c.oval((31 if sole else 48,22,85,82),INK,None)
        c.oval((57,29,72,44),IVORY,None)
        c.oval((68,60,75,67),"#f9eabc",None)


def soft(points,turns=2):
    """Round ink corners without rounding the tips of feathers or claws."""
    for _ in range(turns):
        points=[(x*(1-u)+p*u,y*(1-u)+q*u)
                for (x,y),(p,q) in zip(points,points[1:]+points[:1]) for u in (.23,.77)]
    return points


def crescent(c,x,y,r):
    def pt(a,b): return (x+a*r,y+b*r)
    c.poly([pt(.6,-.87),pt(-.14,-.99),pt(-.76,-.59),pt(-1,0),pt(-.87,.62),pt(-.18,1),
            pt(.48,.73),pt(1,.18),pt(.16,.44),pt(-.35,.21),pt(-.43,-.39)],
           JADE,INK,1)


def feather(c,color,light,angle=0):
    c.vignette(FEATHER,light,color,INK,2.4)
    c.line([(8,12),(36,29),(61,55),(88,81)],INK,1.8)
    for i in range(5):
        x=12+i*12
        c.line([(x,14+i*10),(x+9,23+i*10),(x+21,27+i*10)],mix(color,light,.4),1.8)


def sprig(c,cx=37,cy=23,u=1,gem=False):
    """Gold and jade ears of wheat from the project's field badge."""
    def pt(x,y): return cx+x*u,cy+y*u
    c.poly([pt(-20,-11),pt(-11,-12),pt(-4,-8),pt(2,1),pt(-7,0),pt(-16,-4)],GOLD,INK,1.4)
    c.poly([pt(-7,-18),pt(-9,-11),pt(-3,-3),pt(3,0),pt(3,-8),pt(-2,-14)],JADE,INK,1.3)
    c.line([pt(-17,-10),pt(-7,-5),pt(2,1)],EDGE,.8)
    c.line([pt(-6,-15),pt(-2,-6),pt(3,2)],"#a7b687",.8)
    c.oval((*pt(-4,-3),*pt(6,6)),GOLD if gem else JADE,INK,1.8)
    c.oval((*pt(-1,0),*pt(2,2)),IVORY,None)


def tooth(c,open_mouth):
    c.oval((6,8,94,92),"#43232a",INK,6)
    c.oval((27,64,71,85),"#b46558",INK,2)
    for x in (9,56):
        c.poly([(x,27),(x+28,15),(x+19,67 if open_mouth else 49)],IVORY,INK,3)


def segmented(c,color,light,claws=0):
    c.vignette(soft(PAW if claws else PIPE),light,color,INK,3.2)
    if claws:
        for i in range(claws):
            x=25+i*23
            c.poly([(x,73),(x+10,70),(x+17,95),(x+4,84)],"#ceb693",INK,2)
    else:
        c.line([(25,14),(21,45),(27,72)],mix(color,light,.85),3)
        c.line([(75,22),(63,53),(76,79)],mix(color,INK,.35),2)


def plumage(c,im,region,mirror=False):
    c.printed(im,region,FLANK,"#715349",INK,2.1,mirror=mirror)
    for x in (13,19,24):
        c.line([(x,65),(x+7,74),(x+15,78)],"#513e35",1.3)


class Painter:
    def __init__(self,key,source):
        self.key,self.source=key,source
        self.im=master(source)
        self.rear,self.closed,self.mirrored=directions(key)
        self.rump=RUMP[key]
        self.advanced=source.startswith("evo_") or source.startswith(("pigman_foreman","bee_medic"))
        sample=fragment(self.im,self.rump,(32,32))
        pigments=[p[:3] for p in sample.getdata() if p[3]>180]
        pigments.sort(key=sum)
        if not pigments: raise ValueError(source+" has no artwork in the selected print")
        self.dark,self.mid,self.light=[pigments[int((len(pigments)-1)*f)] for f in (.23,.57,.86)]
        self.skin = mix(self.light,self.mid,.14)
        self.trim = GOLD if self.advanced else JADE

    def draw(self,key,index,size):
        self.symbol,self.index=key,index
        self.back = (key,index) in self.rear
        self.shut = (key,index) in self.closed
        self.flip = self.mirrored.get((key,index),False)
        c = Canvas(size)
        if key == "swap_frozen":
            self.ice(c)
        elif self.key=="pigman":
            self.pig(c,key.removeprefix("pig_"))
        elif self.key=="bunnyman":
            self.farmer(c,key.split("_",1)[1])
        elif self.key=="rabbit":
            if key.startswith("antler"): return None
            self.rabbit(c,key)
        elif self.key=="bee":
            self.winged(c,key)
        elif self.key in ("butterfly","moonmoth","crow","penguin","cave_bat"):
            raise NotImplementedError(f"No wing recipe for {self.key}")
        elif self.key in ("mole","otter","grassgekko","catcoon","saladmander","lavae"):
            from native_paint_small import small
            name=key.removeprefix("grassgecko_").removeprefix("catcoon_").removeprefix("gecko_").removeprefix("mole_").removeprefix("lavae_")
            small(self,c,name)
        else:
            from native_paint_large import large
            large(self,c,key.removeprefix("kiki_").removeprefix("lightning_goat_"))
        return c.finish(self.flip)

    def register(self,x,y,w,h):
        """Local plate registration only; no changes to actor scale or motion.

        The profile and front share the short pig legs with opposite signs:
        open just enough space at rest without crossing the feet from the front.
        """
        if self.key=="bee" and self.symbol=="foot" and "apiary_steward" in self.source:
            return x,y+h*.14,w*1.06,h*1.07
        if self.key=="pigman":
            k=self.symbol.removeprefix("pig_").removesuffix("_trans")
            i=self.index
            if k=="head" and i==1:
                return x-.10*w,y-(.38 if self.advanced else .30)*h,1.24*w,1.16*h
            if k=="ear" and i==1:
                return x-.43*w,y-.29*h,1.24*w,1.12*h
            if k=="head" and i in (0,3,5,10,11):
                return x,y-.14*h,1.14*w,1.09*h
            if k=="ear" and i==0:
                return x,y-.18*h,w,h
            if k=="cheeks":
                return x,y-.18*h,w,h
            if k=="arm" and i==1:
                # Bring the shoulder up while keeping the reaching hoof at
                # its existing distal socket. The decorated sleeve is broader.
                if self.advanced:
                    return x-.15*w,y-.14*h,1.32*w,1.19*h
                return x-.1*w,y-.08*h,1.08*w,1.10*h
            if k=="arm" and i==10:
                return x-.06*w,y-.035*h,(1.34 if self.advanced else 1.13)*w,1.14*h
            if k=="arm" and i==2:
                return x,y-.08*h,w,1.08*h
            if k=="leg" and i==0:
                return x+.17*w,y+.018*h,.86*w,h
        return x,y,w,h

    def ice(self,c):
        for j in range(4):
            x=9+j*21
            c.poly([(x,51),(x+9,(j*17+self.index*11)%45+2),(x+21,45),(x+17,88),(x+5,97)],
                   (174,213,225,136), "#658993",1.5)
            c.line([(x+9,35),(x+13,48),(x+13,73)],IVORY,1.2)

    def winged(self,c,k):
        """Bee plates only; face 1 is shared by rear views and resting poses."""
        if self.key!="bee":
            raise NotImplementedError(self.key)
        medic = self.source.startswith("bee_medic")
        steward = "apiary_steward" in self.source
        silver = self.source.endswith("_shiny")
        amber = "#e2b449" if not silver else "#e6d9bb"
        buff = "#fcdf8a" if not silver else "#faf2e1"
        velvet = "#241e22" if not silver else "#3c3042"
        if k=="inner wing":
            # Both reflected wing passes hinge on the short end at the left.
            shape=soft([(3,63),(22,25),(48,7),(73,4),(94,13),(98,48),(91,74),
                        (64,87),(38,81),(12,70)],1)
            paper=(213,236,207) if silver else (253,239,215) if medic else (255,252,248)
            membrane=(*paper,157 if self.index else 211)
            line="#716054" if medic else "#33231c"
            c.poly(shape,membrane,INK,4.2)
            if medic:
                c.line([(8,64),(27,55),(49,49),(73,27),(94,24)],line,2.4)
                c.line([(13,66),(41,72),(77,67),(95,49)],line,1.8)
                for x,y in ((32,38),(50,21),(66,45),(81,32),(59,67)):
                    c.line([(x-7,y),(x,y-11),(x+8,y-8),(x+10,y+4),(x+4,y+13),(x-6,y+11),(x-7,y)],line,1.4)
            else:
                # The workers' white wing has a bold broken fold, not the
                # healer's translucent honeycomb.
                region=(6,12,38,30) if steward else (1,13,34,36)
                c.inlay(self.im,region,cut=shape,mirror=True)
                c.line(shape+[shape[0]],INK,3.6)
            c.line([(29,29),(48,15),(70,10),(87,16)],"#fffdf4",2)
            # The bank fans index 1 out several times around one primary
            # membrane. These are transparent sweep edges, not extra wings.
            opacity=.28 if self.index else .93
            c.image.putalpha(c.image.getchannel("A").point(lambda value: round(value*opacity)))
        elif k=="face":
            face=soft([(2,55),(9,39),(23,32),(43,30),(70,33),(88,41),(99,66),
                       (93,81),(72,95),(44,98),(21,91),(9,77)])
            c.vignette(face,"#534137",velvet,INK,3)
            if self.back:
                for i in range(6):
                    c.line([(17+i*9,47),(25+i*9,73),(36+i*9,86)],"#6f5a46",1.5)
                c.line([(7,52),(33,42),(78,38),(94,48)],INK,8)
                c.line([(7,52),(33,42),(78,38),(94,48)],GOLD if self.advanced else JADE,4)
            else:
                region=(57,20,95,46) if medic else (55,22,94,44) if steward else (45,19,89,44)
                c.inlay(self.im,region,(1,29,99,98),cut=face)
            if medic:
                c.line([(42,39),(43,22),(53,8),(63,7),(69,13)],INK,4.5)
                c.line([(67,39),(77,16),(86,10),(94,15),(96,21)],INK,4)
                c.oval((63,9,72,16),EDGE,INK,1)
                c.oval((92,16,99,23),EDGE,INK,1)
                c.inlay(self.im,(43,12,96,28),(4,14,97,50),
                        cut=[(6,15),(27,15),(45,28),(74,24),(88,14),(97,28),
                             (94,47),(70,43),(44,41),(9,49)])
            else:
                region=(54,1,100,29) if steward else (54,0,100,23)
                c.inlay(self.im,region,(5,0,97,47),
                        cut=[(5,2),(94,0),(97,38),(68,43),(35,46),(9,34)])
        elif k=="body":
            abdomen=soft([(12,24),(28,8),(56,4),(74,10),(92,25),(92,41),
                           (98,58),(90,78),(74,89),(43,98),(16,86),(4,66),(7,43)],1)
            c.vignette(abdomen,amber,mix(amber,velvet,.38),INK,2.9)
            section=(12,37,57,84) if medic else (9,35,61,73) if steward else (4,36,41,75)
            c.inlay(self.im,section,(2,14,99,99),cut=abdomen)
            ruff=soft([(11,30),(18,17),(29,8),(56,4),(75,12),(87,24),(71,21),
                       (73,27),(54,20),(39,26),(42,19),(23,29),(25,21)],1)
            c.vignette(ruff,buff,mix(amber,EDGE,.17),EDGE,1.6)
            for j in range(8):
                x=21+7*j
                y=9+((x-48)*.094)**2
                c.line([(x+4,y),(x,y+4),(x-3,y+9)],mix(amber,EDGE,.61),1.05)
            c.line(abdomen+[abdomen[0]],INK,2.5)
            if medic:
                c.line([(82,36),(74,49),(73,61),(63,67)],EDGE,4)
                c.inlay(self.im,(49,58,89,100),(41,47,96,95),
                        cut=[(54,48),(85,48),(93,61),(96,78),(85,89),(87,96),(61,94),
                             (41,81),(43,66)])
            elif steward:
                c.line([(28,17),(42,26),(69,30)],EDGE,5)
            else:
                for x in (18,23,28):
                    c.line([(x,45),(x+12,41),(x+20,42)],"#604328",1.8)
        elif k=="nose":
            c.line([(23,15),(42,28),(59,46),(74,68),(72,84),(60,92),
                    (44,90),(34,83),(37,74),(46,71)],INK,12)
            c.line([(44,35),(62,56)],"#785238",2.8)
        elif k=="stinger":
            c.vignette([(15,8),(80,7),(65,32),(51,97),(35,39)],"#564438",INK,INK,4.5)
            c.poly([(34,22),(53,21),(50,78)],IVORY,None)
        elif k=="foot" and steward:
            c.line([(23,3),(31,17),(58,45)],EDGE,11)
            c.inlay(self.im,(54,60,94,89),(0,13,100,100),
                    cut=[(10,12),(36,3),(63,14),(79,40),(97,59),(90,90),(61,98),
                         (15,93),(4,71),(3,54),(19,35)])
        elif k in ("arm","foot"):
            c.line([(30,8),(47,24),(58,52),(64,78),(57,83)],INK,11)
            c.oval((55,70,73,84),velvet,INK,3)
            c.line([(38,17),(57,61)],"#725235",2.8)
            if medic and k=="arm":
                shape=soft([(6,22),(16,8),(35,5),(57,15),(75,43),(63,59),
                            (57,51),(48,66),(38,52),(29,55)],1)
                c.printed(self.im,(43,42,61,61),shape,amber,INK,3.7)
                for j in range(3):
                    c.line([(21+10*j,18),(36+9*j,45)],EDGE,1.85)
        else:
            raise ValueError(f"Unknown bee plate: {k}")

    def pig_face(self,c,skin,shadow,moon):
        i = self.index
        back = i==2
        master = self.advanced and not moon
        closed = i in (4,6,7,8)
        if i==1:
            # The side profile keeps the actual inked eye, cheek, tusk and
            # snout. Stop before the reference's diagonal tool handle.
            region = (49,3,89,47) if master else (46,2,99,44) if moon else (40,9,100,61)
            mask=[(23,30),(32,15),(57,1),(83,1),(89,23),(98,60),(100,86),
                  (80,95),(49,100),(28,94),(20,86),(15,70),(22,59)]
            c.inlay(self.im,region,cut=mask)
            c.line([(18,77),(24,89),(37,95),(56,97)],EDGE,1.15)
            return
        cheek=soft([(3,39),(9,21),(23,10),(47,6),(69,9),(88,17),(96,39),
                    (96,62),(88,80),(72,93),(49,98),(25,91),(7,75)],1)
        c.vignette(cheek,skin,shadow,INK,2.45)
        if back:
            c.arc((7,8,95,38),17,171,JADE,5)
            c.arc((8,12,94,41),17,171,GOLD,1.9)
            return
        # Woven leaf band sits above the brow and does not follow the eyes.
        c.line([(7,28),(30,20),(55,18),(78,21),(94,28)],INK,10)
        c.line([(7,28),(30,20),(55,18),(78,21),(94,28)],JADE if not master else GOLD,6)
        for x,y in ((11,26),(22,23),(33,20),(45,19),(58,19),(69,20),(80,23)):
            c.line([(x,y+3),(x+4,y),(x+8,y-2)],INK,2.8)
            c.line([(x+1,y+3),(x+4,y+1),(x+7,y-1)],GOLD if not master else EDGE,1.5)
        if self.advanced:
            sprig(c,50,20,1.13,True)
            c.poly([(49,13),(56,18),(50,26),(42,19)],GOLD,INK,1.5)
            c.oval((47,16,53,23),JADE,None)
        else:
            sprig(c,25,22,1.19)
        for side in (-1,1):
            x=50+side*21
            c.line([(x-11*side,37),(x+2*side,33),(x+10*side,33)],INK,3.1)
            if closed:
                c.arc((x-8,32,x+8,46),9,173,INK,2.8)
            else:
                c.oval((x-5,37,x+5,50),INK,None)
                c.oval((x-3,38,x+.2,42),IVORY,None)
                c.arc((x-7,39,x+7,53),24,143,EDGE,1.2)
            for n in range(3):
                c.line([(x+12*side,54+n*3),(x+8*side,58+n*3)],shadow,1.15)
        lip=soft([(17,67),(34,75),(67,75),(83,66),(69,87),(52,91),(32,87)])
        c.poly(lip,"#432520" if master or i in (5,10) else shadow,INK,2)
        if master:
            c.arc((33,78,70,88),197,350,"#b16d63",2.3)
        for x,sign in ((24,-1),(76,1)):
            h=13 if self.advanced else 7
            c.poly([(x-6*sign,76),(x,78),(x+4*sign,73),(x+6*sign,72-h),(x-4*sign,68)],IVORY,INK,1.7)
        nose=soft([(24,56),(33,49),(51,47),(68,49),(77,57),(78,70),(65,77),
                   (47,79),(31,75),(23,67)])
        c.vignette(nose,skin,mix(shadow,"#bc7560",.27),INK,2.1)
        for x in (39,61):
            c.oval((x-3.5,54,x+3.5,70),INK,None)
        c.arc((27,50,73,76),208,324,mix(skin,IVORY,.51),1.4)

    def pig_body(self,c,skin,shadow,moon):
        rear=self.index==2
        side=self.index in (1,3)
        advanced=self.advanced
        mantle=soft([(3,44),(9,24),(21,11),(44,2),(68,3),(81,12),(91,26),
                     (98,51),(94,70),(86,82),(68,91),(33,94),(12,78),(4,65)])
        c.vignette(mantle,skin,mix(skin,shadow,.64),INK,1.9)
        # Feather the end of the fur print into the shoulder rather than
        # carrying a rectangular strip of the portrait or its wooden haft.
        source=(6,0,51,33) if moon else (34,7,53,16) if advanced else (5,1,47,28)
        ground=c.image.copy()
        c.inlay(self.im,source,(2,0,96,44),cut=mantle)
        fade=Image.new("L",(1,100))
        fade.putdata([round(255*min(1,max(0,(y-9)/24))) for y in range(100)])
        c.image.paste(ground,(0,0),fade.resize(c.image.size,Image.Resampling.BILINEAR))
        c.line(mantle+[mantle[0]],INK,1.9)
        if moon:
            for j in range(7):
                x=13+j*11
                y=14+(x-45)**2/170
                c.poly([(x-3,y+8),(x+8,y+5),(x+14,y+2),(x+10,y+9),(x-1,y+12)],
                       mix(shadow,skin,.35),None)
                c.line([(x-1,y+11),(x+6,y+7),(x+9,y+4)],mix(EDGE,shadow,.4),1.35)
                c.line([(x-2,y+8),(x+6,y+4)],IVORY,1.7)
        else:
            for x in range(15,85,4):
                y=4+((x-51)/12)**2
                c.poly([(x,y+1),(x+1.3,y+3),(x+sin(x)*2,y+9+4*sin(x*2))],
                       mix(EDGE,shadow,.25),None)
        for side_sign in (-1,1):
            x=50+side_sign*42
            for j in range(6):
                y=32+j*5+(x%3)
                c.line([(x-side_sign*(9+j%2),y-4),(x-5*side_sign,y+1),(x-2*side_sign,y+1)],
                       mix(EDGE,shadow,.71),.95)
        if rear:
            band=[(8,29),(22,25),(39,24),(58,25),(77,26),(91,30)]
            c.line(band,INK,6)
            c.line(band,JADE,3.6)
            for x,y in ((10,28),(23,25),(37,24),(52,25),(65,25),(80,28)):
                c.line([(x,y+1.6),(x+5,y-1.3),(x+11,y-1)],GOLD,1.8)
            sprig(c,74,26,1.1,advanced)
        if not advanced:
            for x,y in ((16,55),(22,58),(26,62)):
                c.arc((x-16,y-27,x+14,y+3),33,133,EDGE,1.1)
            if side: crescent(c,68,57,7.8)
            elif rear:
                c.arc((43,62,61,74),130,455,INK,1.65)
                c.arc((47,64,56,70),213,410,EDGE,1.45)
        skirt=[(12,75),(55,78),(86,75),(91,91),(82,94),(72,91),(69,95),
               (50,92),(43,95),(27,92),(19,95),(9,91)]
        thatch=(9,80,69,94) if advanced else (32,84,58,94)
        c.printed(self.im,thatch,skirt,"#b2874c",INK,1.7)
        for j in range(10):
            x=16+j*7
            c.poly([(x-2,79),(x+1,81),(x+3,92-j%3)],"#b18049",None)
            c.line([(x,82),(x+2,89-j%2)],"#d8ad68",.8)
        if advanced:
            canvas="#394b49" if self.source.endswith("_shiny") else "#784936"
            for side_sign in (-1,1):
                x=50+side_sign*32
                end=50+side_sign*(-15 if rear else 22)
                strap=[(x-6,24),(x+5,20),(end+6,73),(end-7,73)]
                c.poly(strap,"#674534",INK,1.8)
                c.line([(x+3,31),(end+2,67)],GOLD,.8)
                c.oval((x-5,23,x+5,31),GOLD,EDGE,1.4)
                c.oval((x-2.5,25,x+3,29),EDGE,None)
                for j in range(4):
                    u=x+(end-x)*(.27+j*.088)
                    c.line([(u-3,35+j*4),(u-2,37+j*4)],"#bf915c",1)
            bib=[(21,56),(42,57),(79,55),(86,87),(60,91),(34,90),(13,85)]
            c.poly(bib,canvas,INK,1.7)
            area=(36,54,71,89) if not moon else (34,51,77,91)
            c.inlay(self.im,area,(11,52,88,92),cut=bib)
            c.line([(20,55),(51,57),(80,55)],EDGE,1.8)
            if moon and not rear:
                c.inlay(self.im,(34,42,74,62),(11,30,89,60),
                        cut=[(14,42),(78,36),(74,51),(59,57),(44,53),(32,58)])
            if rear:
                c.poly(soft([(35,49),(58,43),(66,58),(46,63)]),EDGE,INK,1.7)
                for x in (46,53): c.oval((x-2,51,x+3,55),GOLD,None)
                c.line([(16,66),(52,68),(84,64)],EDGE,5)
                c.line([(17,65),(52,67),(84,63)],GOLD,1.2)

    def pig(self,c,k):
        silver=self.source.endswith("_shiny")
        moon="moon_pig" in self.source
        skin,shadow=("#e3cbbd","#997a73") if moon else (
            ("#eedbbb","#b58d66") if silver else ("#dfaa97","#ac6655"))
        k=k.removesuffix("_trans")
        if k=="head":
            self.pig_face(c,skin,shadow,moon)
        elif k in ("torso","spin_bod"):
            self.pig_body(c,skin,shadow,moon)
        elif k=="arm":
            bent=c.w>=c.h*.85
            shape=soft([(15,13),(38,3),(63,6),(82,19),(78,35),(65,54),
                        (68,65),(84,78),(82,94),(59,97),(37,89),(23,69),
                        (8,42),(7,26)])
            c.vignette(shape,skin,shadow,INK,2.8)
            if self.advanced:
                region=(5,31,41,83) if moon else (1,25,40,82)
                c.inlay(self.im,region,(2,1,95,90),cut=shape)
            else:
                for y in (41,46,51):
                    c.line([(20,y),(31,y+4),(47,y+4)],mix(EDGE,shadow,.22),1.4)
                c.line([(31,14),(25,24),(21,39)],mix(skin,IVORY,.36),2)
            hoof=soft([(33,78),(52,73),(78,76),(87,82),(83,94),(71,97),(45,94)])
            c.vignette(hoof,"#725045","#372820",INK,2.4)
            c.line([(57,84),(63,96)],INK,1.7)
            if moon:
                c.poly([(24,58),(64,55),(79,70),(34,78)],"#684a40",INK,2.3)
                c.poly([(43,66),(55,60),(68,64),(56,70)],IVORY,EDGE,2)
            elif self.advanced and not bent:
                c.line([(38,69),(61,71),(79,70)],GOLD,1.4)
        elif k=="leg":
            shape=soft([(6,11),(76,3),(79,53),(96,82),(88,94),(26,96),(8,82),(22,45)])
            c.vignette(shape,skin,shadow,INK,4.5)
            c.poly([(17,65),(75,61),(93,84),(83,94),(15,93)],"#422d29",INK,3.7)
            c.line([(39,88),(44,73)],INK,2.9)
        elif k=="ear":
            if self.index==1:
                if self.advanced:
                    ear=soft([(15,69),(24,41),(48,19),(70,10),(79,12),(72,32),
                              (71,66),(62,91),(37,85)],1)
                    c.vignette(ear,skin,shadow,INK,3)
                    c.poly([(26,64),(34,43),(65,22),(52,47),(56,77)],shadow,EDGE,1.7)
                else:
                    c.inlay(self.im,(25,15,56,42),cut=[(1,33),(24,29),(18,10),
                            (39,13),(58,28),(89,20),(99,53),(75,73),(66,95),
                            (45,72),(37,57),(14,52)])
            else:
                ear=[(10,9),(32,13),(74,32),(91,78),(60,92),(26,73),(8,42)]
                c.vignette(soft(ear,1),skin,shadow,INK,3)
                c.poly([(16,24),(36,34),(52,65),(29,51)],mix("#9e4d47",shadow,.5),EDGE,2)
        elif k=="skirt":
            strand=fragment(self.im,(25,81,62,95),(174,62)).transpose(Image.Transpose.ROTATE_90)
            border=[(14,10),(85,4),(93,36),(86,75),(89,94),(12,96),
                    (24,83),(6,79),(22,58),(6,41),(21,32),(8,28)]
            c.printed(strand,(0,0,100,100),border,EDGE,INK,3)
        elif k=="cheeks":
            for sign in (-1,1):
                cheek=[(50+sign*x,y) for x,y in
                       ((32,12),(45,24),(49,41),(35,61),(25,56),(30,34))]
                c.vignette(soft(cheek),skin,shadow,EDGE,1.7)
        elif k=="were_fur":
            plumage(c,self.im,(17,8,56,21))
        else:
            raise ValueError(f"Unknown pig plate: {k}")

    def farmer(self,c,k):
        pig=self.key=="pigman"
        arm=("#81513d" if pig else "#d2bd9c")
        if k in ("head","head_trans"):
            if self.back:
                plumage(c,self.im,(12,12,60,48))
                return
            if self.index==0:
                c.vignette(soft(HEAD),self.light,arm,INK,2.1)
                c.arc((13,5,87,36),189,351,JADE,4.3)
                sprig(c,27,19,1.05,self.advanced)
                for x in (27,70):
                    if self.shut: c.arc((x-7,28,x+7,46),6,172,INK,3)
                    else:
                        c.oval((x-6,31,x+5,44),INK,None)
                        c.oval((x-4,32,x-1,36),IVORY,None)
                if pig:
                    c.oval((23,46,77,78),mix(self.mid,"#d78374",.65),INK,2.4)
                    for x in (38,60): c.oval((x-3,54,x+3,69),INK,None)
                    c.line([(30,80),(53,84),(70,78)],INK,2)
                else:
                    c.poly([(42,49),(58,49),(50,59)],"#a7656b",INK,1.6)
                    for x in (33,51): c.arc((x,46,x+18,69),9,168,INK,2.4)
                return
            if pig:
                region = ((57,6,100,52) if "foreman" in self.source else
                          (52,5,100,52) if self.advanced else (46,11,100,63))
                silhouette=[(3,25),(8,8),(28,4),(48,10),(65,18),(76,38),(88,42),
                            (97,45),(99,66),(89,76),(68,83),(56,95),(30,97),(5,83)]
            else:
                region=(41,14,99,54)
                silhouette=[(2,20),(20,5),(57,7),(69,20),(96,43),(98,61),
                            (79,63),(70,75),(74,90),(46,83),(28,95),(10,79)]
            c.printed(self.im,region,soft(silhouette),self.light,INK,1.8)
            if self.shut:
                c.arc((54,22,73,48),2,176,INK,3.2)
        elif k in ("torso","torso_trans","spin_bod"):
            # Pig shoulder humps sit above the separate, forward-facing snout.
            section = (5,2,66,91) if pig else (19,35,76,89)
            if self.advanced: section = (4,3,69,94) if pig else (17,41,82,92)
            if self.back or self.index==0:
                c.vignette(soft(TORSO),self.skin,mix(self.mid,arm,.42),INK,1.7)
                if self.advanced:
                    c.inlay(self.im,(26,62,79,87),(10,56,90,85),cut=[(10,58),(88,58),(87,80),(57,85),(12,80)])
                if not self.back and not pig: c.arc((30,30,71,62),12,165,self.mid,2)
            else:
                c.printed(self.im,section,soft(TORSO),self.skin,INK,1.7)
            if self.back and pig:
                c.arc((12,11,93,38),189,358,JADE,4)
            if pig and not self.advanced:
                c.inlay(self.im,(14,79,60,94),(14,75,86,94),cut=[(13,79),(83,78),(75,91),(25,90)])
        elif k in ("arm","arm_trans"):
            if not pig and c.w>.72*c.h:
                c.vignette(soft([(6,23),(31,12),(46,29),(49,53),(91,66),(99,76),(95,85),
                                  (77,86),(40,80),(14,70),(6,61)]),self.light,self.mid,EDGE,1.6)
                for i in (0,7): c.line([(79+i,77),(84+i,84)],EDGE,1.25)
                return
            contour=[(10,25),(27,7),(47,5),(69,11),(78,27),(77,42),(88,71),(81,87),
                     (68,96),(49,96),(33,91),(33,78),(20,66),(9,48)]
            c.vignette(soft(contour),self.light,mix(self.mid,arm,.33),INK,2.1)
            c.line([(20,28),(19,44),(28,61)],mix(self.light,IVORY,.25),2)
            c.arc((32,22,76,49),12,75,EDGE,1.5)
            c.poly(soft([(30,78),(54,81),(83,74),(85,86),(71,94),(48,96),(31,88)]),
                   "#533c31" if pig else self.light,INK,2)
            c.line([(52,88),(57,94)],INK,2)
            if self.advanced:
                c.poly([(10,59),(48,63),(83,55),(84,69),(46,73),(13,69)],"#735136",INK,2.3)
                c.oval((38,63,50,70),GOLD,None)
        elif k in ("ear","ear_trans"):
            if pig:
                c.vignette([(12,11),(38,14),(69,37),(87,80),(76,93),(31,77),(9,52)],
                           self.light,arm,INK,3.4)
                c.poly([(21,24),(53,39),(73,73),(38,59)],"#985457",EDGE,2)
            else:
                c.vignette(soft([(9,5),(22,3),(61,14),(85,34),(92,96),
                        (58,95),(27,73),(7,31)]),self.light,self.skin,INK,3)
                c.line([(17,15),(47,37),(70,86)],"#ac7059",6)
        elif k in ("leg","leg_trans"):
            c.vignette(PAW,arm,"#382623" if pig else self.light,INK,4)
            c.line([(12,76),(64,71),(84,75)],INK,2.8)
        elif k=="skirt":
            c.printed(self.im,(12,76,71,95),TORSO,arm)
        else:
            c.printed(self.im,(30,9,55,44),FLANK,self.mid)

    def rabbit(self,c,k):
        if k=="head":
            c.vignette(HEAD,self.light,self.mid,INK,2.7)
            c.arc((1,12,95,59),187,358,self.trim,6)
            sprig(c,30,23,1.32,self.advanced)
        elif k.startswith("ear"):
            c.printed(self.im,(41,0,69,34),[(24,4),(53,3),(83,24),(92,51),(88,94),
                     (51,92),(16,58),(8,28)],self.skin,INK,3)
            c.line([(21,14),(43,35),(61,65),(70,87)],"#bf8171",8)
        elif k in ("torso","chest"):
            c.printed(self.im,self.rump if k=="torso" else (35,60,60,80),soft(FLANK),self.mid,INK,2.3)
        elif k=="whiskers":
            for h in (31,55):
                c.line([(32,h),(49,h-3),(64,45)],INK,1.6)
        elif k.startswith("eye"): iris(c,self.shut,hollow=True)
        elif k=="mouth":
            c.poly([(27,40),(81,43),(56,62)],"#6f4235",INK,4)
            c.line([(56,62),(48,68),(69,75)],INK,3)
        elif k=="tail": plumage(c,self.im,(9,68,28,88))
        else: segmented(c,self.mid,self.light,3 if k=="foot" else 0)
