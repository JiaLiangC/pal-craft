"""One dimensionless anatomical chart; skins specify donor coordinates, not time."""
from functools import cache
from math import dist, isfinite
from pathlib import Path

from .core import SIZE
from .take import read_json

MANIFEST = Path(__file__).with_name("scripts")/"biped.json"


@cache
def manifest():
    return read_json(MANIFEST)


class Binding:
    """Normalise around the pelvis. Axis-specific donors only override changed points."""
    def __init__(self,species,key,view,doc=None):
        data = manifest() if doc is None else doc
        if data["version"]!=1 or data["basis"]<=0 or view not in ("side","front","back"):
            raise ValueError(f"{key}: invalid biped chart")
        family = data["skins"][species]
        skin = {**family["default"],**family.get(key,{})}
        if view!="side":
            skin.update({k[6:]:v for k,v in skin.items() if k.startswith("axial_")})
        basis = data["basis"]
        self.z = dict(data["z"])
        self.rom = dict(data["rom"])
        if not all(isfinite(v) for v in self.z.values()) or not all(
                -180<=lo<hi<=180 for lo,hi in self.rom.values()):
            raise ValueError(f"{key}: invalid z order or joint range")
        self.origin = tuple(round(x*SIZE/basis) for x in skin["waist"])
        self.span = round(skin["shoulder_span"]*SIZE/basis)
        self.drop = round(skin.get("front_drop",0)*SIZE/basis) if view=="front" else 0
        self.anchors = {}
        for name,xy in skin.items():
            if name.startswith("axial_") or name in ("shoulder_span","front_drop"):
                continue
            if len(xy)!=2 or not all(0<=v<=basis for v in xy):
                raise ValueError(f"{key}: invalid {name} anchor")
            self.anchors[name] = tuple((v-o)/basis for v,o in zip(xy,skin["waist"]))
        self.lengths = {name:dist(self.anchors[a],self.anchors[b]) for name,(a,b) in data["segments"].items()}
        if min(self.lengths.values())<=0 or self.span<=0:
            raise ValueError(f"{key}: degenerate limb")

    def point(self,role):
        return tuple(round(o+v*SIZE) for o,v in zip(self.origin,self.anchors[role]))

    def segment(self,name):
        return self.lengths[name]*SIZE
