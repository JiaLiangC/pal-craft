"""Compile Pal-Craft paintings to build-only outfits for native DST actors.

The installed game supplies the animation bank. Only the slot address, hold
range, registration and canvas size are needed. Pixels, mesh, atlas and UVs are
new. This compiler never exports a game texture, an ANIM, or any world logic.
"""
import argparse
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
import math
from pathlib import Path
from struct import pack
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw, ImageFont, ImageOps
from build_world import ident, string, symbols
from coat_art import master
from native_catalog import (ARCHIVES, NATIVE_OVERRIDE, HIDDEN, artwork, bank_tracks,
                            costumes, export_catalog, routed, skin_name, sockets, species, view)
from native_paint import Painter
from vanilla_skin import Build, ROOT, archive_bytes, composite, encode_ktex, load_build

ATLAS = "atlas-0.tex"
QUAD = ((0,0),(1,0),(0,1),(1,0),(1,1),(0,1))
TEXELS = dict(leif=1024,rocky=1024,pigman=1024,bunnyman=1024,otter=1024,
              lightninggoat=1024,rook=1024,catcoon=1024,shadow_monkey=1024)


def arrange(images,width):
    """Pack in 4-pixel BC3 cells; a block never straddles two paintings."""
    keys = sorted(images, key=lambda k: (-images[k].height, -images[k].width, k))
    for i in range(25):
        scale = .92**i
        shelves, boxes = [], {}
        for k in keys:
            w, h = (max(5,round(v*scale)) for v in images[k].size)
            a,b = (w+7)&~3, (h+7)&~3
            shelf = next((s for s in shelves if b <= s[1] and s[2]+a <= width),None)
            if shelf is None:
                y = sum(s[1] for s in shelves)
                if y+b>width or a>width: break
                shelf = [y,b,0]
                shelves.append(shelf)
            boxes[k] = (shelf[2]+2,shelf[0]+2,w,h)
            shelf[2] += a
        else:
            height = max(64,1<<(sum(s[1] for s in shelves)-1).bit_length())
            sheet = Image.new("RGBA",(width,height))
            for k,(x,y,w,h) in boxes.items():
                sheet.paste(images[k].resize((w,h),Image.Resampling.LANCZOS),(x,y))
            return sheet, boxes
    raise ValueError("Outfit does not fit its texture allocation")


def paint(key, source):
    artist = Painter(key,source)
    bind, images = {}, {}
    for symbol,frames in sockets(key).frames.items():
        entries = bind[symbol] = []
        for index, hold, x, y, w, h, *_ in frames:
            if not (w>0 and h>0): continue
            size = tuple(max(12,round(axis*min(1.5,302/max(w,h)))) for axis in (w,h))
            im = artist.draw(symbol,index,size)
            if im is None: continue  # intentionally absent, e.g. a wild-only attachment
            box = im.getchannel("A").getbbox()
            if not box: raise ValueError(f"Empty paint: {source}/{symbol}/{index}")
            xscale,yscale = w/im.width, h/im.height
            left,top,right,bottom=box
            x += ((left+right)-im.width)*xscale/2
            y += ((top+bottom)-im.height)*yscale/2
            w,h = (right-left)*xscale,(bottom-top)*yscale
            im = im.crop(box)
            token = (sha256(im.tobytes()).digest(),im.size)
            images.setdefault(token,im)
            entries.append((index,hold,x,y,w,h,token))
        if not entries: del bind[symbol]
    return bind, images


