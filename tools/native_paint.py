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
        elif self.key in ("pigman","bunnyman"):
            self.farmer(c,key.split("_",1)[1])
        elif self.key=="rabbit":
            if key.startswith("antler"): return None
            self.rabbit(c,key)
        elif self.key in ("butterfly","moonmoth","bee","crow","penguin","cave_bat"):
            self.winged(c,key.removeprefix("crow_").removeprefix("bat_").removeprefix("butterfly_"))
        elif self.key in ("mole","otter","grassgekko","catcoon","saladmander","lavae"):
            from native_paint_small import small
            name=key.removeprefix("grassgecko_").removeprefix("catcoon_").removeprefix("gecko_").removeprefix("mole_").removeprefix("lavae_")
            small(self,c,name)
        else:
            from native_paint_large import large
            large(self,c,key.removeprefix("kiki_").removeprefix("lightning_goat_"))
        return c.finish(self.flip)

    def ice(self,c):
        for j in range(4):
            x=9+j*21
            c.poly([(x,51),(x+9,(j*17+self.index*11)%45+2),(x+21,45),(x+17,88),(x+5,97)],
                   (174,213,225,136), "#658993",1.5)
            c.line([(x+9,35),(x+13,48),(x+13,73)],IVORY,1.2)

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
