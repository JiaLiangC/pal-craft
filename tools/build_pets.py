"""Build independent BILD/ANIM files from the original companion drawings."""
from math import sin, pi
from pathlib import Path
from struct import pack
import re
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo
from PIL import Image, ImageDraw, ImageFont
from pet_art import KINDS, render

ROOT = Path(__file__).resolve().parents[1]
POSES = ("open", "blink", "sleep", "effort")
MOTIONS = dict(idle=32, walk=12, run=8, work=12, atk=10, hit=5, death=12,
               frozen=1, frozen_loop_pst=5, sleep_pre=8, sleep_loop=24, sleep_pst=8)
# Keep the 256px artwork's padding outside the visible body. UI portraits fit
# their own bounding boxes, so these world sizes do not change UI geometry.
WIDTH = dict(beefalo=655, pigman=397, rabbit=187, bunnyman=432, crow=194, grassgekko=296,
             butterfly=128, bee=150, mole=231, rocky=572, rook=740, leif=542, tallbird=746,
             penguin=285, otter=310, spider_warrior=278, lavae=300, lightninggoat=534, catcoon=222,
             hound=387, firehound=387, icehound=387, frostfirehound=387)
JOBS = {k: re.findall(r"(\w+) = \d", v) for k,v in re.findall(
    r"    (\w+) = \{ name = [^{}]*?family = .*?skills = \{ ([^}]+)",
    (ROOT/"scripts/palcraft/species.lua").read_text(), re.S)}
CARGO = ("timber", "bundle", "load")

def ident(s):
    n = 0
    for b in s.lower().encode():
        n = (n * 65599 + b) & 0xffffffff
    return n

def string(s):
    return pack("<I", len(s)) + s.encode()

def symbols(*names):
    return pack("<I", len(names)) + b"".join(pack("<I", ident(s)) + string(s) for s in names)

def motion(action, i, n):
    t = i / n
    bob = sin(2*pi*t)
    ease = min(1, i/max(1, n-1))
    pose, tilt, lift, sy, dx = "open", 0, 0, 1, 0
    if action == "idle":
        pose = "blink" if i in (24,25) else "open"
        sy, tilt = 1+.021*bob, .013*bob
    elif action in ("walk","run"):
        lift = abs(bob)*(.12 if action == "run" else .065)
        sy, tilt = .97 + .055*abs(bob), .085*bob
    elif action in ("work","atk"):
        pose = "effort" if .12 < t < .8 else "open"
        push = sin(pi*t)**3
        dx, tilt, sy = push*(.19 if action == "atk" else .08), .15*push, 1-.12*push
    elif action == "hit":
        pose, dx, sy = "blink", -.12*sin(pi*t), 1-.16*sin(pi*t)
    elif action == "death":
        pose, sy, tilt = "sleep", 1-.56*ease, -.22*ease
    elif action.startswith("sleep"):
        depth = ease if action == "sleep_pre" else 1-ease if action == "sleep_pst" else 1
        pose = "sleep" if depth > .2 else "open"
        sy = 1-.26*depth+.018*bob
    elif action.startswith("frozen"):
        pose = "effort"
    return pose, tilt, lift, sy, dx

