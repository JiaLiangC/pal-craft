"""Build the original forge UI atlas. Requires Pillow; no game files as input."""
from math import sin, cos, pi
from pathlib import Path
from random import Random
from struct import pack
from xml.etree import ElementTree as XML

from PIL import Image, ImageDraw, ImageColor

OUT = Path(__file__).resolve().parents[1] / "images"
SIDE = 1024
sheet = Image.new("RGBA", (SIDE, SIDE))
atlas = XML.Element("Atlas")
XML.SubElement(atlas, "Texture", filename="pc_forge.tex")
elements = XML.SubElement(atlas, "Elements")
rng = Random(83)
ink, iron, bronze, brass, gold = "#120e11", "#293338", "#814124", "#d58c3e", "#ffda82"
ivory, mint, aqua, red, green = "#fff0be", "#88f4d2", "#2a9e99", "#e55736", "#9abc55"


def tile(name, im, x, y):
    w, h = im.size
    assert x+w <= SIDE and y+h <= SIDE
    sheet.paste(im, (x, y))
    XML.SubElement(elements, "Element", name="pc_"+name+".tex",
                   u1=str((x+.5)/SIDE), u2=str((x+w-.5)/SIDE),
                   v1=str(1-(y+h-.5)/SIDE), v2=str(1-(y+.5)/SIDE))


