"""Validated, versioned motion direction. Data only: no expressions or code."""
from functools import cache
import json
from math import isfinite
from pathlib import Path

from .catalog import FAMILY, FAMILIES, timing
from .mechanics import Path as Curve

DEFAULT = Path(__file__).with_name("scripts") / "motion.json"
PRESETS = DEFAULT.with_name("presets.json")
BOUNDS = {
    "anticipation_ratio": (.1,.95), "snap_frames": (1,5), "snap_strength": (0,1),
    "timing_power": (1,6), "squash_intensity": (0,.25), "acceleration_mix": (0,1),
    "shear": (-.22,.22), "overlap_delay_frames": (0,6), "overlap_degrees": (0,25),
    "overshoot": (0,.16), "overshoot_damping": (.15,2.5), "overshoot_frequency": (.2,2.3),
    "3d_depth_scale": (1,1.4), "depth_yaw": (0,35), "z_bias": (0,3),
    "cycles": (1,6), "lock_frames": (0,8),
    "hitstop_frames": (0,4), "body_share": (0,.45), "torso_ratio": (.5,.95),
    "bounce_y": (.5,3), "sway_degrees": (0,12),
    "arm_width": (.45,1.2), "forearm_width": (.45,1.2),
}
INTEGERS = {"cycles","snap_frames","lock_frames","hitstop_frames"}
ACTIONS = set().union(*(timing(k) for k in FAMILY))


def _dict(obj, path, allowed=None, required=()):
    if type(obj) is not dict:
        raise ValueError(f"{path}: object required")
    unknown = obj.keys()-allowed if allowed is not None else set()
    missing = set(required)-obj.keys()
    if missing or unknown:
        raise ValueError(f"{path}: missing {sorted(missing)}, unknown {sorted(unknown)}")
    return obj


def _number(x, path, lo, hi):
    if type(x) not in (int,float) or not lo <= x <= hi or not isfinite(x):
        raise ValueError(f"{path}: expected {lo}..{hi}")


def _unique(pairs):
    result = {}
    for key,value in pairs:
        if key in result:
            raise ValueError(f"duplicate key {key}")
        result[key] = value
    return result


class Script:
    def __init__(self, data, *, preset=None, take=None, woodcut=None):
        keys = {"version","enabled","defaults","poses","actions","families","species"}
        _dict(data,"$",keys|{"note"},keys)
        if type(data["version"]) is not int or data["version"] != 1:
            raise ValueError("$.version: expected 1")
        enabled = data["enabled"]
        if not isinstance(enabled,list) or any(not isinstance(k,str) or k not in FAMILY for k in enabled):
            raise ValueError("$.enabled: expected a list of species IDs")
        if len(set(enabled))!=len(enabled):
            raise ValueError("$.enabled: duplicate species")
        self.enabled = frozenset(enabled)
        self.preset = _read(preset or PRESETS)
        self.stroke = None
        if woodcut is not None:
            from .woodcut import load_script as load_stroke
            self.stroke = load_stroke(woodcut)
        if preset is not None:
            from .playback import solve
            solve({"presets": self.preset, "clips": []})
        self.take = None
        if take is not None:
            from .take import load_take
            self.take = load_take(take)
        self.curves, self.peak = {}, {}
        for name,pose in _dict(data["poses"],"$.poses").items():
            path = "$.poses."+name
            _dict(pose,path,{"peak","keys"},{"keys"})
            peak = pose.get("peak",.30)
            _number(peak,path+".peak",.05,.47)
            rows = pose["keys"]
            if not isinstance(rows,list) or not 2<=len(rows)<=64:
                raise ValueError(f"{path}.keys: need 2 to 64 keys")
            for i,row in enumerate(rows):
                if not isinstance(row,list) or len(row)!=5:
                    raise ValueError(f"{path}.keys[{i}]: [phase,stretch,shear,depth,follow]")
                for j,x in enumerate(row):
                    _number(x,f"{path}.keys[{i}][{j}]",-1 if j else 0,1)
                if (i==0 and row[0]!=0) or (i and row[0]<=rows[i-1][0]) or row[0]>=1:
                    raise ValueError(f"{path}.keys[{i}]: start at 0 and increase strictly before 1")
            self.curves[name] = Curve(*rows,period=1)
            self.peak[name] = peak
        self.base = _dict(data["defaults"],"$.defaults",BOUNDS.keys(),BOUNDS.keys())
        self._params(self.base,"$.defaults")
        self.actions = _dict(data["actions"],"$.actions",ACTIONS)
        for action,values in self.actions.items():
            self._params(values,"$.actions."+action,required={"pose"})
        self.families = _dict(data["families"],"$.families",FAMILIES.keys(),FAMILIES.keys())
        for group,desc in self.families.items():
            path = "$.families."+group
            _dict(desc,path,{"depth","follow","actions"},{"depth","follow"})
            if type(desc["depth"]) is not list or not all(isinstance(k,str) and k for k in desc["depth"]):
                raise ValueError(path+".depth: expected bone names")
            for bone,ratio in _dict(desc["follow"],path+".follow").items():
                _number(ratio,path+".follow."+bone,-1,1)
            for action,values in _dict(desc.get("actions",{}),path+".actions",self.actions.keys()).items():
                self._params(values,path+".actions."+action)
        self.species = _dict(data["species"],"$.species",FAMILY.keys())
        for kind,entries in self.species.items():
            path = "$.species."+kind
            for action,values in _dict(entries,path,(self.actions.keys()&timing(kind).keys())|{"defaults"}).items():
                self._params(values,path+"."+action)
        for kind in self.enabled:
            for action,(count,_) in timing(kind).items():
                config = self.resolve(kind,action)
                if not config:
                    continue
                if action in ("walk","run","idle") and config["snap_strength"]:
                    raise ValueError(f"{kind}/{action}: cannot warp a planted gait or idle")
                if config["lock_frames"]>=count//2 or config["snap_frames"]>=count//2:
                    raise ValueError(f"{kind}/{action}: invalid exposure window")

    def _params(self, values, path, required=()):
        for key,x in _dict(values,path,BOUNDS.keys()|{"pose"},required).items():
            if key=="pose":
                if not isinstance(x,str) or x not in self.curves:
                    raise ValueError(path+".pose: unknown key sequence")
            else:
                _number(x,path+"."+key,*BOUNDS[key])
                if key in INTEGERS and type(x) is not int:
                    raise ValueError(f"{path}.{key}: integer required")

    def resolve(self, kind, action):
        if kind not in self.enabled or action not in self.actions:
            return {}
        family = self.families[FAMILY[kind]]
        return {**self.base,**self.actions[action],**family.get("actions",{}).get(action,{}),
                **self.species.get(kind,{}).get("defaults",{}),
                **self.species.get(kind,{}).get(action,{})}


def _read(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf8"),object_pairs_hook=_unique)
    except (OSError,ValueError) as exc:
        raise ValueError(f"{path}: {exc}") from exc


def load_script(path=None, *, preset=None, take=None, woodcut=None):
    return Script(_read(path or DEFAULT),preset=preset,take=take,woodcut=woodcut)


@cache
def default_script():
    return load_script()
