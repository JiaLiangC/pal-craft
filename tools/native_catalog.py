"""Read native clip metadata for original Pal-Craft build-only costumes.

No native sprite, animation payload or keyframe track is exported. Numeric
attachment origins and frame ranges identify the sockets an original picture
must fit. World, UI and gallery use a single generated table.
"""
from functools import lru_cache
from pathlib import Path
from zipfile import ZipFile
import json
import os
import subprocess
import sys

from vanilla_skin import Build, DEFAULT_DST, ROOT, animations

ART = ROOT / "art_raw/pets"
CATALOG = ROOT / "scripts/palcraft/native_catalog.lua"
DST = Path(os.environ.get("DST_DIR", DEFAULT_DST))
ARCHIVES = DST / "data/anim"
NATIVE_OVERRIDE = {"beefalo", "hound", "firehound", "icehound", "frostfirehound"}
# Existing beefalo and hound skins use their own build-only override pipeline.
ACTIVE_SKINS = ("bee", "pigman")
INSERT_BANKS = {"pigman": "pc_pigman_chop_anim"}
BASE = {"moonmoth": "moonmoth_lunar", "cave_bat": "cave_bat_shadow",
        "saladmander": "saladmander_lunar", "shadow_monkey": "shadow_monkey",
        "frostfirehound": "frostfire_hound_base"}
ALIAS = {"forest_foreman": "pigman_foreman", "holy_honey_healer": "bee_medic",
         "caravan_leader": "beefalo_caravan", "pack_leader": "hound_alpha",
         "hearth_chef": "firehound_chef", "frost_inspector": "icehound_warden"}
FACINGS = {"butterfly":2, "moonmoth":2, "crow":2, "cave_bat":6, "lavae":6, "otter":6, "shadow_monkey":6}
HIDDEN = {
    "pigman":["HAT","ARM_carry_up","ARM_carry","ARM_ carry_up"],
    "bunnyman":["hat","ARM_carry","HAIR_HAT"],
    "tallbird":["beakfull"], "lightninggoat":["fx"], "rabbit":["antler"],
}
# Heights in drawing units, not physics scales. Flight-cycle roots include altitude.
HEIGHT = dict(bee=125, bunnyman=302, catcoon=168, cave_bat=172, crow=128,
              grassgekko=128, lavae=144, leif=490, lightninggoat=326, mole=93,
              moonmoth=125, otter=205, penguin=217, pigman=278, rabbit=132,
              rocky=324, rook=408, saladmander=152, shadow_monkey=203,
              spider_warrior=159, tallbird=336, butterfly=270)
# Socket contact in the native action, including any queued prelude.
STRIKES = dict(bee=15, bunnyman=13, catcoon=16, cave_bat=10, lavae=21, leif=25,
               lightninggoat=12, otter=15, penguin=15, pigman=13, rocky=25,
               rook=11, saladmander=22, shadow_monkey=17, spider_warrior=19, tallbird=12)
WORK = {
    "pigman":{"pick":"pig_pickup"}, "bunnyman":{"pick":"pig_pickup"},
    "otter":{"pick":"pickup"}, "crow":{"pick":"peck","work":"peck","haul":"peck"},
    "mole":{"dig":"action","mine":"action","pick":"action","work":"action"},
    "catcoon":{"pick":"action","work":"action"}, "tallbird":{"pick":"steal"},
    "bee":{"tend":"land","work":"land"}, "butterfly":{"tend":"land","work":"land"},
    "moonmoth":{"tend":"land","work":"land"}, "rabbit":{"pick":"rabbit_eat_loop"},
}
# The native running cycle itself is also the locomotion used to carry a load.
# Hand-off actions with a distinct tool interaction retain the custom clip.

@lru_cache(maxsize=1)
def species():
    lua = """
package.path = "scripts/?.lua;./?.lua;" .. package.path
local s = require("palcraft/species")
local out = {}
for _,id in ipairs(s.Ordered) do
    local d = s.Get(id)
    out[id] = {bank=d.bank, build=d.build, assets=d.assets, forms=d.forms,
               moves={idle=d.idle,walk=d.walk,run=d.run,attack=d.attack}}
end
io.write(require("tools/sim/json").encode(out))
"""
    return json.loads(subprocess.check_output([os.environ.get("LUA","lua"),"-e",lua],cwd=ROOT))


def artwork(key, form=None):
    if not form:
        return BASE.get(key, key + "_base")
    if form == "shiny":
        if key in ("pigman","bee"):
            return "pigman_foreman_shiny" if key=="pigman" else "bee_medic_shiny"
        return "shiny_" + key
    return ALIAS.get(form, "evo_" + key + "_" + form)


def skin_name(key, form=None):
    return "pc_" + key + ("_" + form if form else "") + "_skin"


def costumes(key):
    for variant in [None, "shiny"]+[f["id"] for f in species()[key]["forms"]]:
        yield skin_name(key,variant), artwork(key,variant)


@lru_cache(maxsize=4)
def sockets(key):
    with ZipFile(ARCHIVES/(species()[key]["build"]+".zip")) as source:
        return Build(source.read("build.bin"))


@lru_cache(maxsize=5)
def bank_tracks(key):
    tracks = {}
    archives = []
    for source in species()[key]["assets"]:
        path = ARCHIVES / (source + ".zip")
        with ZipFile(path) as z:
            if "anim.bin" not in z.namelist():
                continue
        archives.append(source)
        for name, mask, fps, poses in animations(path):
            tracks.setdefault(name, {}).setdefault(mask,(fps,poses))
    return tracks, archives


