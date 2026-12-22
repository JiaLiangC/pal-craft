"""Affine image measurements for published BILD frames."""
from dataclasses import dataclass

from PIL import Image

CX, FLOOR = 200, 380


def compose(parent, local):
    a,b,c,d,x,y = parent
    u,v,w,k,tx,ty = local
    return (a*u+c*v, b*u+d*v, a*w+c*k, b*w+d*k, a*tx+c*ty+x, b*tx+d*ty+y)


def transform(m, xy):
    a,b,c,d,x,y = m
    u,v = xy
    return a*u + c*v + x, b*u + d*v + y


def inverse(m):
    a,b,c,d,x,y = m
    det = a*d-b*c
    if abs(det) < 1e-9:
        raise ValueError("singular joint transform")
    return d/det, -b/det, -c/det, a/det, (c*y-d*x)/det, (b*x-a*y)/det


@dataclass(frozen=True)
class Part:
    name: str
    image: Image.Image
    layer: str
    variant: int