def layout(key,name,source):
    bind, images = paint(key,source)
    sheet, boxes = arrange(images,TEXELS.get(key,512))
    count = sum(len(rows) for rows in bind.values())
    keys = sorted(bind,key=ident)
    data = bytearray(pack("<4sIII",b"BILD",6,len(keys),count)+string(name)+pack("<I",1)+string(ATLAS))
    vertices=bytearray()
    for symbol in keys:
        data += pack("<II",ident(symbol),len(bind[symbol]))
        for index,hold,cx,cy,w,h,token in bind[symbol]:
            data += pack("<II4fII",index,hold,cx,cy,w,h,len(vertices)//24,len(QUAD))
            x,y,px,py=boxes[token]
            for u,v in QUAD:
                vertices += pack("<6f",cx+(u-.5)*w,cy+(v-.5)*h,0,
                                 (x+u*px)/sheet.width,1-(y+v*py)/sheet.height,0)
    data += pack("<I",len(vertices)//24)+vertices+symbols(keys)
    return bytes(data),sheet


def pose(key,action,facing=1,progress=.0):
    clip = routed(key).get(action)
    if not clip: return
    hidden = {ident(k) for k in HIDDEN.get(key,())}
    _,frames = view(bank_tracks(key)[0],clip["name"],facing)
    bounds,rows=frames[min(len(frames)-1,math.floor(progress*len(frames)))]
    return bounds,[row for row in rows if row[2] not in hidden]


def render(key,b,tex,action="idle",facing=1,progress=0):
    info = pose(key,action,facing,progress)
    if not info: return None,None
    bounds,rows=info
    w,h = map(round,bounds[2:4])
    # Keep the coordinate origin in the frame for hovering animals.
    size = (int(w+400),int(h+2*abs(bounds[1])+280))
    canvas = composite(b,tex,info,size=size,scale=1)
    box=canvas.getchannel('A').getbbox()
    if not box: return None,None
    centre=size[0]/2-bounds[0]
    floor=size[1]-18-max(0,bounds[1]+bounds[3]/2)
    return canvas.crop(box),dict(height=box[3]-box[1],width=box[2]-box[0],
                                 center=(box[0]+box[2])*.5-centre,bottom=box[3]-floor)


def bake(key):
    built={}
    metrics = None
    with TemporaryDirectory() as directory:
        for name,source in costumes(key):
            data, atlas = layout(key,name,source)
            if not metrics:
                _, metrics = render(key,Build(data),[atlas])
            binary = archive_bytes([("build.bin",data),(ATLAS,encode_ktex(atlas))])
            tmp = Path(directory)/(name+".zip")
            tmp.write_bytes(binary)
            built[tmp]=len(binary)
        for path in built:
            dest = ROOT/"anim"/path.name
            if not dest.exists() or dest.read_bytes()!=path.read_bytes():
                dest.write_bytes(path.read_bytes())
    print(f"{key}: {len(built)} original outfits, {sum(built.values())} bytes",flush=True)
    return key,metrics


def preview(keys, out, from_atlas=False, forms=False):
    cols = [(a,f,t) for a,f,t in (("idle",1,0),("walk",1,.35),("walk",8,.7),
              ("run",2,.1),("attack",1,.42),("hit",1,.33),("sleep_loop",1,.25))]
    w,h=176,157
    rows = [(key,name,src) for key in keys for name,src in costumes(key)
            if forms or name==skin_name(key)]
    sheet = Image.new("RGB",((len(cols)+1)*w,len(rows)*h),"#bfb19a")
    d=ImageDraw.Draw(sheet)
    for i,(key,name,src) in enumerate(rows):
        if from_atlas:
            build,tex=load_build(ROOT/"anim"/(name+".zip"))
        else:
            data,atlas=layout(key,name,src)
            build,tex=Build(data),[atlas]
        pics=[master(src)]+[render(key,build,tex,*col)[0] for col in cols]
        for j,pic in enumerate(pics):
            if pic is None: continue
            pic=ImageOps.contain(pic,(w-18,h-24),Image.Resampling.LANCZOS)
            x,y=j*w+(w-pic.width)//2,(i+1)*h-19-pic.height
            sheet.paste(pic,(x,y),pic)
            d.text((j*w+4,(i+1)*h-15),src if not j else str(cols[j-1][:2]),fill="#443123")
        d.line((0,i*h,sheet.width,i*h),fill="#e7dbc1")
    out.parent.mkdir(parents=True,exist_ok=True)
    sheet.save(out,quality=90)
    print("Preview:",out,flush=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only",nargs="+",choices=sorted(species().keys()-NATIVE_OVERRIDE))
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--preview-only",action="store_true")
    parser.add_argument("--forms",action="store_true")
    parser.add_argument("--jobs",type=int,default=3,choices=range(1,7))
    args=parser.parse_args()
    keys=args.only or sorted(species().keys()-NATIVE_OVERRIDE)
    if not args.preview_only:
        with ProcessPoolExecutor(max_workers=args.jobs) as pool:
            metrics=dict(pool.map(bake,keys))
        if not args.only:
            export_catalog(metrics)
    if args.preview:
        preview(keys,args.preview,not args.preview_only,args.forms)


if __name__=="__main__": main()