def view(tracks, name, facing=1):
    variants = tracks[name]
    return next((pose for mask,pose in variants.items() if mask & facing),next(iter(variants.values())))


def routed(key):
    tracks, _ = bank_tracks(key)
    row = species()[key]
    choices = {k:v for k,v in row["moves"].items() if k != "attack" or key in STRIKES}
    if key in {"butterfly","moonmoth"}: choices["hit"] = "evade"
    for verb in ("hit","death","sleep_pre","sleep_loop","sleep_pst","frozen","frozen_loop_pst"):
        if verb in tracks:
            choices[verb] = verb
    for action in ("eat","eat_loop","rabbit_eat_loop","eat_rock_loop","peck","action","eat_none"):
        if action in tracks:
            choices["eat"] = action
            break
    choices.update(WORK.get(key,{}))
    if key == "bee":
        choices.update(cast="atk", guard="evade")
    clips = {}
    for verb,name in choices.items():
        fps, poses = view(tracks,name)
        info = {"name":name,"frames":len(poses),"fps":int(fps)}
        if verb in ("walk","run"):
            stem = name.removesuffix("_loop")
            if stem + "_pre" in tracks and stem != "fly":
                info["enter"] = stem + "_pre"
            for suffix in ("_pst","_post"):
                if stem + suffix in tracks:
                    info["leave"] = stem + suffix
                    break
            info["speed"] = 2 if verb=="walk" else 6
        elif verb == "attack":
            if name+"_pre" in tracks:
                pre = name + "_pre"
                info.update(pre=pre, preframes=len(view(tracks,pre)[1]))
                info["frames"] += info["preframes"]
            info["impact"] = min(info["frames"]-1,STRIKES[key])
        elif key == "bee" and verb in ("cast", "guard"):
            info["impact"] = STRIKES[key] if verb == "cast" else len(poses)//2
        elif verb in WORK.get(key,{}):
            info["impact"] = max(1,int(.52*len(poses)))
        clips[verb]=info
    return clips


def definition(key, metrics=None, inserts=None):
    tracks, assets = bank_tracks(key)
    clips = routed(key)
    variants = species()[key]["forms"]
    row = dict(bank=species()[key]["bank"],facings=FACINGS.get(key,4),assets=assets,hide=HIDDEN.get(key,[]),
               skin=skin_name(key),forms={f["id"]:skin_name(key,f["id"]) for f in variants},
               shiny=skin_name(key,"shiny"))
    if metrics is None:
        # A planning estimate is never published to the runtime.
        _,poses = view(tracks,clips["idle"]["name"])
        x,y,w,h = poses[0][0]
        bounds = dict(width=w,height=h,center=x,bottom=y+h/2)
    else:
        bounds = metrics.copy()
        if not bounds.get("height") or not bounds.get("width"):
            raise ValueError(f"{key}: missing visible skin geometry")
    if inserts:
        row["assets"] = [*assets, INSERT_BANKS[key]]
        row["inserts"] = inserts
    bounds["scale"] = round(HEIGHT[key]/max(1,bounds["height"]),5)
    row.update(bounds,clips=clips)
    return row


def lua_value(v):
    if isinstance(v,dict):
        return "{" + ", ".join(f"{k}={lua_value(m)}" for k,m in v.items()) + "}"
    if isinstance(v,list): return "{"+", ".join(map(lua_value,v))+"}"
    if isinstance(v,str): return json.dumps(v)
    return str(round(v,4)) if isinstance(v,float) else str(v)


def export_catalog(published, root):
    """Export isolated legacy candidates, never the shared runtime catalogue."""
    if (root / CATALOG.relative_to(ROOT)).resolve() == CATALOG.resolve():
        raise ValueError("Use the project outfit compiler, not the archived whole-body catalogue")
    lines = ["-- Generated by tools/build_native_skins.py. Build-only skins, game-owned animation banks.",
             "-- Frame counts include the prelude. No animation curves or pixel data here.", "return {"]
    for key, (metrics, inserts) in sorted(published.items()):
        if metrics is None or key not in species().keys() - NATIVE_OVERRIDE:
            raise ValueError(f"{key}: not a compiled native skin")
        assets = {name for name, _ in costumes(key)}
        if not inserts.keys() <= assets or bool(inserts) != (key in INSERT_BANKS):
            raise ValueError(f"{key}: incomplete insert registration")
        if inserts:
            assets.add(INSERT_BANKS[key])
        for name in assets:
            path = root / "anim" / (name + ".zip")
            if not path.is_file() or not path.stat().st_size:
                raise ValueError(f"Cannot register missing asset: {path}")
        row = definition(key, metrics, inserts)
        clips = row.pop("clips")
        lines.append(f"    {key} = {{")
        lines.extend(f"        {k} = {lua_value(v)}," for k,v in row.items())
        lines.append("        clips = {")
        lines.extend(f"            {k} = {lua_value(v)}," for k,v in clips.items())
        lines.extend(["        },","    },"])
    path = root / CATALOG.relative_to(ROOT)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join([*lines,"}",""]),encoding="utf-8")
    return path


if __name__ == "__main__":
    if sys.argv[1:] != ["--layout-only"]:
        raise SystemExit("Use build_native_skins.py for complete compilation or --layout-only for a first pass")
    print(json.dumps({key: definition(key) for key in sorted(species().keys()-NATIVE_OVERRIDE)},
                     indent=2, sort_keys=True))
