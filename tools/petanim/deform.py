"""Piecewise-affine deformation, baked as ordinary cutout matrices."""
from .core import compose, cut, inverse


def _axes(a, b, c):
    x,y = a
    return b[0]-x, b[1]-y, c[0]-x, c[1]-y, x,y


class Ribbon:
    """A strip with shared control points. No simulated cloth or runtime mesh.

    The leading pair moves rigidly together, so it can carry a face or another
    attachment on one unbroken sprite. Each following cell uses two triangles.
    """
    def __init__(self, rig, name, image, stations, top, bottom):
        self.name = name
        self.bind = tuple(((x,top),(x,bottom)) for x in stations)
        self.triangles = []
        for i in range(len(stations)-1):
            a,b = self.bind[i]
            c,d = self.bind[i+1]
            if c[0] <= a[0] or bottom <= top:
                raise ValueError("ribbon columns must increase from left to right")
            for k,(points, indices) in enumerate((
                    ((a,b,c), ((i,0),(i,1),(i+1,0))),
                    ((b,d,c), ((i,1),(i+1,1),(i+1,0))))):
                if i == 0:
                    if k:
                        continue
                    polygon = (a,b,d,c)
                    label = name
                else:
                    # Slight bleed prevents filtered cracks at BC3 block boundaries.
                    cx,cy = (a[0]+c[0])*.5,(a[1]+b[1])*.5
                    polygon = [(cx+(x-cx)*1.07,cy+(y-cy)*1.04) for x,y in points]
                    label = f"{name}_strip{i}_{k}"
                rig.part(label,cut(image,polygon,.55),a,z=-i)
                self.triangles.append((label,indices,inverse(_axes(*points))))

    def deform(self, pose, columns):
        if len(columns) != len(self.bind):
            raise ValueError("wrong ribbon control count")
        a,b = columns[0]
        c,d = columns[1]
        if abs(d[0]-b[0]-c[0]+a[0]) + abs(d[1]-b[1]-c[1]+a[1]) > 1e-5:
            raise ValueError("leading cell must be a parallelogram")
        for name,indices,rest in self.triangles:
            current = _axes(*(columns[i][j] for i,j in indices))
            pose.local[name] = compose(current,rest)
