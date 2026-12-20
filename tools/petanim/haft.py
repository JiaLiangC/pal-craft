"""Silhouette staging for the logger. Work in the camera plane before skinning."""
from math import atan2, cos, dist, radians, sin, tanh

from .core import smooth
from .mechanics import Path


# Forward load, clear the chin, raise on the outside of the head, drive down.
# The last column is shoulder protraction. Corrections are in local exposures
# and leave the original 3-D blade lock and the weight transfer intact.
_SIDE = Path((0,0,12,0,0), (2,0,9,0,0), (4,9,18,3,.05),
             (5,15,25,9,.2), (6,12,48,14,.39), (7,-11,71,0,.58),
             (8,-45,72,-22,.75), (10,-110,69,-45,.96), (11,-110,65,-48,1),
             (12,-57,48,-43,.93), (13,0,38,-20,.76), (14,-1,24,-9,.46),
             (15,0,0,0,0), (20,0,0,0,0), (24,0,9,0,0), (27,0,14,0,0))

# Front-facing projection unrolls the shaft out of depth. Loading the right
# shoulder keeps the second hand readable rather than stacking both palms.
# dx, dy, shaft pitch toward camera, pitch away from camera, shoulder turn.
_AXIAL = Path((0,-30,9,26,0,0), (3,-25,9,24,-2,0),
              (5,-4,35,14,-11,.17), (6,14,66,-9,-26,.38),
              (7,33,104,-33,-41,.6), (8,48,126,-51,-54,.81),
              (10,56,143,-66,-65,.98), (11,57,144,-67,-66,1),
              (12,52,136,-47,-51,.9), (13,17,122,-12,-32,.68),
              (14,-24,48,22,-10,.28), (15,-76,-26,56,7,0),
              (20,-76,-26,56,7,0), (23,-43,6,35,2,0), (27,-30,8,26,0,0))


def _mix(a, b, u):
    return a[0]+(b[0]-a[0])*u, a[1]+(b[1]-a[1])*u


def stage(points, exposure, direction, stroke):
    """Move the hands, ferrule, eye and blade as one projected tool."""
    axis = direction != "side"
    back = direction == "back"
    sign = -1 if back else 1
    gx,gy = points["grip"]
    model = stroke.model.axe
    if axis:
        dx,dy,front,rear,reach = _AXIAL(exposure)
        dx -= 41*reach
        dy -= 24*reach*reach
        angle = radians(rear if back else front)
        length = .8-.11*reach
        half = .77
        slide = stroke.paths["handle"](exposure)[4]
    else:
        dx,dy,roll,reach = _SIDE(exposure)
        dy -= 12*reach*reach
        ex,ey = points["eye"]
        angle = atan2(ey-gy,ex-gx)+radians(roll)
        projected = dist((gx,gy),(ex,ey))
        length = projected/model.eye_distance
        half = .79
        slide = dist(points["near_hand"],(gx,gy))/length
    u,v = sign*cos(angle),sin(angle)
    gx += sign*dx
    gy += dy
    if axis:
        # Keep both views pinned to the same physical point on the tree.
        along, normal = model.edge_along*length,model.edge_offset*half
        bit = u*along + sign*v*normal, v*along-sign*u*normal
        bx,by = points["blade"]
        lock = smooth(exposure-14)*smooth((22-exposure)/2)
        gx,gy = _mix((gx,gy),(bx-bit[0],by-bit[1]),lock)
        points["blade"] = gx+bit[0],gy+bit[1]
    elif dx or dy or roll:
        bx,by = points["blade"]
        x,y = bx-points["grip"][0],by-points["grip"][1]
        c,s = cos(radians(roll)),sin(radians(roll))
        points["blade"] = gx+c*x-s*y,gy+s*x+c*y
    points["grip"] = points["far_hand"] = gx,gy
    points["near_hand"] = gx+u*slide*length,gy+v*slide*length
    eye = model.eye_distance*length
    points["eye"] = gx+u*eye,gy+v*eye
    return reach


def _projected_span(start, end, bind):
    # Allow foreshortening, but ease into full extension instead of stretching
    # the tattoo across the whole chest. Both limits act on the bind length.
    ratio = dist(start,end)/bind
    size = .82+.2*tanh((ratio-.82)/.2) if ratio>.82 else ratio
    if size < .68:
        size = .68+(size-.68)*.4
    return _mix(start,end,size/ratio)


def shoulder_chain(f, a, points, name, reach):
    """Solve the illustrated deltoid and forearm through their actual sockets."""
    near = name == "near"
    hx,hy = points[name+"_hand"]
    if a.side:
        sx,sy = f.point("body",(a.cx+(32 if near else -39),a.waist-87))
        if near:
            shoulder = (sx-34*reach,sy+5)
            elbow = (hx+71-54*reach,hy+17+75*reach)
        else:
            shoulder = (sx-11*reach,sy+5)
            # Outward clearance keeps the elbow open as this hand crosses the chest.
            elbow = ((hx+shoulder[0])*.5+40-56*reach,
                     (hy+shoulder[1])*.5+31+30*reach)
    else:
        sign = -1 if a.back else 1
        x = (hx-200)*sign
        _,sy = f.point("body",(a.cx,a.waist-76))
        if near:
            sx = 44+9*reach
            ex = 78+.36*x
            ey = hy+7+62*reach
        else:
            sx = -52+58*reach
            ex = .70*x-42
            ey = hy+18+30*reach
        shoulder = (200+sign*sx,sy+9)
        elbow = (200+sign*ex,ey)
    # Work inward from the common grip. Move the shoulder with the elbow
    # before taking up the remaining reach in the sliding shoulder blade.
    root,hinge,palm = a.arms[name]
    joint = _projected_span((hx,hy),elbow,dist(hinge,palm))
    slide = shoulder[0]+joint[0]-elbow[0],shoulder[1]+joint[1]-elbow[1]
    return _projected_span(joint,slide,dist(root,hinge)),joint,(hx,hy)
