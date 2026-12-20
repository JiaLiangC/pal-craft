"""Woodcut oxen and goats. Local art cuts, directional staging and planted hooves."""
from dataclasses import dataclass
from math import cos, pi, radians, sin
from random import Random

from PIL import Image, ImageDraw, ImageEnhance, ImageOps

from .core import canvas, compose, cut, erase, ink, joint, pulse, smooth, transform
from .deform import Ribbon
from .dynamics import gait, ring
from .mechanics import Path


def facings(species):
    return 6


def _poly(image, *coords):
    return cut(image, list(zip(coords[::2], coords[1::2])))


def _paste(dst, part, anchor, target, sx=1, sy=1):
    left, top, right, bottom = part.getbbox()
    patch = part.crop((left, top, right, bottom))
    size = (round(patch.width*sx), round(patch.height*sy))
    if size != patch.size:
        patch = patch.resize(size, Image.Resampling.LANCZOS)
    dst.alpha_composite(patch, (round(target[0]-(anchor[0]-left)*sx),
                               round(target[1]-(anchor[1]-top)*sy)))


def _shade(part, factor):
    return ImageEnhance.Brightness(part).enhance(factor)


def _eyelids(r, eyes, radius, glow=None):
    lids = canvas()
    d = ImageDraw.Draw(lids)
    brow = canvas()
    ridge = ImageDraw.Draw(brow)
    for x,y in eyes:
        side = 1 if x < 150 else -1
        d.ellipse((x-radius,y-radius,x+radius,y+radius),fill="#56443b")
        d.arc((x-radius,y-radius,x+radius,y+2),15,165,fill="#34241f",width=2)
        d.arc((x-radius,y-6,x+radius,y+5),0,180,fill="#160f0e",width=3)
        d.line((x+side*3,y-4,x+side*10,y-7),fill="#90745f",width=1)
        ridge.arc((x-radius-1,y-radius-2,x+radius+2,y+radius+1),
                  196,319,fill="#291f1d",width=3)
    if glow is not None:
        r.part("gaze",glow,eyes[0],"head",18)
    else:
        r.part("brow",brow,eyes[0],"head",18)
    r.part("eyelids",lids,eyes[0],"head",19,visible=False)


def _glow(head, eyes, radius):
    # Lift the soft, pupil-less eyes out of the painted mask; keep their
    # original highlights instead of drawing human pupils over the woodcut.
    out = canvas()
    pixels = head.load()
    for a,b in eyes:
        x,y = round(a),round(b)
        limits = range(-radius-3,radius+4)
        for j in limits:
            for i in limits:
                p = pixels[x+i,y+j]
                if i*i+j*j<=(radius+3)**2 and p[1]>112 and p[2]>100:
                    out.putpixel((x+i,y+j),p)
                    pixels[x+i,y+j] = (87,70,62,p[3])
    return out


