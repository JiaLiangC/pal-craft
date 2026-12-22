"""Print the project's master illustrations on native animation sockets.

A socket is a *texture* in local coordinates. No animation is baked here.
All drawing coordinates below refer to percentages of the local print.
"""
from functools import lru_cache
from io import BytesIO
from zipfile import ZipFile
import math
from PIL import Image, ImageChops, ImageDraw, ImageOps, ImageColor, ImageFilter
from vanilla_skin import ROOT, Build, archive_bytes, validate, validate_ktex, encode_ktex

INK = "#231811"
EDGE = "#432d22"
IVORY = "#f5e3ba"
GOLD = "#d5a44b"
JADE = "#28645c"
CLEAR = (0,0,0,0)


@lru_cache(maxsize=12)
def master(name):
    with Image.open(ROOT/"art_raw/pets"/(name.removesuffix(".png")+".png")) as source:
        p = source.convert("RGBA")
        return p.crop(p.getchannel("A").getbbox())


def fragment(im, region, size, *, mirror=False):
    x0,y0,x1,y1 = region
    pic = im.crop((round(x0*im.width/100),round(y0*im.height/100),
                   round(x1*im.width/100),round(y1*im.height/100)))
    if mirror:
        pic = ImageOps.mirror(pic)
    return pic.resize(size,Image.Resampling.LANCZOS)


def mix(a,b,t):
    rgb = [ImageColor.getrgb(c) if isinstance(c,str) else c for c in (a,b)]
    return tuple(round(x+(y-x)*t) for x,y in zip(*rgb))


def outline(im, pixels=2, ink=INK):
    n = max(1, round(pixels))
    edge = im.getchannel("A").filter(ImageFilter.MaxFilter(n*2+1))
    sheet = Image.new("RGBA",im.size,ink)
    sheet.putalpha(edge)
    return Image.alpha_composite(sheet,im)


class Canvas:
    """Supersampled hand-authored contours, gradients and illustration inlays."""
    def __init__(self,size,detail=None):
        self.size = size
        n = detail or (3 if max(size)<154 else 2)
        self.w,self.h = size[0]*n,size[1]*n
        self.image = Image.new("RGBA",(self.w,self.h))
        self.draw = ImageDraw.Draw(self.image)

    def xy(self,x,y):
        return round(x*self.w/100), round(y*self.h/100)

    def box(self,b):
        return (*self.xy(*b[:2]),*self.xy(*b[2:]))

    def width(self,w):
        return max(1,round(min(self.w,self.h)*w/100))

    def path(self,p):
        return [self.xy(x,y) for x,y in p]

    def line(self,p,c=INK,w=1.6):
        self.draw.line(self.path(p),fill=c,width=self.width(w),joint="curve")

    def poly(self,p,c,edge=INK,w=1.4):
        self.draw.polygon(self.path(p),fill=c)
        if edge: self.line([*p,p[0]],edge,w)

    def oval(self,b,c,edge=INK,w=1.4):
        self.draw.ellipse(self.box(b),fill=c,outline=edge,width=self.width(w))

    def arc(self,b,start,end,c=INK,w=1.4):
        self.draw.arc(self.box(b),start,end,fill=c,width=self.width(w))

    def inlay(self,im,region,b=(0,0,100,100),cut=None,mirror=False):
        x,y,r,d = self.box(b)
        pic = fragment(im,region,(r-x,d-y),mirror=mirror)
        if cut:
            mask=Image.new("L",pic.size)
            ImageDraw.Draw(mask).polygon([(u-x,v-y) for u,v in self.path(cut)],255)
            pic.putalpha(ImageChops.multiply(mask,pic.getchannel("A")))
        self.image.alpha_composite(pic,(x,y))

    def printed(self,im,region,contour,base=EDGE,edge=INK,w=1.5,mirror=False):
        self.poly(contour,base,None)
        self.inlay(im,region,cut=contour,mirror=mirror)
        if edge: self.line([*contour,contour[0]],edge,w)

    def vignette(self,contour,top,bottom,edge=INK,w=1.4):
        mask=Image.new("L",self.image.size)
        ImageDraw.Draw(mask).polygon(self.path(contour),255)
        gradient=Image.new("RGB",(1,64))
        gradient.putdata([mix(top,bottom,(y/63)**1.4) for y in range(64)])
        self.image.paste(gradient.resize(self.image.size),mask=mask)
        if edge: self.line([*contour,contour[0]],edge,w)

    def finish(self,flip=False):
        pic=self.image.resize(self.size, Image.Resampling.LANCZOS)
        return ImageOps.mirror(pic) if flip else pic


def print_override(template, name, painter):
    """Blank the existing project skin, retain its registered UV geometry.

    The layout is shared across colourways. Some view indices share faces
    on the same atlas; the printer never writes a shared face twice.
    """
    with ZipFile(ROOT/"anim"/(template+".zip")) as src:
        build = Build(src.read("build.bin"))
        textures = []
        for atlas in build.atlases:
            width,height,_ = validate_ktex(src.read(atlas),atlas)[0]
            textures.append(Image.new("RGBA",(width,height)))
    done = set()
    for key,frames in build.frames.items():
        for f in frames:
            quads = list(build.quads(f,textures))
            if all((a,uv) in done for a,xy,uv in quads): continue
            size = (round(f[4]),round(f[5]))
            sprite = painter(key, f[0], size)
            if sprite.size!=size or not sprite.getbbox():
                raise ValueError(f"Unpainted original socket {key}:{f[0]} in {name}")
            ox,oy = f[2]-f[4]*.5, f[3]-f[5]*.5
            for atlas,xy,uv in quads:
                if (atlas,uv) in done: continue
                done.add((atlas,uv))
                tile=sprite.crop(tuple(round(n-base) for n,base in zip(xy,(ox,oy,ox,oy))))
                dims=(uv[2]-uv[0],uv[3]-uv[1])
                if tile.size!=dims: tile=tile.resize(dims,Image.Resampling.LANCZOS)
                textures[atlas].paste(tile,uv[:2])
    encoded=archive_bytes([("build.bin",build.renamed(name)),
        *((a,encode_ktex(pic)) for a,pic in zip(build.atlases,textures))])
    validate(encoded,name,build)
    return encoded