def bundle(key, name, short=False):
    roles = [role for role in JOBS[key] if role not in ("guard", "haul")]
    extra = list(CARGO) + [role + phase for role in roles for phase in ("_up", "_down")]
    motions = dict(MOTIONS)
    for role in roles:
        motions["work_"+role] = 14
    for cargo in CARGO:
        for mode in ("idle", "walk", "run", "work"):
            motions[mode+"_"+cargo] = MOTIONS[mode]
    tex = Image.new("RGBA", (2048, 1024))
    frames, verts, sequence = bytearray(), bytearray(), {}
    for view in ("front","side","back"):
        for pose in list(POSES if view != "back" else ("open",)) + extra:
            i = len(sequence)
            sequence[view, pose] = i
            assert i < 32
            x, y = i%8*256, i//8*256
            face = "effort" if pose in extra else pose
            tex.paste(render(key, view, face, action=pose if pose in extra else None,
                             **({"tail":False} if short else {})), (x,y))
            frames += pack("<IIffffII", i,1,0,0,256,256,i*6,6)
            for u,v in [(0,0),(1,0),(0,1),(1,0),(1,1),(0,1)]:
                verts += pack("<6f",u*256-128,v*256-128,0,(x+u*256)/2048,1-(y+v*256)/1024,0)
    sym = ident("body")
    bild = (pack("<4sIII",b"BILD",6,1,len(sequence)) + string(name) + pack("<I",1) +
            string("atlas-0.tex") + pack("<II",sym,len(sequence)) + frames +
            pack("<I",len(verts)//24) + verts + symbols("body"))
    count = sum(motions.values())*4
    anim = bytearray(pack("<4sIIIII", b"ANIM",4,count,count,0,4*len(motions)))
    size = WIDTH[key]
    for action, n in motions.items():
        mode, _, variant = action.partition("_") if action not in MOTIONS else (action, "", "")
        for mask, view, direction in [(1,"side",1),(2,"back",1),(4,"side",-1),(8,"front",1)]:
            anim += string(action) + pack("<BIfI",mask,ident(name),12,n)
            for i in range(n):
                pose, tilt, lift, sy, dx = motion(mode,i,n)
                if variant in CARGO:
                    pose = variant
                    sy *= .94
                    lift *= .65
                    if view == "side":
                        tilt += .1
                elif variant:
                    pose = variant + ("_down" if .32 < i/n < .77 else "_up")
                elif view == "back":
                    pose = "open"
                if key in ("bee","butterfly") and action not in ("death","sleep_loop"):
                    lift += .18+.035*sin(2*pi*i/n)
                k = sequence[view,pose]
                a = size/256
                x = size*dx*direction if view == "side" else 0
                y = -size*(104/256*sy+lift)
                anim += pack("<4fII",x,y,size,size*sy,0,1)
                anim += pack("<III7f",sym,k,sym,a*direction,a*tilt,-a*tilt*direction,a*sy,x,y,0)
    anim += symbols(name,"body")
    pixels = tex.transpose(Image.Transpose.FLIP_TOP_BOTTOM).convert("RGBa").tobytes()
    header = pack("<4sIHHHI",b"KTEX",0xfffc2240,2048,1024,8192,len(pixels))
    with ZipFile(ROOT/"anim"/(name+".zip"),"w") as archive:
        for file, data in (("anim.bin",anim),("build.bin",bild),("atlas-0.tex",header+pixels)):
            archive.writestr(ZipInfo(file),data,compress_type=ZIP_DEFLATED)

def gallery(folder):
    names = dict(re.findall(r'    (\w+) = \{ name = "([^"]+)", family', (ROOT/"scripts/palcraft/species.lua").read_text()))
    front, views = folder/"01-透明原画", folder/"02-朝向与表情"
    for directory in (front, views):
        directory.mkdir(parents=True,exist_ok=True)
    sheet = Image.new("RGB",(1800,1600),"#ede8da")
    d = ImageDraw.Draw(sheet)
    font = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
    d.text((62,32),"暗影工坊   /   伙伴图鉴",font=ImageFont.truetype(font,57),fill="#342735")
    d.text((1720,74),"PAL-CRAFT    •    23 COMPANIONS",font=ImageFont.truetype(font,30),anchor="rm",fill="#8c5536")
    d.line((62,134,1738,134),fill="#b99b72",width=3)
    for i,key in enumerate(KINDS):
        name = names[key]
        stem = f"{i+1:02d}-{name}-{key}.png"
        art = render(key,size=768)
        art.save(front/stem)
        tile = art.resize((252,252),Image.Resampling.LANCZOS)
        x,y = 182+(i%6)*287,185+(i//6)*348
        d.ellipse((x-76,y+209,x+76,y+239),fill="#d8cbb7")
        sheet.paste(tile,(x-126,y),tile)
        d.text((x,y+269),name,font=ImageFont.truetype(font,30),anchor="mm",fill="#3b2a36")
        strip = Image.new("RGBA",(6*384,384))
        for j,(view,pose) in enumerate([("front","open"),("side","open"),("back","open"),
                                       ("front","blink"),("front","sleep"),("side","effort")]):
            strip.paste(render(key,view,pose,384),(384*j,0))
        strip.save(views/stem)
    render("grassgekko",size=768,tail=False).save(front/"草蜥蜴-断尾.png")
    sheet.save(folder/"00-伙伴图鉴.png")

if __name__ == "__main__":
    if len(sys.argv)>1:
        gallery(Path(sys.argv[1]))
    for key in KINDS:
        bundle(key,"pc_buddy_"+key)
    bundle("grassgekko","pc_buddy_grassgekko_short",True)