def _ear(r, base, palette, bull):
    dark, shade, mid, light = palette
    ear = Image.new("RGBA",(77,42))
    d = ImageDraw.Draw(ear)
    outline = [(2,22),(20,10),(44,7),(62,12),(74,9),(62,28),
               (50,32),(54,27),(36,34),(15,29)]
    d.polygon(outline,fill=mid,outline=dark,width=3)
    d.polygon([(8,22),(28,14),(59,16),(42,25),(20,26)],fill=shade)
    d.line([(20,17),(31,15),(58,16)],fill=light,width=2)
    d.line([(47,27),(58,23),(69,15)],fill=dark,width=2)
    for k in range(4):
        d.line([(15+k*4,20),(21+k*4,24)],fill=dark)
    if not bull:
        ear = ear.resize((48,26),Image.Resampling.LANCZOS)
    r.part("ear",ear,base,"head",5 if r.view=="back" else 14,
           x=base[0]-4,y=base[1]-ear.height//2)


def _spine(r, image, fore, hind):
    # The shoulder and pelvis are rigid; only the span between them flexes.
    x0,y0,x1,y1 = image.getbbox()
    ribbon = Ribbon(r,"body",image,(x0-2,fore,hind,x1+2),y0-2,y1+2)
    r.socket("slot_gear","body",(fore-9,(y0+y1)/2+25),75)
    r.socket("slot_pack","body_strip2_0",(hind,(y0+y1)/2-25),135)
    return ribbon


def _coat(center, radii, palette, lean=0):
    """Sweep curved hatch strokes down the far shoulder and around the haunch."""
    size = 2
    out = Image.new("RGBA",(400*size,400*size))
    d = ImageDraw.Draw(out)
    cx,cy = (v*size for v in center)
    rx,ry = (v*size for v in radii)
    dark,shade,mid,light = palette
    rng = Random(73)
    rand = rng.uniform
    d.ellipse((cx-rx,cy-ry,cx+rx,cy+ry*.86),fill=mid)
    for row in range(3,-1,-1):
        n = -1.
        while n < 1:
            width = rand(.17,.34)
            u = min(.97,n+width*.52)
            w = width*rx*.58
            arc = (1-u*u)**.5
            top = cy-ry*arc*.96
            y = top + ry*arc*row*.39
            h = ry*arc*(.72 if row<3 else .81)*rand(.85,1.13)
            x = cx+rx*u
            bow = (u*.08+rand(-.05,.05))*rx
            drift = (lean*.11+rand(-.1,.1))*rx

            def lock(t,s):
                return (x+bow*sin(t*pi)+drift*t+w*s*(1-t*t),
                        y+h*t+u*s*w*t*.24)

            shape = [lock(j/16,1) for j in range(5,17)]
            shape += [lock(j/16,-1) for j in range(16,4,-1)]
            shape += [lock(j/16,-1) for j in range(4,0,-1)]
            d.polygon(shape,fill=mid)
            d.line(shape[:13],fill=dark,width=3)
            d.line(shape[12:20],fill=shade,width=3)
            for i in range(34):
                s = rand(-1.,1.)
                start = rand(.03,.53)
                length = rand(.83,1.06)
                color = (shade if s>.2 else light if s<-.47 else mid)
                if i%6==0:
                    color = dark if s>.5 or row==3 else shade
                points = [lock(start+(length-start)*j/10,s) for j in range(11)]
                d.line(points,fill=color,width=rng.randrange(1,4),joint="curve")
            n += width*.86
    return ink(out.resize((400,400),Image.Resampling.LANCZOS),2)


def _hump(im, pack, iron):
    if pack:
        patch = _poly(im, 114,86, 246,86, 249,137, 257,163, 227,175, 212,164,
                      218,143, 196,149, 177,162, 153,160, 124,148)
        origin, scale = (186,103),1.57
    elif iron:
        patch = _poly(im, 123,26, 272,24, 255,73, 223,84, 210,97, 164,89,
                      140,96, 123,84)
        origin, scale = (189,45),1.53
    else:
        patch = _poly(im, 108,36, 283,36, 279,89, 262,105, 251,121,
                      208,103, 180,107, 151,118, 135,111, 107,106)
        origin, scale = (198,45),1.35
    # Taper the lower edge into the undercoat while preserving the ink at the top.
    alpha = patch.getchannel("A")
    y = origin[1]
    for row in range(y+21, y+90):
        for col in range(107,284):
            if alpha.getpixel((col,row)):
                end = y + (48 if iron else 63) + 6*sin(col/5)
                alpha.putpixel((col,row),round(alpha.getpixel((col,row))*smooth((end-row)/19)))
    patch.putalpha(alpha)
    return patch, origin, scale


def _ox_art(r, source):
    """Separate the silhouette at existing ink lines, not rectangular sprite borders."""
    caravan = r.key in ('pet_beefalo_caravan', 'pet_beefalo_shiny')
    if caravan:
        palette = (('#28222a', '#827987', '#c3c1c2', '#eeece4') if 'shiny' in r.key
                   else ('#291c18', '#75563d', '#a88b68', '#d4ba95'))
        face = _poly(source, 0,0, 340,0, 301,152, 261,200, 250,203, 267,224,
                     273,276, 263,264, 259,284, 245,272, 214,291, 178,299,
                     145,317, 142,296, 88,276, 0,292)
        flank = _poly(source, 119,150, 119,0, 267,0, 263,142, 257,147, 261,164,
                      238,183, 209,190, 218,244, 252,272, 282,105, 302,112,
                      303,154, 377,147, 380,255, 346,266, 350,301, 368,338,
                      332,359, 317,364, 316,357, 310,363, 303,358, 299,365,
                      291,359, 286,365, 276,360, 271,364, 261,357, 256,365,
                      244,358, 239,369, 230,364, 223,369, 218,363, 211,370,
                      205,363, 193,372, 180,363, 174,371, 168,361, 154,366,
                      140,357, 115,384, 63,342, 51,295, 109,284, 143,300)
        tail = _poly(source, 343,273, 359,267, 391,257, 391,327, 347,327)
        pendant = _poly(source, 111,277, 144,294, 166,298, 203,291, 235,273,
                         239,285, 228,305, 234,344, 210,349, 198,314, 181,316,
                         191,350, 176,359, 144,357, 153,321, 138,316, 126,352,
                         115,341, 119,309, 105,291)
        flank = erase(flank, [(100,261),(149,288),(215,275),(248,258),(234,350),
                               (208,353),(186,362),(121,355)])
        root, eye, horn, back = (191,222), (157,233), (235,193), (345,287)
        foot = (213,367,236,378)
    elif 'iron_horn' in r.key:
        palette = ('#281a16', '#61412e', '#a97751', '#d9af7e')
        face = _poly(source, 0,0, 119,0, 114,93, 145,100, 162,92, 201,99, 232,82,
                     237,0, 390,0, 390,135, 316,159, 277,173, 274,229, 252,227,
                     236,250, 216,259, 175,273, 136,307, 136,277, 94,258,
                     70,239, 40,226, 0,225)
        flank = _poly(source, 56,228, 80,181, 129,138, 110,0, 261,0, 263,132, 291,137,
                      320,157, 333,132, 375,145, 371,251, 352,260, 338,308,
                      319,355, 312,349, 306,355, 301,348, 294,355, 284,349,
                      277,354, 267,348, 261,354, 248,346, 240,355, 218,347, 211,356,
                      202,348, 194,356, 170,365, 150,350, 143,356, 129,343,
                      87,323, 51,279)
        tail = _poly(source, 336,270, 356,248, 393,258, 392,336, 323,334, 323,306)
        root, eye, horn, back = (186,181), (155,193), (245,140), (342,287)
        foot = (281,355,314,371)
        pendant = None
    else:
        palette = ('#211511', '#5a3b2e', '#93694f', '#c69c7a')
        face = _poly(source, 0,0, 111,0, 108,114, 147,103, 171,119, 210,101, 249,111,
                     299,50, 317,0, 394,0, 394,151, 311,168, 304,213, 290,209,
                     279,261, 246,289, 206,306, 185,309, 135,353, 136,309,
                     89,285, 0,270)
        flank = _poly(source, 108,103, 140,0, 284,0, 289,64, 249,125, 302,169, 321,159,
                      372,182, 361,255, 333,260, 322,310, 316,343, 308,335, 302,347,
                      291,337, 284,349, 279,343, 268,351, 254,344, 245,349, 233,345,
                      216,351, 208,346, 203,353, 192,346, 183,354, 169,343, 160,351,
                      130,347, 99,286)
        tail = _poly(source, 330,263, 351,257, 399,243, 396,341, 321,321, 324,296)
        root, eye, horn, back = (184,198), (155,205), (254,147), (333,283)
        foot = (179,355,216,378)
        pendant = None
    # The forehead and near horn swing past the muzzle in profile. Keep the far eye
    # out of the silhouette, with the near cheek and curled black beard in front.
    if r.view == 'side':
        ex, ey = eye
        hy = horn[1]
        far_horn = _poly(face, 0,0, ex-58,0, ex-48,hy, ex-60,hy+14, 0,hy+17)
        profile = canvas()
        _paste(profile, _shade(far_horn,.77), (ex-64,hy), (ex-29,hy+6), .74,.87)
        near = _poly(face, ex-24,0, 390,0, 390,390, ex-53,390, ex-53,ey+58,
                     ex-33,ey+34, ex-36,ey+27, ex-24,ey+8, ex-18,ey+11,
                     ex-15,ey-9,ex-27,ey-21,ex-47,ey-26,ex-50,hy+8,ex-34,hy-19)
        _paste(profile, ink(near,2), (ex,ey), (ex-37,ey))
        face = profile
    elif r.view == 'back':
        hy = horn[1]
        cap = _poly(face, 0,0, 395,0, 395,hy+36, 282,hy+27, 237,hy+9, 174,hy-8,
                    117,hy+3, 56,hy+24, 0,hy+21)
        face = _shade(cap,.89)
        face.alpha_composite(_coat((166,hy+36),(107 if caravan else 113,80),palette,.8))
    return palette, face, root, flank, tail, back, pendant, foot


def _cargo(r, point):
    # Preserve the same blanket, knot and stirrups in both cargo states.
    logs = r.props["cargo_logs"].resize((360,340), Image.Resampling.LANCZOS)
    short = _poly(logs, 0,143, 26,124, 51,119, 77,151, 93,142, 130,138,
                  158,133, 186,127, 222,120, 254,114, 270,112, 295,102, 319,106, 360,128,
                  360,340, 0,340)
    x,y = point
    side = r.view == "side"
    for name, art in (("slot_cargo_half", ink(short,3)), ("slot_cargo", logs)):
        if r.view == "back":
            art = ImageOps.mirror(art)
        # Overscan above the 400px bind canvas is fine: the packer crops the part.
        w,h = (219,197) if side else (195,181)
        r.part(name, art.resize((w,h), Image.Resampling.LANCZOS), point,
               "body", 13, x=x-w//2, y=y-int(h*.59))


def _ox(r, source):
    palette, face, root, flank, tuft, back, pendant, foot = _ox_art(r, source)
    pack = pendant is not None
    side, rear = r.view=="side", r.view=="back"
    # The hidden cheek must not be exposed on a head toss. Replace it with an
    # overlapping shoulder under the original haunch, blanket and contract mark.
    if pack:
        flank = erase(flank, [(0,130),(208,139),(253,196),(264,251),(244,290),
                               (212,353),(137,361),(0,323)])
    else:
        flank = erase(flank, [(0,95),(228,95),(261,97),(290,155),(291,202),
                               (273,256),(202,309),(148,349),(0,350)])
    cx = 213 if side else 227
    dy = -36 if pack else -30
    body = _coat((cx,198 if pack else 185), (128 if side else 115,116 if pack else 124),
                 palette,.35)
    crest, origin, s = _hump(source,pack,'iron_horn' in r.key)
    mane = canvas()
    _paste(mane,crest,origin,(cx,55 if pack else 31),s,1.48 if pack else 1.6)
    flank = erase(flank, [(0,0),(313,0),(305,167 if pack else 143),
                          (282,201 if pack else 174),(270,208),(0,180)])
    flank = erase(flank,[(0,273),(182,301),(212,341),(216 if pack else 183,382),(0,382)])
    _paste(body,flank, (230,220), (cx+10,220+dy), 1.05 if side else .94)
    if rear:
        # The rump, rather than the face, overlaps the far shoulder in this view.
        body.alpha_composite(_coat((226,223), (99,87), palette, -.7))
        if pack:
            _paste(body,_poly(flank, 259,132, 335,139, 395,186, 395,268, 316,255,
                              289,211, 267,211), (290,210), (302,177))
    spine = _spine(r,body,166 if side else 172,273)
    r.part("hump",mane,(cx,125),z=11)
    target = (125,root[1]-17) if side else (176,root[1]-21)
    if rear:
        target = (146,root[1]-28)
    head = canvas()
    _paste(head,face,root,target,.97 if side else .94,.98 if side else .95)
    chin = None
    if not rear:
        eyes = [(119,205),(196,205)]
        if pack:
            eyes = [(128,228),(180,230)]
        elif "iron_horn" in r.key:
            eyes = [(123,192),(187,192)]
        if side:
            eyes = [(target[0]+(x-37-root[0])*.97,target[1]+(y-root[1])*.98)
                    for x,y in eyes[1:]]
        else:
            eyes = [(target[0]+(x-root[0])*.94,target[1]+(y-root[1])*.95)
                    for x,y in eyes]
        radius = 9 if pack else 12
        glow = _glow(head,eyes,radius)
        if r.key=="pet_beefalo_base":
            x = target[0]+round((152-(37 if side else 0)-root[0])*(.97 if side else .94))
            y = target[1]+round((270-root[1])*(.98 if side else .95))
            chin = _poly(head,x-36,y-7,x,y-10,x+38,y-6,x+24,y+32,
                         x+7,y+66,x-22,y+91,x-25,y+36)
            head = erase(head,[(x-25,y+18),(x+30,y+18),(x+22,y+85),
                               (x-39,y+85),(x-27,y+39)],1)
    r.part("head",head,target,"body",5 if rear else 17)
    offset = (43 if side else 74)-(24 if pack and not rear else 0)
    _ear(r,(target[0]+offset,target[1]+3),palette,True)
    if not rear:
        _eyelids(r,eyes,radius,glow)
    if chin is not None:
        r.part("chin",chin,(x,y),"head",18)
    if pack and not rear:
        collar = canvas()
        _paste(collar,pendant,(167,311),(127 if side else 164,278),1.03,1.05)
        r.part("bell",collar,(127 if side else 164,278),"body",16)
    anchor = (256,219) if rear else (334,225 if pack else 239)
    tail = canvas()
    _paste(tail,tuft,back,anchor,1.26,1.21)
    r.part("tail",tail,anchor,"body",16 if rear else 7)
    y = 112 if pack else 91
    _cargo(r,(224 if rear else 259,y))
    return source.crop(foot),spine


def _goat(r, im):
    base = r.key=="pet_lightninggoat"
    pack = "mountain_carrier" in r.key
    rear, side = r.view=="back", r.view=="side"
    if base:
        head = _poly(im, 0,0, 395,0, 395,191, 209,202, 197,222, 178,248,
                     177,207, 156,217, 144,235, 128,258, 0,250)
        beard = _poly(im, 90,246, 110,245, 116,249, 126,243, 138,302, 85,302)
        trunk = _poly(im, 180,213, 198,203, 221,225, 268,228, 280,235, 284,242,
                      323,252, 311,315, 282,337, 276,331, 269,338, 263,333,
                      256,338, 253,332, 247,339, 234,335, 221,346, 216,338,
                      208,335, 194,324, 146,311)
        tail = _poly(im, 274,235, 271,218, 297,218, 297,250, 282,246)
        foot, root, lash = (216,367,229,380), (181,182), (115,249)
        color = ('#19151d','#332d4c','#504d80','#9383ae')
        tailbase = (279,242)
        eye = (168,180)
    elif pack:
        head = _poly(im, 0,0, 389,0, 389,144, 206,146, 197,178, 181,200,
                     155,232, 140,233, 140,189, 120,210, 85,218, 0,217)
        beard = _poly(im, 85,208, 100,209, 104,214, 117,207, 123,279, 86,279)
        trunk = _poly(im, 150,209, 179,186, 200,151, 308,140, 290,208, 280,218,
                      300,237, 325,298, 293,318, 276,330, 270,323, 261,328,
                      254,320, 247,324, 228,315, 210,332, 203,323, 194,327,
                      174,309, 134,312)
        tail = _poly(im, 279,216, 287,195, 312,200, 306,239, 299,235)
        foot, root, lash = (202,360,219,379), (173,153), (104,211)
        color = ('#1e191e','#3f374c','#665c82','#9789a7')
        tailbase = (289,228)
        eye = (151,161)
    else:
        head = _poly(im, 0,0, 395,0, 395,184, 229,186, 207,173, 197,179, 203,201,
                     180,233, 173,206, 138,226, 123,226, 112,230, 0,228)
        beard = _poly(im, 93,222, 111,226, 119,222, 132,225, 131,292, 90,292)
        trunk = _poly(im, 157,204, 174,191, 204,167, 240,183, 256,230, 264,232,
                      276,239, 312,243, 304,315, 277,332, 270,324, 264,332,
                      254,326, 243,333, 225,324, 215,336, 207,328, 197,333,
                      187,322, 143,287)
        tail = _poly(im, 253,228, 256,195, 291,206, 281,238, 266,234, 262,233)
        foot, root, lash = (205,357,222,379), (177,163), (119,227)
        color = (('#211e20','#302d2d','#534d4a','#958779') if "shiny" in r.key
                 else ('#24202a','#413957','#695f88','#9e91af'))
        tailbase = (267,231)
        eye = (162,174)
    trunk = erase(trunk,[(tailbase[0]-14,tailbase[1]-6),(tailbase[0]-10,195),
                         (330,195),(330,tailbase[1]+17),(tailbase[0],tailbase[1]+2)])
    trunk = ink(trunk,1)
    dx, dy = ((-21,-21) if side else (-12,-20))
    body = canvas()
    if side:
        # Extend the spine between shoulder and hindquarter, keeping the breast
        # crest and saddle at their drawn aspect rather than scaling the animal.
        rump = _poly(trunk, 239,239, 334,206, 343,353, 229,341)
        _paste(body,rump,(225,244),(219,245+dy),1.34)
    if rear:
        if base:
            # Continue the narrow white neck behind the poll at full horn tilt.
            throat = _poly(trunk,176,202,201,201,205,238,175,239)
            _paste(body,throat,(186,219),(148,181),1.1,1.2)
        _paste(body,trunk,(220,244),(184,244+dy))
        rump = _poly(trunk, 224,225, 320,206, 354,343, 226,352)
        if pack:
            body.alpha_composite(_coat((232,254),(48,51),color,.2))
            _paste(body,_poly(trunk,188,135, 303,135, 300,214, 256,231, 196,212),
                   (217,207),(203,190))
        else:
            _paste(body,rump,(225,244),(210,244+dy),1.19)
            _paste(body,ImageOps.mirror(rump),(175,244),(226,244+dy),1.16)
    else:
        _paste(body,trunk,(220,244),(220+dx,244+dy))
    if pack and side:
        # Continue the load carrier's narrow neck into the withers. The poll
        # and breast counter-rotate during gallop and need overlapping skin.
        body.alpha_composite(_coat((root[0]+dx+7,root[1]+dy+21),(23,36),color,.4))
    spine = _spine(r,body,178 if rear else 189,244 if rear else 255)
    neck = (root[0]+dx-(22 if rear else 0),root[1]+dy)
    u,v = root
    throat = _poly(trunk,u-13,v+7,u+14,v+9,u+16,v+81,u-14,v+81)
    r.part("throat",throat,(neck[0],neck[1]+12),z=7,
           x=neck[0]-u,y=neck[1]-v-14)
    beard_root = lash
    eyes = [eye]
    if rear:
        head = _poly(head, 0,0, 390,0, 390,root[1]+9, 169,root[1]-4, 115,root[1]+2,
                     96,root[1]-25, 0,root[1]-27)
        head.alpha_composite(_coat((176,root[1]+14),(37,42),color,.65))
    elif not side:
        # Shear the nose toward the bridge without moving the horn tips. The
        # far cheek is painted first so the near half occludes it at the seam.
        ex,ey = eye
        far = _poly(head, ex-28,ey-19,ex+12,ey-21,ex+21,ey-9,ex+21,ey+17,
                    ex+17,ey+10,ex+14,ey+29,ex+6,ey+22,ex-10,ey+15,
                    ex-24,ey+14)
        front = canvas()
        _paste(front,ink(_shade(ImageOps.mirror(far),.9),1),(400-ex,ey),(ex-32,ey+1),.85)
        crown = _poly(head,0,0,395,0,395,ey-16,ex+5,ey-16,ex-36,ey-9,0,ey-12)
        chin = _poly(head,ex-18,ey-22,395,ey-25,395,ey+91,0,ey+91,0,ey+44,
                     lash[0],ey+24,ex-22,ey+2)
        shear = .6
        turned = chin.transform(chin.size,Image.Transform.AFFINE,
                                (1,-shear,shear*ey,0,1,0),Image.Resampling.BICUBIC)
        _paste(front,turned,eye,(ex+4,ey),.91)
        front.alpha_composite(crown)
        head = front
        lash = (ex+4+round((lash[0]-ex+shear*(lash[1]-ey))*.91),lash[1])
        eyes = [(ex-32,ey+1),(ex+4,ey)]
    r.part("head",head,neck,"body",6 if rear else 15,x=neck[0]-root[0],y=dy)
    _ear(r,(neck[0]+11,neck[1]+3),color,False)
    if not rear:
        pivot = (lash[0]+dx,lash[1]+dy-3)
        r.part("beard",beard,pivot,"head",16,x=pivot[0]-beard_root[0],y=pivot[1]-beard_root[1])
        _eyelids(r,[(x+dx,y+dy) for x,y in eyes],12)
    tail_target = (242,235) if rear else ((287 if side else 267),tailbase[1]+dy+6)
    r.part("tail",tail,tail_target,"body",12 if rear else 7,
           x=tail_target[0]-tailbase[0], y=tail_target[1]-tailbase[1])
    return im.crop(foot),spine


def _leg_skin(bull, upper, front):
    # Slightly flared fetlocks and uneven hatching continue the exposed hooves.
    w = (19 if upper else 14) if bull else (9 if upper else 6)
    x = 27
    im = Image.new('RGBA',(54,88))
    d = ImageDraw.Draw(im)
    d.polygon([(x-w,10),(x-w+4,2),(x+w-2,3),(x+w,12),(x+w-3,40),
               (x+w,70),(x+w-5,78),(x-w+3,79),(x-w,67),(x-w+2,35)],
              fill='#4c3e39',outline='#211816',width=2)
    d.polygon([(x+w-3,9),(x+w-5,34),(x+w-3,69),(x+1,75),(x-2,66),
               (x+2,47),(x,24)],fill='#312723')
    d.line([(x-w+3,17),(x-w+5,47),(x-w+3,66)],fill='#84695a',width=2)
    if bull:
        for k in range(-w+6,w-3,5):
            d.line([(x+k,22+k//2),(x+k-2,49),(x+k+1,63)],fill='#221a18')
        if upper:
            for k in range(-20,17,8):
                d.polygon([(x+k,16),(x+k+5,54+int(k%3)*6),(x+k+10,20)],
                          fill='#5b3f2b',outline='#2e211b')
    return im if front else ImageOps.mirror(im)


def _hoof(foot,bull):
    if bull:
        shoe = foot.resize((38,21),Image.Resampling.LANCZOS)
        shoe = _poly(shoe,7,0,29,0,33,6,36,16,33,19,19,20,
                     14,17,12,20,1,18,4,9)
        d = ImageDraw.Draw(shoe)
        d.line([(12,18),(15,11),(15,7)],fill="#211916",width=2)
        d.line([(6,17),(10,8)],fill="#86766b",width=1)
    else:
        shoe = foot.resize((16,15),Image.Resampling.LANCZOS)
        shoe = _poly(shoe,6,0,13,0,14,12,12,14,0,14,2,8)
    return ink(shoe,1)


def _legs(r, foot, bull):
    side, rear = r.view=="side",r.view=="back"
    # Hip centre, half the wheelbase, screen-space half track, hoof height.
    wheel = (84 if side else 56) if bull else (55 if side else 33)
    track = (13 if side else 36) if bull else (9 if side else 23)
    cx = 215 if bull else 222
    depth = 0 if side else (1 if rear else -1)
    shoe = _hoof(foot,bull)
    legs = []
    for i, (front, near) in enumerate(((False,True),(True,True),(False,False),(True,False))):
        sign = -1 if front else 1
        x = cx + sign*wheel + (-1 if rear else 1)*(1 if near else -1)*track
        # Last ink is a pixel centre half a pixel above the image's bottom edge.
        y = 380.5 - (0 if near else 12) - (0 if side or (front != rear) else 25)
        hip = (x-sign*(15 if side else 6), y-(137 if bull else 112))
        # The near side is in front of the far feet, but under the wool skirt.
        z = (3 if near else -2) + (0.2 if front != rear else 0)
        n = "leg_" + str(i)
        for upper in (True,False):
            skin = _leg_skin(bull,upper,front)
            r.part(n+("_upper" if upper else "_shin"),skin if near else _shade(skin,.68),
                   (0,0),z=z+(0 if upper else .05), x=-27,y=-10)
        w,h = shoe.size
        r.part(n+"_hoof",shoe if near else _shade(shoe,.68),(0,0),z=z+.1,
               x=-w//2,y=-h)
        legs.append((n,front,near,hip,x,y,h,depth))
    return legs


@dataclass
class _Beat:
    # All poses use the same four frames of reference. Spine angles are local
    # to the centre of mass; the poll is local to the loaded shoulder.
    root: tuple = (0.,0.,0.)
    shoulder: tuple = (0.,0.,0.)
    hip: tuple = (0.,0.,0.)
    poll: tuple = (0.,0.,0.)
    crest: float = 0.
    lag: float = 0.
    swish: float = 0.
    twitch: float = 0.
    gaze: float = 0.
    blink: float = 0.
    kneel: float = 0.
    sit: float = 0.
    lock: float = 0.
    feet: tuple = ((0.,0.,0.),)*4
    air: float = 0.


# Compression after touchdown, vault over the planted hoof, unload. Front and
# hind girdles follow the same pressure curve a quarter of a stride apart.
_WEIGHT = Path((0,1,-3),(.068,14,-5),(.135,10,1),(.25,-8,6),
               (.326,-13,3),(.414,-9,-2),period=.5)
_ROLL = Path((0,-2),(.14,7),(.35,5),(.53,-3),(.7,-8),(.89,-5),period=1)
# A collected four-beat gallop, not two diagonals trotting in lockstep.
# time, surge, fore load, rear load, pitch, poll flexion.
_GALLOP = Path((0,-5,-10,4,3,-7),(.105,5,1,17,4,-13),
               (.21,8,-8,8,3,-4),(.31,-5,-6,-12,-2,8),
               (.398,-9,15,-14,-5,11),(.5,2,19,-3,-5,-5),
               (.604,8,6,7,-2,-14),(.73,3,-8,3,2,-6),
               (.858,-7,-13,-4,5,8),(.95,-9,-14,-2,4,4),period=1)


def _travel(f,bull):
    run = f.action=="run"
    if run:
        duty,height = (.225,56) if bull else (.17,54)
        landings = (0,.46,.108,.328) if bull else (0,.411,.069,.327)
    else:
        duty,height = (.58,40) if bull else (.48,36)
        landings = (0,.25,.5,.75)
    cycle = gait(f,1,duty,height)
    t = cycle.phase
    m = _Beat()
    feet = []
    for leg,lead in enumerate(landings):
        x,y,roll = cycle.step(-lead)
        # The planted path stays exact. Beyond toe-off, foreshorten the distal
        # leg as it folds out of the sagittal plane and passes the load-bearing pair.
        reach = .5*cycle.travel*duty
        over = max(0,abs(x)-reach)
        limit = 29 if bull else 17
        if over:
            x = (1 if x>0 else -1)*(reach+over/(1+over/limit))
        if run:
            # Collect the hind limbs under the belly without stacking them
            # exactly on top of the forefeet during suspension.
            tuck = pulse(t,landings[1]+duty,.79,.954)
            x += (8 if leg%2==0 else -17)*tuck
            y += (9 if leg<2 else -5)*tuck
        feet.append((x,y,-roll*1.17))
    m.feet = tuple(feet)
    if run:
        # The second, short suspension belongs to the goat's split bound.
        takeoff = landings[1]+duty
        flight = pulse(t,takeoff,takeoff+(1-takeoff)*.43,1)
        m.air = (22 if bull else 41)*flight
        if not bull:
            m.air += 11*pulse(t,landings[2]+duty,.285,landings[3])
        x,fore,rear,pitch,nod = _GALLOP(t)
        _,last,_,_,_ = _GALLOP(t-.074)
        m.root = (x,-m.air,pitch)
        m.shoulder = (-.24*fore,fore,-.12*fore)
        m.hip = (.43*rear,rear,.13*rear)
        m.poll = (-8+.43*last,.49*(last-fore),nod*(1 if bull else 1.24))
        m.crest = .8*(last-fore)
        m.lag = 1.1*nod-.4*last
        m.swish = -32+.85*rear+1.35*nod
        m.twitch = -22+nod*.86
        m.gaze = 3.
    else:
        fore,fx = _WEIGHT(t-.25)
        rear,rx = _WEIGHT(t)
        delayed,_ = _WEIGHT(t-.25-.071)
        nod,_ = _WEIGHT(t-.25-.109)
        roll, = _ROLL(t)
        amplitude = 1 if bull else .86
        m.root = (.72*roll,-1.8,-.08*fore)
        m.shoulder = (fx-.52*roll,amplitude*fore,-.21*fore+.25*roll)
        m.hip = (rx+.4*roll,.88*rear,.20*rear+.17*roll)
        m.poll = (-.68*delayed,.57*(delayed-fore),-.62*nod-.22*roll)
        m.crest = .66*(delayed-fore)
        m.lag = .54*nod+.52*roll-.22*fore
        m.swish = 3.2*roll+.41*rear-23*pulse(t,.56,.68,.91)
        m.twitch = -.67*nod+19*pulse(t,.25,.31,.45)
        m.gaze = 1.4+.18*delayed
        m.blink = pulse(t,.63,.68,.73)
    return m


# Inhale, listen, glance forward, exhale. The horn tips finish moving after
# the weight has returned to the middle of the four planted feet.
_REST = Path((0,0,0,0,0),(3,-3,-5,-2,-3),(5,0,-7,-4,3),
             (7,5,-6,-4,9),(9,6,-1,-1,8),(12,2,4,2,-5),
             (14,-3,5,3,-3),(17,-2,1,0,0),period=18)


def _rest(t,bull):
    dx,front,back,angle = _REST(t*18)
    listen = pulse(t,.18,.36,.62)
    return _Beat(root=(dx,0,0), shoulder=(0,front,-front*.3),
                 hip=(0,back,.21*back), poll=(-6*listen,front*.34,angle*(1 if bull else 1.45)),
                 crest=-2.5*listen, lag=.55*angle,
                 swish=32*pulse(t,.53,.67,.85)-17*pulse(t,.71,.83,.98)-7*listen,
                 twitch=-22*pulse(t,.08,.19,.32)+18*pulse(t,.23,.3,.42),
                 gaze=-3*listen+3*pulse(t,.59,.73,.9),blink=pulse(t,.686,.745,.81))


# Lower the horns before the croup drives forward. Shoulder travels another
# ten texels once the leading edge has hit, then the feet unbrace one at a time.
_DRIVE = Path((0,0,0,0,0,0),(3,11,7,4,5,5),(6.5,24,16,19,-2,-9),
              (8.3,18,20,16,-5,-22),(10,-7,8,-5,-7,-31),
              (12,-52,7,-11,-7,-36),(13.35,-60,13,-4,-6,-36),
              (15,-34,9,8,-4,-25),(17,-7,-7,8,3,6),
              (18.8,7,-9,0,4,10),(21,5,3,0,0,-1),(23,0,0,0,0,0),period=24)


def _plant(t,amount,up,start,land,leave,home):
    reach = smooth((t-start)/(land-start))*(1-smooth((t-leave)/(home-leave)))
    rise = pulse(t,start,(start+land)*.5,land)+pulse(t,leave,(leave+home)*.5,home)
    return amount*reach,-up*rise,16*rise


def _charge(t,bull):
    now = t*24
    x,fore,rear,lean,nod = _DRIVE(now)
    shock = ring(now,12,1.44,.56)
    launch = pulse(t,.265,.43,.575)
    brake = pulse(t,.46,.558,.66)
    stretch = pulse(t,.33,.492,.64)
    m = _Beat(root=(x,0,lean),shoulder=(9*launch-4*brake,fore,-.13*fore),
              hip=(-15*launch+11*brake,rear,3*launch),
              poll=(-10*stretch,4*brake,nod*(1 if bull else 1.23)+3*shock),
              crest=9*brake-6*launch,lag=-15*launch+22*brake+9*shock,
              swish=-40*launch+24*brake+19*shock,twitch=-24*stretch+14*shock,
              gaze=5*stretch,blink=pulse(t,.49,.535,.59),
              lock=smooth((now-11)/1)*(1-smooth((now-13.4)/1.15)))
    m.feet = ((0.,0.,0.),_plant(t,-74,34,.245,.47,.677,.89),
              _plant(t,-27,17,.43,.565,.79,.951),_plant(t,-42,22,.31,.493,.63,.782))
    return m


def _spell(t,bull,casting):
    if casting:
        gather = pulse(t,.01,.23,.45)
        throw = pulse(t,.24,.50,.77)
        land = pulse(t,.53,.74,.96)
        rebound = ring(t*24,17,1.52,.7)
        m = _Beat(root=(-7*gather+15*throw-4*land,0,-4*gather+11*throw-3*land),
                  shoulder=(0,14*gather-25*throw+16*land,-4*land),
                  hip=(0,17*gather-7*throw+7*land,3*gather),
                  poll=(-6*throw,6*land,-12*gather+(18 if bull else 26)*throw-8*land),
                  crest=4*land+6*rebound,lag=6*gather-13*throw+8*land+6*rebound,
                  swish=-12*gather-37*throw+16*land,twitch=-24*throw+17*rebound)
        m.feet = tuple((0.,0.,0.) if not i%2 else
                       (-out*p,-height*p,-angle*p)
                       for i,(out,height,angle,p) in enumerate((
                           (0,0,0,0),(15,59,29,pulse(t,.22,.5,.75)),
                           (0,0,0,0),(36,49,15,pulse(t,.26,.48,.7)))))
        return m
    brace = smooth((t-.03)/.28)*(1-smooth((t-.69)/.28))
    block = pulse(t,.438,.5,.64)
    push = pulse(t,.51,.65,.84)
    shock = ring(t*24,12)
    return _Beat(root=(-18*brace+15*block-6*push,0,-4*brace),
                 shoulder=(6*block,16*brace+4*block-4*push,-4*brace),
                 hip=(0,5*brace+12*block,2*brace),
                 poll=(-9*brace+5*block,-3*brace,-(33 if bull else 50)*brace+9*block-4*push),
                 crest=8*shock,lag=3*brace-11*block+8*push,
                 swish=-24*brace+16*shock,twitch=-16*brace+15*shock,
                 gaze=4*brace,blink=pulse(t,.42,.50,.58),
                 feet=((0.,0.,0.),_plant(t,-31,17,.04,.23,.77,.96),
                       (0.,0.,0.),_plant(t,-17,14,.14,.33,.67,.86)))


def _sleep(f,bull):
    t = f.sleep
    # Fore knees fold before the haunches sink. On waking, lift the head
    # before pushing the pelvis up, then step the forefeet back under the chest.
    down = smooth((t-.035)/.55)
    sit = smooth((t-.31)/.61)
    tilt = smooth((t-.46)/.54) if f.action!="sleep_pst" else smooth((t-.69)/.31)
    settle = (pulse(t,.66,.83,1) if f.action=="sleep_pre" else 0.)
    rise = pulse(t,.03,.26,.49) if f.action=="sleep_pst" else 0.
    breath = pulse(f.phase,0,.38,1) if f.action=="sleep_loop" else 0.
    twitch = pulse(f.phase,.57,.65,.78) if f.action=="sleep_loop" else 0.
    height = 44 if bull else 60
    sink = 0 if f.rig.key=="pet_beefalo_base" else 18 if bull else 19
    return _Beat(root=(11*down-7*sit,-8*rise,-4*down),
                 shoulder=(0,height*down-5*breath+3*settle,-3*down),
                 hip=(0,(height+5)*sit+5*settle-2*breath,3*sit),
                 poll=(-5*down,tilt*sink-4*breath,-(15 if bull else 32)*tilt+10*rise),
                 crest=6*settle-4*breath,lag=5*down-11*rise,
                 swish=27*sit-11*rise+7*twitch,twitch=18*tilt-14*twitch,
                 blink=smooth((t-.43)/.33),kneel=down,sit=sit)


def _performance(f,bull):
    t = f.phase
    if f.action in ("walk","run"):
        return _travel(f,bull)
    if f.action=="idle":
        return _rest(t,bull)
    if f.action=="attack":
        return _charge(t,bull)
    if f.action in ("guard","cast"):
        return _spell(t,bull,f.action=="cast")
    if f.action.startswith("sleep"):
        return _sleep(f,bull)
    if f.action=="hit":
        recoil = pulse(t,0,.28,.76)
        catch = pulse(t,.27,.61,.99)
        return _Beat(root=(34*recoil-8*catch,-7*recoil,8*recoil),
                     shoulder=(0,-8*recoil+14*catch,-3*catch),
                     hip=(5*recoil,12*recoil,0),poll=(5*recoil,0,19*recoil-11*catch),
                     lag=-16*recoil+11*catch,crest=9*catch,
                     swish=38*recoil-18*catch,twitch=-30*recoil,blink=recoil,
                     feet=((0,0,0),(17*recoil,-27*recoil,-26*recoil),
                           (0,0,0),(12*recoil,-17*recoil,-17*recoil)))
    if f.action=="death":
        recoil = pulse(t,0,.17,.53)
        drop = smooth((t-.13)/.55)
        settle = pulse(t,.49,.67,.89)
        slump = 32 if f.rig.key=="pet_beefalo_base" else 46 if bull else 20
        return _Beat(root=(23*recoil-11*drop,(29 if bull else 50)*drop-8*recoil,
                           7*recoil+(21 if bull else -41)*drop-6*settle),
                     shoulder=(0,6*settle,0),hip=(0,-7*settle,0),
                     poll=(0,slump*drop,16*recoil-(66 if bull else 12)*drop-9*settle),
                     swish=-27*drop,twitch=17*drop,blink=max(recoil,drop),kneel=drop,sit=drop)
    if f.action=="frozen":
        return _Beat()
    # Hoist the pack with the withers. A ground job instead bows to the target,
    # scrapes once, and brings the muzzle back before the hoof.
    lean = pulse(t,.03,.31,.55)
    brace = pulse(t,.28,.51,.86)
    shake = pulse(t,.59,.72,.97)
    if f.action=="haul":
        return _Beat(root=(13*lean-10*brace,0,4*lean-6*brace),
                     shoulder=(0,14*lean-18*brace+8*shake,0),
                     hip=(0,11*lean+5*brace-6*shake,0),
                     poll=(-6*lean,0,-10*lean+13*brace-9*shake),
                     crest=-7*brace,lag=-7*lean+16*brace-11*shake,
                     swish=23*lean-24*brace+16*shake,twitch=-23*brace,
                     feet=((0,0,0),_plant(t,-29,19,.11,.4,.72,.97),(0,0,0),(0,0,0)))
    return _Beat(root=(8*lean-29*brace,0,3*lean-7*brace),
                 shoulder=(0,18*brace,-5*brace),hip=(0,7*lean,0),
                 poll=(-10*brace,8*brace,9*lean-25*brace+8*shake),
                 crest=5*brace,lag=9*brace-7*shake,swish=-27*brace,twitch=23*shake,
                 feet=((0,0,0),_plant(t,-44,27,.21,.46,.56,.88),(0,0,0),(0,0,0)))


def _axes(r,m,bull):
    depth = {"front":1,"side":0,"back":-1}[r.view]

    def axis(at,controls):
        dx,dy,angle = controls
        if depth:
            dx,dy,angle = .74*dx,dy-.27*depth*dx,.78*angle
        return joint(at,dx,dy,angle,1,1)

    whole = axis((214,219) if bull else (215,241),m.root)
    front = compose(whole,axis((155,223) if bull else (171,248),m.shoulder))
    rear = compose(whole,axis((279,226) if bull else (258,253),m.hip))
    skull = compose(front,axis(r.parts["head"].pivot,m.poll))
    return front,rear,skull


def _feet(f,legs,m,front,rear,bull):
    travel = f.action in ("walk","run")
    for (part,fore,near,hip,x,y,heel,depth),(dx,lift,roll) in zip(legs,m.feet):
        axis = front if fore else rear
        fold = m.kneel if fore else m.sit
        if f.action=="death":
            height = (44 if fore else 59) if bull else (63 if fore else 48)
            x,y = transform(axis,(x+(18 if fore else -18)*fold,y-height*fold))
            roll = m.root[2]+(59 if fore else -47)*fold
        else:
            dx += (1 if fore else -1)*(62 if bull else 38)*fold
            roll += (-63 if fore else 61)*fold
            # Ease onto the knee before drawing the hoof under the wool skirt.
            lift -= 71*fold*(1-fold)
            x += dx*(.71 if depth else 1)
            y += dx*depth*.27+lift-m.air-(19 if bull else 8)*abs(sin(radians(roll)))
        ankle = (x+heel*.76*sin(radians(roll)),y-heel*.76*cos(radians(roll)))
        # A scapula slides over the ribs, a hip rotates in place. Keep the
        # buried segment behind the wool when the folded knee is foreshortened.
        reach = dx*(.19 if fore else .11) if travel and not depth else 0.
        u,v = transform(axis,(hip[0]+reach,hip[1]))
        v = min(v,ankle[1]-(62 if travel else 39))
        bend = (-1 if fore else 1)*(7-.42*lift+16*fold)
        if depth:
            bend *= .79
        knee = (u+.47*(ankle[0]-u)+bend,v+.46*(ankle[1]-v)-.15*abs(bend))
        f.fit(part+"_upper",(0,0),(0,60),(u,v),knee)
        f.fit(part+"_shin",(0,0),(0,65),knee,ankle)
        f.set(part+"_hoof",x,y,angle=roll)


def _leading_edge(head):
    # Project the ink onto the strike direction, not the transparent image box.
    alpha = head.image.getchannel("A").point(lambda v: 255 if v>=140 else 0)
    points = []
    for y in range(alpha.height):
        row = alpha.crop((0,y,alpha.width,y+1)).getbbox()
        if row:
            points.append((row[0]+.5,y+.5))
    x,y = min(points,key=lambda uv: uv[0]+.87*uv[1])
    return x+head.center[0]-alpha.width/2,y+head.center[1]-alpha.height/2


def _accessories(f,m,fore,rear,bull):
    parts = f.rig.parts
    tail = parts["tail"].pivot
    f.place("tail",compose(rear,joint(tail,0,0,m.swish,1,1)))
    f.set("ear",angle=m.twitch)
    if "eyelids" in parts:
        if "gaze" in parts:
            f.set("gaze",dx=-.87*m.gaze,dy=.46*m.gaze,
                  sy=1-.54*m.blink,visible=m.blink<.76)
        else:
            f.set("brow",dx=-.31*m.gaze,dy=m.gaze,visible=m.blink<.7)
        f.set("eyelids",sy=max(.06,m.blink),visible=m.blink>.05)
    if "throat" in parts:
        a = parts["throat"].pivot
        b = a[0]+4,a[1]+54
        f.fit("throat",a,b,f.point("head",a),transform(fore,b))
    if "chin" in parts:
        x,y = parts["chin"].pivot
        swing = -.27*m.poll[2]+.29*m.lag
        f.set("chin",angle=swing)
        tip = f.point("chin",(x-12,y+83))[1]
        hinge = f.point("chin",(x-12,y))[1]
        if tip>376 and tip>hinge:
            f.set("chin",angle=swing,sy=max(.51,(376-hinge)/(tip-hinge)))
    if "beard" in parts:
        f.set("beard",angle=-.71*m.poll[2]+.47*m.lag-.6*m.root[2])
    if "bell" in parts:
        f.set("bell",angle=m.lag-1.3*m.root[2])
    if not bull:
        return
    # A flexible withers tuft and the rigid stirrups sample the same two
    # support frames at different points. Cargo must not inherit spine shear.
    for name,weight in (("hump",.18),("slot_cargo",.62),("slot_cargo_half",.62)):
        anchor = parts[name].pivot
        a,b = transform(fore,anchor),transform(rear,anchor)
        x,y = (u+(v-u)*weight for u,v in zip(a,b))
        if name=="hump":
            dx,dy = -.25*m.crest,m.crest
            angle = m.root[2]+.65*m.shoulder[2]-.28*m.crest
        else:
            dx,dy = -.66*m.lag,-.38*abs(m.lag)+.27*m.crest
            angle = m.root[2]*.63+m.lag*(.44 if name=="slot_cargo" else .61)
            if m.kneel or m.sit:
                f.hide(name)
        f.place(name,joint(anchor,x-anchor[0]+dx,y-anchor[1]+dy,angle,1,1))


def build(r):
    bull = r.species=="beefalo"
    source = ImageOps.mirror(r.image)
    foot,spine = _ox(r,source) if bull else _goat(r,source)
    legs = _legs(r,foot,bull)
    horn = _leading_edge(r.parts["head"])
    target = transform(_axes(r,_charge(.5,bull),bull)[2],horn)
    for name,_,_ in spine.triangles:
        r.parts[name].z = 10

    def pose(f):
        m = _performance(f,bull)
        fore,rear,skull = _axes(r,m,bull)
        columns = [tuple(transform(axis,xy) for xy in col)
                   for col,axis in zip(spine.bind,(fore,fore,rear,rear))]
        spine.deform(f,columns)
        if m.lock:
            tip = transform(skull,horn)
            # Let the chest catch up while the planted horn resists the target.
            dx,dy = ((v-u)*m.lock for u,v in zip(tip,target))
            skull = compose((1,0,0,1,dx,dy),skull)
        f.place("head",skull)
        if f.action in ("attack","cast"):
            f.markers["impact"] = transform(skull,horn)
        _feet(f,legs,m,fore,rear,bull)
        _accessories(f,m,fore,rear,bull)
    r.action("cast",pose)
    r.action("guard",pose)
    return pose
