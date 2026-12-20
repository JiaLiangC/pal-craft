"""Painted, tapered joint overlaps for the pig skins. All positions are bind texels."""
from math import dist

from PIL import Image, ImageDraw

from .core import canvas


def _contour(vertices):
    # Corner cutting keeps transitions soft, without rounding the whole back.
    for _ in range(2):
        vertices = [tuple(round(a*t+b*(1-t)) for a,b in zip(p,q))
                    for p,q in zip(vertices,vertices[1:]+vertices[:1]) for t in (.75,.25)]
    return vertices


def _stripe(pen,path,shadow,fill,width=12):
    pen.line(path,fill=shadow,width=width+4,joint="curve")
    pen.line(path,fill=fill,width=width,joint="curve")


def shoulder(a):
    """Close just the missing scapula, not a domed duplicate of the skull."""
    x,y = a.cx,a.waist
    line = "#281d18"
    color = a.skin
    if a.foreman:
        points = [(-96,-48),(-78,-111),(-60,-179),(-27,-201),(12,-204),(45,-185),
                  (80,-134),(80,-93),(69,-67),(77,-22),(60,15),(-80,19)]
    else:
        points = [(-97,-35),(-77,-137),(-50,-176),(-14,-194),(39,-175),
                  (85,-134),(93,-90),(82,-57),(77,-22),(70,13),(-78,26)]
    result = canvas()
    pen = ImageDraw.Draw(result)
    edges = _contour([(x+u,y+v) for u,v in points])
    pen.polygon(edges,fill=color,outline=line,width=3)
    # Keep a small ridge of bristles behind the moving ear.
    for i in range(9):
        u = x-29+8*i
        v = y-184+round((i-3)**2*.86)
        pen.line((u,v-3,u+6,v+12+i%3),a.shade,2)
    for i in range(8):
        u,v = x+43+3*i,y-138+3*i
        pen.line((u,v,u+5,v+14-i//2),a.shade,1)
    if a.foreman:
        leather = "#71503d"
        # The strap passes underneath the deltoid and joins the painted bib.
        gusset = [(x+9,y-185),(x+36,y-178),(x+66,y-140),(x+73,y-107),
                  (x+61,y-57),(x+60,y-8),(x-10,y-5),(x-35,y-44)]
        pen.polygon(_contour(gusset),fill=leather,outline=line,width=3)
        _stripe(pen,[(x-19,y-91),(x+15,y-180),(x+38,y-164)],line,"#74513b",15)
        pen.line((x+34,y-163,x+58,y-139,x+66,y-110,x+57,y-84),"#b68859",3)
        for n in range(6):
            u,v=x+41+4*n,y-153+6*n
            pen.line((u-2,v+3,u+2,v-2),"#291f1a",2)
        pen.ellipse((x+38,y-140,x+46,y-132),fill="#d9b773",outline="#2b1c16",width=2)
        _stripe(pen,[(x+21,y-15),(x+43,y-55),(x+21,y-108)],line,"#573c2c",11)
        pen.line((x+17,y-23,x+36,y-58,x+16,y-108),"#bc8b54",2)
        for i in range(6):
            u,v = x+48-2*i,y-43-5*i
            pen.line((u,v,u+12,v-2),"#39271e",1)
    return result


def fit_width(im,start,end,gain):
    """Scale across a donor bone while leaving both attachment points fixed."""
    length = dist(start,end)
    x,y = start
    u,v = (end[1]-y)/length,(x-end[0])/length
    b = 1/gain-1
    a,c,d = 1+b*u*u,b*u*v,1+b*v*v
    return im.transform(im.size,Image.Transform.AFFINE,
                        (a,c,x-a*x-c*y,c,d,y-c*x-d*y),Image.Resampling.BICUBIC)


def lower_limb(a,hip,ankle,donor):
    """Thicker quadriceps, narrower fetlock and original cloven hoof."""
    x,y = hip
    frame = canvas()
    pen = ImageDraw.Draw(frame)
    end = ankle[1]
    shape = [(x-14,y-5),(x-22,y+4),(x-21,y+18),(x-18,end-4),(x-15,end+9),
             (x+13,end+10),(x+17,end-3),(x+22,y+12),(x+18,y-4)]
    pen.polygon(_contour(shape),fill=a.skin,outline="#291e19",width=3)
    for i in range(4):
        u = x+8+i
        pen.line((u,y+12+i*3,u-4,y+22+i*3),a.shade,1)
    pen.line((x-16,end-9,x-7,end-6,x+2,end-7),a.shade,2)
    hoof = fit_width(donor,hip,ankle,1.35)
    frame.alpha_composite(hoof.crop((0,end,400,400)),(0,end))
    return frame