def panel(name, w, h, color, rim, cut=12):
    im = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(im)
    def bevel(inset, fill):
        a, b = w-inset-1, h-inset-1
        c = max(2, cut-inset//2)
        d.polygon([(inset+c,inset),(a-c,inset),(a,inset+c),(a,b-c),
                   (a-c,b),(inset+c,b),(inset,b-c),(inset,inset+c)], fill)

    for i, col in enumerate([ink, ink, gold, rim, bronze, ink, "#181719", rim, color]):
        bevel(i, col)
    inner = ImageColor.getrgb(color)
    for _ in range(w*h//6):
        x, y = rng.randrange(12,w-12), rng.randrange(11,h-11)
        k = rng.randint(-6,6) + int(4*cos(x/w*2*pi)+3*sin(y/h*2*pi))
        d.line((x,y,min(w-10,x+rng.randint(0,8)),y+int(name=="leather")),
               tuple(c+k for c in inner))
    if name == "leather":
        for y in [11,h-12]:
            for x in range(22,w-22,8):
                d.line((x,y,x+4,y), "#d09c59", 2)
        for x in [12,w-13]:
            for y in range(20,h-20,8):
                d.line((x,y,x,y+4), "#d09c59", 2)
    rad = 4 if h < 100 else 6
    for x in [cut+2, w-cut-3]:
        for y in [cut+2,h-cut-3]:
            d.ellipse((x-rad-2,y-rad-2,x+rad+2,y+rad+2),ink)
            d.ellipse((x-rad,y-rad,x+rad,y+rad),rim, gold)
            d.line((x-2,y+2,x+2,y-2),ink,2)
    if name in ("frame","furnace","nest"):
        for y, flip in [(7,1),(h-8,-1)]:
            for sign in (1,-1):
                cx=w//2
                d.polygon([(cx,y+flip*14),(cx+sign*14,y+flip*6),
                           (cx+sign*70,y),(cx+sign*12,y-flip*3),(cx,y-flip*6)],rim,ink)
                for a in range(3):
                    u=cx+sign*(20+a*7)
                    d.line((u,y,u+sign*4,y+3*flip),gold,2)
            d.polygon([(cx,y-6*flip),(cx+8,y+flip),(cx,y+11*flip),(cx-8,y+flip)],
                      mint if name=="frame" else "#ff9955",ink,2)
        if name=="nest":
            for i in range(8):
                y=34+i*26
                for x,k in [(10,1),(w-10,-1)]:
                    d.polygon([(x,y),(x+k*14,y-8),(x+k*5,y+4),(x,y+22)],"#d29467",ink)
    return im


for key,x,y,w,h,bg,edge in [
    ("frame",0,0,768,448,"#191d21",brass), ("panel",772,0,252,220,"#293135","#988050"),
    ("banner",772,224,252,58,"#64311f",brass), ("leather",0,452,328,256,"#4b3025","#b57439"),
    ("furnace",332,452,328,256,"#392627","#da6c3a"), ("nest",664,452,328,256,"#37262e","#bc6744"),
]:
    tile(key,panel(key,w,h,bg,edge),x,y)
for i,(name,bg,edge) in enumerate([("iron","#192126","#75817b"),("brass","#35281d",brass),
                                    ("leather","#432719","#ad7540")]):
    tile("slot_"+name,panel(name,64,64,bg,edge,8),780+i*76,305)


def icon(name):
    im = Image.new("RGBA",(192,192))
    d = ImageDraw.Draw(im)
    def poly(points,fill,edge=ink,width=2):
        d.polygon([(x*3,y*3) for x,y in points],fill,edge,3*width)
    def path(points,fill=ink,width=2):
        d.line([(x*3,y*3) for x,y in points],fill,width*3,joint="curve")
    def oval(x,y,a,b,c,edge=ink,t=2):
        d.ellipse(((x-a)*3,(y-b)*3,(x+a)*3,(y+b)*3),c,edge,t*3)
    def gem(x,y,a,b,c):
        poly([(x-a,y),(x,y-b),(x+a,y),(x,y+b)],c)
        path([(x-a+3,y),(x,y-b+3),(x+2,y-1)],ivory,1)
    def wheel(cx,cy,r):
        pts=[]
        for i in range(40):
            angle=(i-.5)*pi/20
            radius=r*(1 if i%4 in (0,1) else .78)
            pts.append((cx+radius*cos(angle),cy+radius*sin(angle)))
        poly(pts,brass)
        oval(cx,cy,r*.56,r*.56,iron,gold)
        oval(cx,cy,r*.30,r*.30,bronze)
    def leaf(x,y,side):
        poly([(x,y),(x+side*3,y-13),(x+side*24,y-22),(x+side*21,y-5)],green)
        path([(x,y),(x+side*15,y-12)],"#53552a")
    if name.startswith(("ancient","sphere")):
        c = gold if name.startswith("ancient") else mint
        oval(32,32,27,27,iron,ink,3)
        oval(32,32,23,23,bronze if c==gold else "#155d64",c)
        poly([(6,29),(31,37),(58,20),(58,32),(36,47),(8,39)],brass)
        path([(12,23),(19,15),(30,11)],ivory,3)
        oval(34,39,12,12,ink,brass)
        if name.endswith("_full"):
            gem(34,39,10,11,c)
            gem(49,12,8,12,ivory)
        else:
            oval(34,39,6,6,iron,c)
    elif name in ("gear","workshop","terminal","work_gear"):
        wheel(32,32,29)
        if name=="work_gear":
            gem(32,32,11,15,red)
        elif name=="workshop":
            path([(14,52),(47,17)],ink,10)
            path([(14,52),(47,17)],mint,5)
            path([(38,9),(49,18),(55,11)],ivory,4)
        elif name=="terminal":
            gem(32,32,14,23,mint)
    elif name=="shadow_medal":
        poly([(6,6),(27,9),(34,31),(43,6),(58,6),(44,39),(17,39)],red)
        oval(32,39,20,20,brass)
        oval(32,39,15,15,iron)
        gem(32,39,9,13,mint)
    elif name=="copper_bell":
        oval(32,12,8,9,iron,gold)
        oval(32,52,7,8,brass)
        poly([(7,51),(15,38),(17,22),(27,15),(39,15),(47,24),(49,41),(56,51)],brass)
        path([(14,45),(48,45)],bronze,4)
        path([(23,34),(25,23),(32,21)],ivory,4)
    elif name=="travel_gear":
        poly([(6,37),(45,5),(59,23),(17,58)],bronze)
        path([(10,41),(46,11)],brass)
        poly([(15,31),(35,16),(50,34),(30,51)],gold)
        poly([(23,32),(34,23),(42,33),(31,43)],iron)
        path([(43,33),(34,33)],gold,3)
    elif name in ("lock","unlock"):
        oval(32,23,15,18,iron,gold,4)
        if name=="unlock":
            path([(45,20),(49,32)],(0,0,0,0),10)
        poly([(10,26),(54,26),(54,56),(10,56)],mint if name=="unlock" else brass)
        oval(32,38,5,5,ink)
        path([(32,37),(32,48)],ink,4)
    elif name=="search":
        path([(53,55),(30,31)],ink,12)
        path([(53,55),(30,31)],brass,7)
        oval(25,25,22,22,iron,gold,4)
        path([(11,26),(15,17),(23,12)],mint,3)
    elif name=="compare":
        poly([(4,18),(22,4),(22,12),(59,12),(59,23),(22,23),(22,31)],gold)
        poly([(60,45),(42,31),(42,39),(5,39),(5,50),(42,50),(42,58)],mint)
    elif name=="paw":
        for x,y in [(11,28),(24,15),(41,15),(54,28)]:
            oval(x,y,8,11,gold)
        poly([(10,48),(22,32),(31,28),(42,32),(55,49),(48,58),(33,54),(15,58)],brass)
        gem(32,42,7,9,mint)
    elif name in ("plant","tend","gather"):
        path([(32,57),(32,16)],bronze,6)
        leaf(32,36,-1)
        leaf(32,29,1)
        if name=="gather":
            for x,y in [(22,35),(42,35),(32,48)]:
                oval(x,y,10,10,red)
                oval(x-2,y-3,3,3,ivory,None)
        elif name=="tend":
            oval(32,16,11,11,gold)
        else:
            poly([(4,56),(20,45),(40,43),(60,56)],brass)
    elif name in ("heart","brain"):
        if name=="heart":
            poly([(6,25),(11,13),(24,11),(32,20),(41,10),(53,13),(59,26),(54,37),(32,58),(11,38)],red,ink,3)
            path([(13,27),(17,19),(23,18)],ivory,3)
        else:
            for x,y in [(17,32),(46,32),(25,19),(40,19),(23,45),(40,45)]:
                oval(x,y,13,14,"#da8b85")
            path([(32,12),(31,50)],ink)
    elif name in ("mine","chop","toolkit","harvest"):
        path([(13,56),(45,10)],ink,11)
        path([(13,56),(45,10)],brass,5)
        if name=="chop":
            poly([(9,23),(24,4),(55,25),(43,36),(22,36)],"#93c4ba")
            path([(15,21),(26,29),(37,31)],ivory,3)
        elif name=="harvest":
            poly([(6,25),(14,9),(28,5),(45,11),(58,27),(48,33),(36,17),(22,14)],ivory)
        else:
            poly([(9,7),(31,10),(49,22),(58,49),(41,32),(29,22)],"#a1c2b8")
            path([(20,12),(43,23)],ivory)
            if name=="toolkit":wheel(21,39,17)
    elif name in ("kindle","fire","smelt"):
        poly([(29,59),(14,52),(7,33),(17,38),(18,18),(29,25),(35,3),(51,24),(54,44),(46,55)],red)
        poly([(22,48),(31,40),(36,24),(43,44),(36,55),(26,55)],gold,None)
        if name=="smelt":
            poly([(4,34),(60,34),(51,57),(14,57)],iron)
            path([(13,39),(51,39)],brass,4)
            path([(22,48),(42,48)],"#ff7540",3)
    elif name in ("ice","cool"):
        for i in range(6):
            a=i*pi/3
            pt=lambda f,r:(32+cos(a)*f-sin(a)*r,32+sin(a)*f+cos(a)*r)
            path([(32,32),pt(27,0)],ink,7)
            path([(32,32),pt(27,0)],"#88e9ff",4)
            path([pt(20,-7),pt(14,0),pt(20,7)],ivory,3)
        gem(32,32,10,12,aqua)
    elif name in ("water","extinguish","spiritfeed","honey"):
        c=gold if name=="honey" else "#66cde9" if name=="water" else mint
        if name in ("honey","spiritfeed"):
            poly([(21,13),(43,13),(43,21),(54,32),(51,55),(14,55),(10,32),(21,21)],c)
            poly([(18,7),(46,7),(44,17),(20,17)],brass)
            path([(16,35),(19,28),(25,26)],ivory,3)
            gem(33,39,9,12,bronze if name=="honey" else aqua)
        else:
            poly([(32,3),(50,28),(54,40),(47,53),(34,59),(18,55),(10,42),(13,29)],c)
            path([(19,40),(21,32),(27,24)],ivory,3)
            if name=="extinguish":path([(9,53),(53,14)],red,6)
    elif name in ("guard","alert","star","arrow"):
        if name=="guard":
            poly([(6,14),(32,5),(58,14),(50,44),(32,60),(14,44)],brass)
            gem(32,30,14,21,mint)
        elif name=="alert":
            poly([(32,4),(61,55),(3,55)],red)
            path([(32,19),(32,37)],ivory,5)
            oval(32,46,3,3,ivory,None)
        elif name=="star":
            poly([(32,2),(39,23),(62,23),(44,36),(50,59),(32,46),(14,59),(20,36),(2,23),(25,23)],gold)
        else:poly([(3,25),(33,25),(33,11),(61,32),(33,53),(33,39),(3,39)],gold)
    elif name in ("egg","nursery"):
        poly([(32,4),(42,8),(53,27),(53,42),(45,53),(31,57),(16,52),(10,37),(14,21),(23,8)],ivory)
        gem(32,27,9,15,aqua)
        if name=="nursery":
            poly([(2,32),(30,45),(59,31),(49,56),(19,58)],bronze)
            path([(11,43),(29,51),(53,41)],brass,3)
    elif name in ("bed","spa","ration","feeder"):
        if name=="bed":
            for i in range(3):
                oval(20+i*10,26,15,14,ivory)
        elif name=="spa":
            for i in (17,31,45):path([(i,33),(i-5,22),(i+3,11)],mint,4)
        else:
            for i in range(5):
                oval(13+i*9,28-9*(i%2),8,8,green if i%2 else red)
        poly([(3,30),(61,30),(49,53),(15,53)],aqua if name=="spa" else bronze)
        path([(8,35),(56,35)],gold,3)
        if name=="ration":gem(32,43,7,8,gold)
    elif name in ("cargo","haul","supply","storage","book","workpost"):
        if name=="workpost":
            poly([(24,56),(26,9),(35,5),(37,58)],bronze)
            poly([(4,12),(47,10),(60,22),(47,32),(4,34)],brass)
            path([(14,21),(40,19)],ivory)
        else:
            body="#813d24" if name=="cargo" else aqua if name=="book" else "#975429"
            poly([(7,16),(22,7),(53,9),(58,16),(56,52),(10,54)],body)
            poly([(7,16),(58,16),(56,30),(9,32)],brass)
            for x in [16,45]:path([(x,14),(x,51)],ink,4)
            if name=="supply":path([(24,36),(41,36)],ivory,5);path([(32,28),(32,44)],ivory,5)
            else:gem(31,32,8,10,mint if name=="book" else gold)
            if name=="haul":
                for x in (16,48):oval(x,51,8,8,iron,gold)
    elif name=="vein":
        for x,y in [(16,37),(45,37),(31,26)]:gem(x,y,14,23,mint)
    elif name=="apiary":
        for x in [16,48]:oval(x,19,12,14,ivory)
        oval(32,36,19,20,gold)
        for y in (30,41):path([(15,y),(49,y)],ink,5)
    else:
        raise ValueError(name)
    return im.resize((64,64),Image.Resampling.LANCZOS)


icons = """sphere ancient sphere_full ancient_full gear heart brain paw star alert arrow book
terminal bed spa workpost vein workshop feeder storage supply nursery cargo egg honey fire ice
ration toolkit spiritfeed plant harvest gather haul water tend apiary mine chop kindle smelt cool extinguish guard"""
for i, name in enumerate(icons.split()):
    tile(name,icon(name),2+(i%15)*68,714+(i//15)*68)
extras = "work_gear travel_gear shadow_medal copper_bell lock unlock search compare"
for i,name in enumerate(extras.split()):
    tile(name, icon(name),2+i*68,928)

OUT.mkdir(exist_ok=True)
XML.indent(atlas)
XML.ElementTree(atlas).write(OUT/"pc_forge.xml",encoding="utf-8")
# KTEX, RGBA8, 2D, one level. DST reads premultiplied rows bottom first.
pixels = sheet.transpose(Image.Transpose.FLIP_TOP_BOTTOM).convert("RGBa").tobytes()
header = 0xfffc0000 | (1 << 13) | (1 << 9) | (4 << 4)
(OUT/"pc_forge.tex").write_bytes(pack("<4sIHHHI",b"KTEX",header,SIDE,SIDE,SIDE*4,len(pixels))+pixels)
if __name__ == "__main__":
    import sys
    if len(sys.argv)>1:
        sheet.save(sys.argv[1])
