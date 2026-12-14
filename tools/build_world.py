"""Generate original 2D world props, KTEX textures and DST animation bundles."""
from math import sin, cos, pi
from random import Random
from struct import pack
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from PIL import Image, ImageDraw
from build_forge import OUT, icon, ink, bronze, brass, gold, ivory, mint, aqua, red, green, extras

ANIM = OUT.parent / "anim"
ANIM.mkdir(exist_ok=True)
props = dict(pc_dark_terminal="terminal", pc_pal_feeder="feeder", pc_pal_bed="bed",
             pc_shadow_spa="spa", pc_flesh_nursery="nursery", pc_pal_furnace="smelt",
             pc_pal_storage="storage", pc_pal_workpost="workpost", pc_pal_supply_crate="supply",
             pc_pal_workshop="workshop", pc_pal_vein="vein", pc_archive="book")
ground_items = dict(pc_pal_sphere="sphere", pc_ancient_sphere="ancient", pc_sphere_bag="cargo",
                    pc_pal_ration="ration", pc_pal_toolkit="toolkit", pc_pal_spiritfeed="spiritfeed")
spheres = {"sphere", "ancient"}
iron, wood, ash, purple = "#32303a", "#65331f", "#84735f", "#814859"


def paint(key, state):
    rng=Random(key)
    im=Image.new("RGBA",(256,256))
    d=ImageDraw.Draw(im)
    opened,lit=state=="open",state=="working"
    def line(points,fill=ink,w=4):
        d.line(points,fill,w,joint="curve")
    def poly(points,fill,edge=ink,w=5):
        d.polygon(points,fill)
        line(points+[points[0]],edge,w)
    def ell(x,y,w,h,fill,edge=ink,b=4):
        d.ellipse((x-w,y-h,x+w,y+h),fill,edge,b)
    def badge(x,y,k,size=48):
        pic=icon(k).resize((size,size),Image.Resampling.LANCZOS)
        im.alpha_composite(pic,(x-size//2,y-size//2))
    def beam(x,y,X,Y,w=18,col=wood):
        line([(x,y),(X,Y)],ink,w+7)
        line([(x,y),(X,Y)],col,w)
        line([(x-3,y-2),(X-3,Y-2)],brass,2)
        for a,b in [(x,y),(X,Y)]:ell(a,b,5,5,brass,ink,2)
    def plank(x,y,w,h,col):
        poly([(x,y+2),(x+w,y),(x+w-2,y+h-2),(x+2,y+h)],col)
        line([(x+4,y+5),(x+w-5,y+3)],brass,2)
        for _ in range(w//23):
            u=x+rng.randint(6,w-17)
            v=y+rng.randint(7,h-4)
            line([(u,v),(u+10,v-1)],"#412822",1)
    if key in extras.split() or key in ground_items.values():
        badge(128,128,key+"_full" if state=="filled" else key,229)
        return im
    ell(128,220,92,17,(16,6,4,125),None)
    if key=="terminal":
        beam(51,218,64,115)
        beam(205,218,193,115)
        beam(58,180,198,180,24)
        poly([(38,91),(195,87),(229,161),(24,154)],wood)
        poly([(51,98),(182,92),(210,146),(36,144)],"#e9bc77")
        line([(64,133),(75,106),(96,121),(153,103),(161,131),(187,124)],bronze)
        for x in (52,201):
            beam(x,75,x,154,9,iron)
            badge(x,62,"fire",41)
        badge(129,71,"terminal",96)
        badge(128,178,"paw",50)
    elif key in ("feeder","bed","spa"):
        if key=="bed":
            for x in (51,201):beam(x,90,x,184)
            poly([(20,112),(111,44),(143,44),(235,112),(205,123),(131,78),(49,125)],wood)
            badge(128,60,"paw",46)
            ell(128,168,100,53,bronze)
            ell(128,161,85,32,"#f1c271")
            for x in range(53,211,7):
                y=rng.randint(174,209)
                line([(x,y),(x-13,y-18)],"#ffdb80",3)
            ell(85,139,40,24,ivory)
            line([(60,150),(74,137),(99,133)],brass,3)
        elif key=="spa":
            for x in (63,125,182):
                line([(x,133),(x-7,108),(x+6,85),(x,64)],(181,255,227,158),6)
            ell(128,170,107,54,iron)
            ell(128,156,96,45,aqua)
            for i in range(12):
                a=i*pi/6
                x,y=int(128+92*cos(a)),int(163+44*sin(a))
                ell(x,y,26,18,ash)
                line([(x-12,y-6),(x+6,y-10)],"#cfba90",3)
            for x,y in [(99,155),(141,172),(158,141)]:ell(x,y,15,4,None,mint,2)
        else:
            for x in (65,191):beam(x,219,x,174)
            poly([(21,138),(236,142),(206,201),(45,204)],wood)
            ell(128,140,107,23,iron)
            for i in range(19):
                x=rng.randrange(48,206)
                ell(x,132+rng.randrange(-19,15),13,11,rng.choice([red,gold,green]),ink,3)
            beam(30,152,225,157,12)
            for x in (59,183):beam(x,156,x+3,198,10,brass)
            badge(119,175,"paw")
    elif key in ("smelt","workshop"):
        if key=="smelt":
            poly([(30,206),(42,117),(88,68),(83,21),(170,20),(171,74),(213,114),(229,209)],iron)
            for y in (25,70):beam(78,y,182,y,14,bronze)
            ell(128,166,68,60,bronze)
            ell(128,171,54,48,ink)
            badge(128,164,"fire",95 if lit or opened else 62)
            for x in range(75,194,23):line([(x,184),(x,213)],brass,6)
            beam(40,210,216,210)
            for x in (57,197):badge(x,135,"gear",34)
        else:
            beam(66,93,65,173,28,iron)
            poly([(27,34),(109,33),(80,93),(53,93)],brass)
            ell(68,33,43,10,iron)
            plank(36,128,173,91,wood)
            for x in [55,188]:beam(x,132,x,212,13,brass)
            badge(156,98,"gear",109)
            badge(204,141,"gear",63)
            ell(118,173,41,34,iron)
            line([(92,173),(144,173)],mint if lit else bronze,10)
            badge(118,212,"ration",45)
    elif key=="nursery":
        for x in (61,195):
            k=1 if x==61 else -1
            poly([(x,185),(x-k*26,137),(x-k*19,71),(x+k*10,51),(x,117),(x+k*18,170)],purple)
        ell(128,190,103,34,wood)
        badge(128,102 if not opened else 90,"egg",155)
        for i in range(5):
            line([(33+i*6,159+i*11),(111,204+i*4),(218-i*4,159+i*10)],ink,15)
            line([(33+i*6,159+i*11),(111,204+i*4),(218-i*4,159+i*10)],bronze,8)
        badge(123,191,"heart",54)
    elif key=="vein":
        for x,y,w,h in [(69,171,46,39),(143,147,62,50),(191,182,39,32),(108,199,52,29)]:
            poly([(x-w,y+h//2),(x-w//2,y-h),(x+13,y-h+2),(x+w,y+6),(x+4,y+h)],ash)
        if state!="spent":badge(128,123,"vein",169)
    elif key=="workpost":
        beam(121,36,134,224,22)
        for y,k in [(55,1),(123,-1)]:
            poly([(123-87*k,y),(127+71*k,y-5),(127+101*k,y+27),
                  (128+73*k,y+55),(126-87*k,y+60)],wood)
            badge(122,y+25,"workshop" if k==1 else "plant",56)
        for dx in [-31,31]:ell(131+dx,216,22,10,ash)
    elif key=="book":
        plank(47,45,164,176,iron)
        for x in (47,209):beam(x,44,x,220,13,bronze)
        beam(35,40,219,40,15,brass)
        for y in (85,140,195):
            for x in (81,128,175):badge(x,y,"ancient_full" if opened else "sphere",46)
            beam(56,y+22,201,y+22,8,wood)
        badge(128,39,"book",62)
    else:
        for y in (126,157,188):plank(35,y,186,33,wood if key=="storage" else iron)
        plank(27,55 if opened else 91,202,71 if opened else 38,bronze)
        if opened:ell(128,126,92,16,ink)
        for x in (59,195):beam(x,127,x,216,11,brass)
        badge(128,172,key,70)
        if key=="supply":
            for x in (80,164):badge(x,79 if opened else 83,"ration",53)
        else:
            for x in (88,161):plank(x-19,144,38,21,ivory)
    return im


def ident(s):
    result=0
    for c in s.lower().encode():
        result=(result*65599+c)&0xffffffff
    return result


def string(s):
    return pack("<I",len(s))+s.encode()


def table(names):
    return pack("<I",len(names))+b"".join(pack("<I",ident(k))+string(k) for k in names)


def bundle(name, key, item=False):
    # One symbol with a frame for each state; coordinates are relative to the ground pivot.
    states=["idle"] if item else ["closed","open","working","spent"]
    if key in spheres: states.append("filled")
    side=256 if len(states)==1 else 512
    sheet=Image.new("RGBA",(side,side))
    frames,verts=bytearray(),bytearray()
    for i,state in enumerate(states):
        x,y=(i%2)*256,(i//2)*256
        sheet.paste(paint(key,state),(x,y))
        frames+=pack("<IIffffII",i,1,0,0,256,256,i*6,6)
        for u,v in [(0,0),(1,0),(0,1),(1,0),(1,1),(0,1)]:
            verts+=pack("<6f",u*256-128,v*256-128,0,(x+u*256)/side,1-(y+v*256)/side,0)
    symbol="body"
    build=(pack("<4sIII",b"BILD",6,1,len(states))+string(name)+pack("<I",1)+string("atlas-0.tex")+
           pack("<II",ident(symbol),len(states))+frames+pack("<I",6*len(states))+verts+table([symbol]))
    anims={s:i for i,s in enumerate(states)}
    if not item: anims["idle"]=0
    count=sum(6 if s in ("working","idle") and not item else 1 for s in anims)
    anim=bytearray(pack("<4sIIIII",b"ANIM",4,count,count,0,len(anims)))
    width=46 if item else 231
    base_y=-.38*width if item else -.36*width
    for state,i in anims.items():
        n=6 if state in ("working","idle") and not item else 1
        anim+=string(state)+pack("<BIfI",255,ident(name),6,n)
        for frame in range(n):
            a=width/256
            stretch=1+(.025 if state=="working" else .008)*sin(2*pi*frame/n)
            anim+=pack("<4fII",0,base_y,width,width,0,1)
            anim+=pack("<III7f",ident(symbol),i,ident(symbol),a,0,0,a*stretch,0,base_y*stretch,0)
    anim+=table([name,symbol])
    tex=(pack("<4sIHHHI",b"KTEX",0xfffc2240,side,side,side*4,side*side*4)
         +sheet.transpose(Image.Transpose.FLIP_TOP_BOTTOM).convert("RGBa").tobytes())
    with ZipFile(ANIM/(name+".zip"),"w") as archive:
        for filename,data in (("anim.bin",anim),("build.bin",build),("atlas-0.tex",tex)):
            archive.writestr(ZipInfo(filename),data,compress_type=ZIP_DEFLATED)


if __name__=="__main__":
    import sys
    preview=Image.new("RGB",(1024,1536),"#625842")
    for i,(name,key) in enumerate(props.items()):
        bundle(name,key)
        preview.paste(paint(key,"closed"),(i%4*256,i//4*256),paint(key,"closed"))
    for i,key in enumerate(extras.split()[:4]):
        bundle("pc_"+key,key,True)
        preview.paste(paint(key,"idle"),(i*256,768),paint(key,"idle"))
    i=0
    for name,key in ground_items.items():
        bundle(name,key,True)
        for state in (("idle","filled") if key in spheres else ("idle",)):
            art=paint(key,state)
            preview.paste(art, (i%4*256,1024+i//4*256), art)
            i+=1
    if len(sys.argv)>1: preview.save(sys.argv[1])
