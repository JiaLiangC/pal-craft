"""Original native 40 FPS FX: generate, compile, validate, and preview.

python3 tools/build_fx.py --generate --preview /srv/pal-craft-preview/game-review
Image generation is opt-in; ordinary builds are entirely offline.
"""
import argparse
from hashlib import sha256
from concurrent.futures import ThreadPoolExecutor
import json
import re
from math import cos, sin, pi, isfinite
from pathlib import Path
from random import Random
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFilter

from build_world import ident
from dxt5 import validate_assets as validate_legacy, validate_ktex, decode_ktex
from petanim.encoder import encode

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "tools/art/fx-40fps.json"
FPS = 40.0
ELEMENTS = ("fire", "ice", "bolt", "shadow", "lunar", "heal")
SCATTER_LENGTHS = dict(burst1=44, burst2=38, fall=80, fountain=36, vortex=60,
                       orbit_pre=16, orbit_loop=80, orbit_pst=24,
                       work_chips=28, work_chips_light=28, work_shards=32, soil_clods=28,
                       water_drop=28, watering=28, side_sparks=12, handoff=12, trail=16,
                       smoke_drift=112, steam_drift=96, snow_fall=80, pollen=80)
SCATTER_COUNTS = dict.fromkeys(SCATTER_LENGTHS, 6)
SCATTER_COUNTS.update(work_chips=4, work_chips_light=2, work_shards=4, soil_clods=3,
                      water_drop=5, watering=3, side_sparks=4, handoff=1, trail=2,
                      smoke_drift=3, steam_drift=3, snow_fall=5, pollen=3)
DIRECTIONAL_CLIPS = ("work_chips", "work_chips_light", "work_shards", "side_sparks", "burst2", "trail")
SCATTER_BASE_LENGTHS = dict(SCATTER_LENGTHS)
for _clip in DIRECTIONAL_CLIPS:
    for _direction in range(8):
        SCATTER_LENGTHS[f"{_clip}_d{_direction}"] = SCATTER_LENGTHS[_clip]
        SCATTER_COUNTS[f"{_clip}_d{_direction}"] = SCATTER_COUNTS[_clip]
GROUND_LENGTHS = dict(shock=48, rune_pre=16, rune_loop=80, rune_pst=24, crack=60, ripple=64)
MAIN_LENGTHS = dict(slash=24, burst=40, fire=64, ice=64, bolt=40, shadow=64, lunar=72, heal=80)
RITUAL_LENGTHS = dict(burst=80, capture=80, release=80, evolve=128, rift=96)
ALPHA_TIERS = 16
SOFT_ALPHA_TIERS = 16
ALPHA_CAPS = dict(slash=.62, burst=.58, fire=.60, ice=.56, bolt=.62,
                  shadow=.50, lunar=.52, heal=.30, ground=.50, ritual=.52, scatter=.60)
# Rise, final dissolve, peak opacity. Work particles retain their original recipe.
MAIN_PROFILES = dict(slash=(.025, .48, .62), burst=(.04, .82, .58),
                     fire=(.16, 1.15, .60), ice=(.10, 1.25, .56), bolt=(.06, .86, .62),
                     shadow=(.30, 1.10, .50), lunar=(.35, 1.20, .52), heal=(.45, .90, .30))
CEL_COUNTS = dict(pc_fx_scatter=3, pc_fx_ground=5, pc_fx_slash=8, pc_fx_burst=8,
                  pc_fx_ritual=4, pc_fx_proj=4)
CEL_COUNTS.update({"pc_fx_"+s: 3 for s in ELEMENTS})
SCATTER = tuple(SCATTER_LENGTHS)
SYMBOLS = {"pc_fx_slash": "fx_slash", "pc_fx_burst": "fx_burst",
           "pc_fx_ground": "fx_ground", "pc_fx_scatter": "fx_particle"}
SYMBOLS.update({"pc_fx_"+s: "fx_"+s for s in ELEMENTS})
SYMBOLS.update(pc_fx_proj="fx_proj", pc_fx_ritual="fx_ritual")
PACKS = {"pc_fx_slash": ("build+anim", "pc_fx_slash"),
         "pc_fx_burst": ("build+anim", "pc_fx_burst"),
         "pc_fx_ground": ("build+anim", "pc_fx_ground"),
         "pc_fx_scatter_anim": ("anim_only", "pc_fx_scatter")}
PACKS.update({"pc_fx_slash_" + s: ("build_only", "pc_fx_slash") for s in ("shadow", "lunar")})
PACKS.update({"pc_fx_" + s: ("build+anim", "pc_fx_"+s) for s in ELEMENTS})
PACKS.update({"pc_fx_ground_" + s: ("build_only", "pc_fx_ground") for s in ELEMENTS})
PACKS.update({"pc_fx_" + s: ("build_only", "pc_fx_scatter")
              for s in ("chips", "shards", "petal", "ember", "frost", "splash", "shadow_wisp", "spark")})
PACKS.update({"pc_fx_proj": ("build+anim", "pc_fx_proj"),
              "pc_fx_ritual": ("build+anim", "pc_fx_ritual")})
PACKS.update({"pc_fx_proj_"+s: ("build_only", "pc_fx_proj") for s in ELEMENTS if s != "heal"})
PACKS.update({"pc_fx_ritual_"+s: ("build_only", "pc_fx_ritual") for s in ("shadow", "lunar")})
PACKS["pc_fx_shards_lunar"] = ("build_only", "pc_fx_scatter")


def pack_size(name):
    bank = PACKS[name][1]
    if bank == "pc_fx_proj": return 160
    if bank == "pc_fx_ritual": return 224
    if bank == "pc_fx_ground" or bank in {"pc_fx_" + s for s in ELEMENTS}:
        return 224
    return 128 if bank == "pc_fx_scatter" else 192


def manifest():
    return json.loads(MANIFEST.read_text(encoding="utf8"))


def generate(jobs):
    cli = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
    def run(item):
        subprocess.run([sys.executable, str(cli), "batch", "--manifest", str(MANIFEST),
                        "--out-dir", str(ROOT / "art_raw"), "--only", item["id"],
                        "--skip-existing"], check=True)
    items = [it for it in manifest()["items"] if not (ROOT/"art_raw"/it["out"]).exists()]
    # References must exist before the edit requests begin.
    for has_refs in (False, True):
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            list(pool.map(run, [it for it in items if bool(it.get("refs")) == has_refs]))
        register_sources(ROOT/"art_raw", {it["id"] for it in items if bool(it.get("refs")) == has_refs})


def cell_metrics(im):
    alpha = im.getchannel("A")
    box = alpha.point(lambda a: 255 if a >= 24 else 0).getbbox()
    return {"bbox": box, "transparent": alpha.histogram()[0]/(im.width*im.height),
            "margin": min(box[0], box[1], im.width-box[2], im.height-box[3]) if box else 0}


def grid_cuts(image, axis, cells):
    """Find genuine transparent gutters, never slice an ink stroke at a guessed grid."""
    alpha = image.getchannel("A").point(lambda a: 255 if a >= 24 else 0)
    cuts = [0]
    for n in range(1,cells):
        gaps = []
        for pos in range(n*256-64,n*256+65):
            band = alpha.crop((pos,0,pos+1,image.height) if axis == 0 else (0,pos,image.width,pos+1))
            if not band.getbbox():
                if gaps and gaps[-1][-1] == pos-1: gaps[-1].append(pos)
                else: gaps.append([pos])
        gaps = [g for g in gaps if len(g) >= 3]
        if not gaps: raise ValueError(f"No transparent gutter near {axis}:{n*256}")
        gap = min(gaps,key=lambda g: abs((g[0]+g[-1])/2-n*256))
        cuts.append((gap[0]+gap[-1])//2)
    return cuts+[image.width if axis == 0 else image.height]


def register_sources(raw, only=None):
    """Re-register generated art only; preserves hand-drawn shapes and temporal sizes."""
    for item in manifest()["items"]:
        if only is not None and item["id"] not in only: continue
        if item["symbol"] not in {"fx_ground", "fx_proj", "fx_ritual", "fx_particle",*("fx_"+s for s in ELEMENTS)}: continue
        path = raw/item["out"]
        with Image.open(path) as source:
            image = source.convert("RGBA")
        cols,rows = item["grid"]
        xs,ys = grid_cuts(image,0,cols),grid_cuts(image,1,rows)
        sprites = []
        for y in range(rows):
            for x in range(cols):
                cell = image.crop((xs[x],ys[y],xs[x+1],ys[y+1]))
                cell.putalpha(cell.getchannel("A").point(lambda a: a if a > 8 else 0))
                box = cell.getchannel("A").getbbox()
                if not box: raise ValueError(f"Empty generated cell: {path} {x,y}")
                if min(box[0],box[1],cell.width-box[2],cell.height-box[3]) == 0:
                    raise ValueError(f"Ink crosses source gutter or outer edge: {path} {x,y}")
                sprites.append(cell.crop(box))
        margin = item.get("margin", 24)
        ratio = min(1,(256-2*margin)/max(max(im.size) for im in sprites))
        sheet = Image.new("RGBA",(cols*256,rows*256))
        for n,im in enumerate(sprites):
            if ratio < 1: im = im.resize(tuple(max(1,round(s*ratio)) for s in im.size),Image.Resampling.LANCZOS)
            x = n%cols*256+(256-im.width)//2
            centered = item["symbol"] in {"fx_ground", "fx_proj", "fx_particle"}
            y = n//cols*256+((256-im.height)//2 if centered else 224-im.height)
            sheet.paste(im,(x,y))
        sheet.save(path)
        print(f"Registered {path.name}: {cols}x{rows}, uniform scale {ratio:.4f}, transparent gutters")


def source_images(raw):
    images = {}
    for item in manifest()["items"]:
        with Image.open(raw / item["out"]) as source:
            if source.mode != "RGBA":
                raise ValueError(f"Expected transparent RGBA: {item['out']}")
            cols, rows = item["grid"]
            expected = (cols * 256, rows * 256)
            if source.size != expected:
                raise ValueError(f"Expected fixed {expected} sheet: {item['out']}")
            size = pack_size("pc_" + item["id"])
            frames = []
            for y in range(rows):
                for x in range(cols):
                    im = source.crop((x*256, y*256, (x+1)*256, (y+1)*256))
                    metrics = cell_metrics(im)
                    if not metrics["bbox"] or metrics["transparent"] < .25:
                        raise ValueError(f"Invisible or non-transparent FX cell: {item['id']} {x,y}")
                    if metrics["margin"] < 4:
                        raise ValueError(f"Clipped FX cell or grid border: {item['id']} {x,y}: {metrics}")
                    # Fixed canvas registration is shared across every build_only skin.
                    frames.append(im.resize((size, size), Image.Resampling.LANCZOS))
            bank = PACKS["pc_"+item["id"]][1]
            if bank in {"pc_fx_"+s for s in ELEMENTS} or bank in ("pc_fx_ritual", "pc_fx_scatter"):
                frames = woodcut_cels(bank, size, item["id"])
            elif bank == "pc_fx_ground":
                frames += woodcut_cels(bank, size, item["id"])
            if bank != "pc_fx_proj":
                frames = alpha_variants(frames, ALPHA_CAPS[bank.removeprefix("pc_fx_")],
                                        ALPHA_TIERS if bank == "pc_fx_scatter" else SOFT_ALPHA_TIERS)
            images["pc_" + item["id"]] = {item["symbol"]: frames}
    images["pc_fx_shards_lunar"] = {"fx_particle": alpha_variants(
        woodcut_cels("pc_fx_scatter",128,"fx_shards_lunar"),.6)}
    return images


def woodcut_cels(bank, size, variant):
    """Crisp ink silhouettes, authored here instead of distorting pillar source art."""
    palettes = dict(fire=(239, 116, 42), ice=(153, 216, 228), bolt=(247, 221, 114),
                    shadow=(86, 65, 100), lunar=(190, 228, 222), heal=(151, 193, 122))
    kind = bank.removeprefix("pc_fx_")
    if kind == "scatter": kind = variant.removeprefix("fx_")
    colour = next((v for k, v in palettes.items() if k in variant), palettes.get(kind, (219, 177, 87)))
    ink, pale = (43, 42, 38, 235), tuple(min(255, c+35) for c in colour)+(240,)
    fill = colour+(230,)
    if kind == "ritual":
        ink, pale = (117, 92, 49, 140), (247, 224, 173, 205)
        fill = colour+(210,)
    cels = []
    for cel in range(2 if kind == "ground" else 4 if kind == "ritual" else 3):
        im = Image.new("RGBA", (672, 672))
        draw = ImageDraw.Draw(im)
        def line(points, colour=fill, width=2):
            draw.line([(round((112+x)*3), round((112+y)*3)) for x, y in points],
                      fill=colour, width=width*3, joint="curve")
        def poly(points, colour=fill):
            xy = [(round((112+x)*3), round((112+y)*3)) for x, y in points]
            draw.polygon(xy, fill=colour)
            draw.line(xy+[xy[0]], fill=ink, width=3, joint="curve")
        def ring(radius, ry=1, sides=48, width=3, phase=0):
            line([(radius*cos(2*pi*i/sides+phase), radius*ry*sin(2*pi*i/sides+phase))
                  for i in range(sides+1)], fill, width)
        if kind == "ground":
            if cel == 0:
                for i in range(8):
                    a = i*pi/4+.12
                    crack=[(12*cos(a),12*sin(a)), (38*cos(a+.08),38*sin(a+.08)),
                           (61*cos(a-.04),61*sin(a-.04)), (85*cos(a),85*sin(a))]
                    line(crack, ink, 5)
                    line(crack, fill, 2)
                    line([(40*cos(a),40*sin(a)), (57*cos(a+.15),57*sin(a+.15))], fill, 2)
            else:
                if variant == "fx_ground": fill = (133, 176, 184, 205)
                ring(77, width=2)
                for a in (.2, 2.5, 4.6):
                    line([(88*cos(a+t*.01),88*sin(a+t*.01)) for t in range(28)], pale, 2)
        elif kind == "chips":
            poly([(-46,9),(-31,-7),(13,-10),(47,-2),(27,10),(-16,14)], (187,135,74,240))
            for x in (-28,-6,17): line([(x,4),(x+14,-2)], ink, 2)
        elif kind in ("shards", "frost", "shards_lunar"):
            material = (153,207,222,245) if kind == "frost" else (191,210,167,245) if kind == "shards_lunar" else (139,133,117,245)
            points = [(-37,18),(-24,-20),(5,-35),(38,-6),(20,28),(-6,33)] if kind == "shards" else [(-22,24),(-13,-36),(4,-49),(25,14),(7,40)]
            poly(points,material)
            line([(-11,15),(3,-27),(13,12)], pale if kind != "shards" else ink, 2)
            if kind == "shards_lunar": line([(-12,4),(7,-6),(19,7)], ink, 3)
        elif kind == "splash":
            poly([(-11,13),(-12,-1),(-3,-30),(2,-42),(12,-7),(13,12),(5,23),(-4,22)],(120,178,192,240))
            line([(-5,10),(-3,-8)],(203,225,217,240),3)
        elif kind == "spark":
            poly([(-58,0),(-9,-4),(22,-12),(9,-2),(61,0),(8,3),(-20,12),(-11,3)],(231,210,139,245))
        elif kind == "ember":
            poly([(-32,7),(-9,-5),(28,-13),(14,4),(-3,12)],(232,135,57,240))
            line([(-13,5),(13,-3)],(250,206,119,240),2)
        elif kind == "petal":
            poly([(-24,7),(-17,-14),(3,-20),(25,-6),(10,18),(-9,22)],(174,195,133,220))
            line([(-13,13),(10,-8)],ink,2)
        elif kind == "shadow_wisp":
            line([(-46,10),(-28,-7),(-8,-13),(11,-8),(30,7),(46,-2)],(168,165,152,200),12)
            line([(-35,9),(-15,-2),(10,4),(32,13)],(96,100,96,160),4)
        elif kind == "fire":
            if cel == 0:
                poly([(-95,18),(-84,-8),(-68,1),(-57,-24),(-43,-10),(-23,-35),(-24,-9),
                      (0,-28),(13,-11),(39,-31),(31,-4),(64,-15),(91,4),(73,22),(31,29),(-21,22)])
                line([(-83,16),(-57,3),(-35,11),(-9,-9),(16,9),(43,0),(69,10)], pale, 5)
                for x in range(-70, 72, 19): line([(x,17),(x+9,11)], ink, 2)
            elif cel == 1:
                poly([(-15,3),(-3,-5),(7,-2),(18,-8),(8,4),(-5,8)])
            else:
                line([(-44,14),(-29,1),(-7,6),(10,-11),(29,-5),(43,-16)], fill, 5)
        elif kind == "ice":
            if cel == 0:
                for i in range(8):
                    a = i*pi/4
                    points = [(r*cos(a+b), r*.5*sin(a+b)) for r,b in ((19,-.15),(68,-.09),(91,0),(58,.1),(22,.18))]
                    poly(points)
                    line([(28*cos(a),14*sin(a)),(78*cos(a),39*sin(a))], pale, 2)
            elif cel == 1:
                ring(80, .56, sides=12, width=3)
                ring(61, .56, sides=12, width=1)
            else: poly([(-4,0),(0,-12),(5,-2),(1,12)])
        elif kind == "bolt":
            if cel == 0:
                poly([(-13,-98),(9,-98),(-5,-57),(13,-57),(-11,-12),(7,-15),(-3,50),
                      (-19,13),(-7,9),(-25,7),(-7,-37),(-23,-35)])
                line([(1,-92),(-10,-49),(2,-49),(-14,-5),(-3,-1),(-8,36)], pale, 3)
            elif cel == 1:
                line([(-96,12),(-66,-6),(-44,6),(-15,-9),(0,0),(22,7),(41,-8),(63,8),(95,-2)], ink, 6)
                line([(-96,12),(-66,-6),(-44,6),(-15,-9),(0,0),(22,7),(41,-8),(63,8),(95,-2)], pale, 3)
            else:
                for a in range(6):
                    t=a*pi/3
                    line([(12*cos(t),5*sin(t)),(39*cos(t+.1),16*sin(t+.1))], pale, 3)
        elif kind == "shadow":
            if cel == 0:
                for i in range(6):
                    a=i*pi/3
                    poly([(r*cos(a+b),r*.34*sin(a+b)) for r,b in
                          ((87,-.08),(65,-.3),(36,-.08),(9,.1),(28,.25),(58,.11))])
            elif cel == 1:
                ring(63, .35, width=7)
            else:
                poly([(-19,2),(-8,-6),(3,-1),(19,-8),(13,7),(0,5),(-10,9)])
        elif kind == "ritual":
            if cel == 0:
                ring(79, .46, width=2)
                ring(68, .46, width=1)
                for i in range(12):
                    a = i*pi/6
                    line([(71*cos(a),33*sin(a)),(78*cos(a),36*sin(a))], pale, 2)
            elif cel == 1:
                for radius, alpha in ((72, 48), (68, 98), (64, 170), (60, 80)):
                    fill = colour+(alpha,)
                    ring(radius, .48, width=4)
            elif cel == 2:
                poly([(-10,3),(-7,-8),(1,-12),(11,-3),(5,9),(-3,11)], pale)
            else:
                for radius, alpha in ((49, 30), (40, 48), (30, 65), (19, 80)):
                    aura = (244, 217, 164) if variant == "fx_ritual" else pale[:3]
                    fill = aura+(alpha,)
                    ring(radius, 1.4, sides=64, width=10)
        elif kind in ("lunar", "heal"):
            if cel == 0:
                ring(79, .65 if kind != "heal" else .48, sides=12 if kind != "heal" else 64, width=3)
                ring(66, .65 if kind != "heal" else .48, sides=12 if kind != "heal" else 64, width=1)
                if kind == "heal":
                    for i in range(8):
                        a=i*pi/4
                        x,y=74*cos(a),35*sin(a)
                        poly([(x-7,y),(x,y-5),(x+7,y),(x,y+5)])
            elif cel == 1:
                if kind == "heal": poly([(-7,0),(-2,-6),(5,-5),(7,0),(1,8)])
                else:
                    outer=[(36*cos(a*pi/24),36*sin(a*pi/24)) for a in range(8,41)]
                    inner=[(12+29*cos(a*pi/24),29*sin(a*pi/24)) for a in range(40,7,-1)]
                    poly(outer+inner)
            elif cel == 2:
                poly([(-13,0),(-3,-3),(0,-13),(3,-3),(13,0),(3,3),(0,13),(-3,3)])
            else:
                poly([(-10,-76),(7,-59),(-3,-20),(9,2),(-6,26),(5,61),(-9,77),(-17,30),(-8,3),(-19,-25)])
        if kind == "ritual" and cel in (1, 3):
            im = im.filter(ImageFilter.GaussianBlur(3))
        cels.append(im.resize((size,size), Image.Resampling.LANCZOS))
    return cels


def alpha_variants(originals, cap=1, tiers=ALPHA_TIERS):
    frames = []
    for tier in range(tiers):
        for im in originals:
            faded = im.copy()
            faded.putalpha(im.getchannel("A").point(lambda a: int(a*cap*tier/(tiers-1))))
            if not faded.getbbox():
                # Empty endpoints and sub-byte alpha tiers still need a native
                # canvas/quad; their encoded pixels remain truly transparent.
                faded.getbbox = lambda size=faded.size: (0, 0, *size)
            frames.append(faded)
    return frames


def smooth(t):
    t = max(0., min(1., t))
    return t*t*(3-2*t)


def envelope(t, duration, rise=.06, fade=.3, peak=1):
    return peak*smooth(t/rise)*(1-smooth((t-duration+fade)/fade))


def faded(symbol, cel, alpha, x, y, sx, sy=None, angle=0):
    bank = next(k for k, v in SYMBOLS.items() if v == symbol)
    cap = ALPHA_CAPS[bank.removeprefix("pc_fx_")]
    tiers = ALPHA_TIERS if bank == "pc_fx_scatter" else SOFT_ALPHA_TIERS
    tier = max(0, min(tiers-1, int(alpha/cap*(tiers-1)+1e-9)))
    return element(symbol, tier*CEL_COUNTS[bank]+cel, x, y, sx, sy, angle)


def element(symbol, index, x, y, sx, sy=None, angle=0):
    sy = sx if sy is None else sy
    return symbol, index, "fx", (cos(angle)*sx, sin(angle)*sx,
                                  -sin(angle)*sy, cos(angle)*sy, x, y)


def particle_specs():
    """Local seed: stable builds, no changes to gameplay or global randomness."""
    rng = Random(204040)
    return [dict(phase=2*pi*(i+rng.uniform(-.38,.38))/16,
                 t0=0 if i < 4 else rng.uniform(.015,.15), speed=rng.uniform(68,145),
                 size=rng.uniform(.32,.68), spin=rng.choice((-1,1))*rng.uniform(2.4,7.5),
                 depth=rng.uniform(.42,.88), sway=rng.uniform(7,21)) for i in range(16)]


def scatter_tracks():
    clips, specs = [], particle_specs()
    for clip, count in SCATTER_BASE_LENGTHS.items():
        frames = []
        duration = (count-1)/FPS
        for n in range(count):
            t = n/FPS
            u = t/duration
            frame = []
            for i, p in enumerate(specs[:SCATTER_COUNTS[clip]]):
                phase, base = p["phase"], p["size"]
                # Alpha never controls size. Fragment silhouettes stay legible
                # through the descending half of their ballistic flight.
                size, spin = base*.45, phase+p["spin"]*t
                alpha = envelope(t, duration, .05, duration*.35, .6)
                if clip.startswith("orbit"):
                    # Pre completes one fifth turn; pst starts at the same phase
                    # as the seamless two-second loop boundary.
                    phase_time = .4+t if clip == "orbit_loop" else .4*u if clip == "orbit_pre" else .4+t
                    angle = phase+pi*phase_time*(1 if i%2 else -1)
                    radius = 36+i%2*12
                    x = cos(angle)*radius
                    y = -12+sin(angle)*radius*.28
                    alpha = .32*(smooth(u) if clip == "orbit_pre" else 1-smooth(u) if clip == "orbit_pst" else 1)
                    spin = angle
                elif clip == "vortex":
                    angle = phase+u*pi*1.6
                    radius = (52-44*smooth(u))*p["depth"]
                    x, y = cos(angle)*radius, -8+sin(angle)*radius*.28
                    alpha = envelope(t, duration, .20, duration*.72, .44)
                elif clip in ("fall", "snow_fall", "pollen"):
                    x = cos(phase)*24+sin(u*pi*1.6+phase)*9
                    y = -48+u*(40+i*3)
                    size *= .7
                    alpha = envelope(t, duration, .3, 1.2 if clip == "fall" else .6,
                                     .24 if clip == "pollen" else .40 if clip == "fall" else .45)
                elif clip in ("smoke_drift", "steam_drift"):
                    x = -16+i*11+t*(9+i*2)
                    y = -8+sin(u*pi*2+phase)*4
                    size = base*(.58+.14*smooth(u))
                    alpha = envelope(t, duration, .55, .9, .18)
                elif clip in ("side_sparks", "trail", "handoff"):
                    x = (6+i*4)+(55+i*13)*(1-(1-u)**2) if clip != "handoff" else 0
                    y = (i-1.5)*4*u if clip != "handoff" else -5
                    size = .15 if clip == "handoff" else .16+base*.12
                    spin = (i-1.5)*.15
                    alpha = envelope(t, duration, .025, duration*.75, .6)
                    if clip == "trail": x, y, size = x*.2, y*.4, size*.6
                else:
                    outward = clip in ("work_shards", "water_drop", "watering", "fountain", "burst1", "soil_clods")
                    vx = (i-(SCATTER_COUNTS[clip]-1)/2)*(26 if clip == "work_shards" else 21) if outward else 38+i*16
                    vy, gravity, h0 = 38+i%3*8, 220, 7
                    if clip == "burst1": vy, h0 = 14+i%2*6, 4
                    elif clip == "soil_clods": vy, gravity, h0 = 23+i*4, 180, 3
                    elif clip in ("water_drop", "watering"): vy, gravity, h0 = 39+i%3*6, 240, 3
                    elif clip == "fountain": vy, gravity = 47+i%3*7, 230
                    # h in animation units, t in seconds. Positive image Y is down.
                    h = h0+vy*t-.5*gravity*t*t
                    x, y = vx*t, -h
                    if clip == "burst1":
                        # Skill fragments decelerate into a float; work chips keep
                        # their original short ballistic flight and gravity.
                        travel = .42*(1-(1-u)**2)
                        bearing = 2*pi*(i+.15)/SCATTER_COUNTS[clip]
                        x = cos(bearing)*(16+(42+i*5)*travel)
                        y = -(4+(14+i%2*6)*travel)+18*u*u+sin(bearing)*(8+(22+i*2)*travel)
                    elif clip == "burst2":
                        travel = .46*(1-(1-u)**2)
                        x, y = 8+i*8+vx*travel, -(7+vy*travel)+(i-2.5)*2+22*u*u
                    if clip in ("work_chips", "work_chips_light", "work_shards", "soil_clods"):
                        size = .16+base*.17
                    if clip == "watering": x, size = x*.5, size*.65
                if clip in ("burst1", "burst2"):
                    alpha = envelope(t, duration, .06, duration*.75, .54 if clip == "burst1" else .50)
                frame.append(faded("fx_particle", i%3, alpha, x, y, size, angle=spin))
            # Native ANIM elements are front-to-back; particles cross depth naturally.
            frame.sort(key=lambda row: row[3][5], reverse=True)
            frames.append(frame)
        clips.append((clip, 255, FPS, frames))
        if clip in DIRECTIONAL_CLIPS:
            for direction in range(8):
                angle = direction*pi/4
                c, s = cos(angle), sin(angle)
                oriented = []
                for frame in frames:
                    rows = []
                    for symbol,index,layer,(a,b,mc,d,x,y) in frame:
                        if clip in ("side_sparks", "trail"):
                            matrix = (c*a-s*b,s*a+c*b,c*mc-s*d,s*mc+c*d,c*x-s*y,s*x+c*y)
                        else:
                            # Project only travel onto the contact bearing; gravity
                            # remains vertically down even when the attacker faces away.
                            matrix = (a,b,mc,d,x*c,y+x*s*.45)
                        rows.append((symbol,index,layer,matrix))
                    oriented.append(rows)
                clips.append((f"{clip}_d{direction}",255,FPS,oriented))
    return clips


def ground_tracks():
    clips = []
    for clip,count in GROUND_LENGTHS.items():
        frames = []
        for n in range(count):
            t = n/(count if clip == "rune_loop" else count-1)
            seconds, duration = n/FPS, (count-1)/FPS
            if clip == "shock":
                radius = .35+1.15*(1-(1-t)**3)
                frame = [faded("fx_ground", 0, envelope(seconds,duration,.12,duration*.65,.48), 0,0,radius)]
            elif clip in ("crack", "ripple"):
                alpha = envelope(seconds,duration,.14 if clip == "crack" else .06,
                                 duration*.65 if clip == "crack" else .8,.46 if clip == "crack" else .28)
                radius = .72+.25*smooth(t) if clip == "crack" else .3+.85*smooth(t)
                frame = [faded("fx_ground",3 if clip == "crack" else 4,alpha,0,0,radius)]
                if clip == "crack":
                    frame.append(faded("fx_ground",0,alpha*.2,0,0,.5+.4*smooth(t)))
            else:
                gate = smooth(t) if clip == "rune_pre" else 1-smooth(t) if clip == "rune_pst" else 1
                # Gentle periodic rotation avoids a discontinuity at the loop seam.
                angle = .16*sin(2*pi*t)
                frame = [faded("fx_ground",1,.32*gate,0,0,1.05,angle=angle),
                         faded("fx_ground",2,.2*gate,0,0,.76,angle=-angle*1.6)]
            frames.append(frame)
        clips.append((clip,255,FPS,frames))
    return clips


def ritual_tracks():
    clips = []
    for clip, count in RITUAL_LENGTHS.items():
        frames = []
        duration = (count-1)/FPS
        for n in range(count):
            t, u = n/FPS, n/(count-1)
            if clip == "evolve":
                gather = sin(pi/2*min(1, t/.9))**2
                after = smooth((t-1.7)/(duration-1.7))
                ring_alpha = .36*gather*(1-after)
                halo_alpha = (.45*gather+.07*smooth((t-.9)/.8))*(1-after)
                aura_alpha = .52*smooth((t-.7)/.5)*(1-after)
                frame = [faded("fx_ritual",0,ring_alpha,0,-3,.48+.48*gather+.25*after),
                         faded("fx_ritual",1,halo_alpha,0,-10-38*gather-9*after,
                               .5+.3*gather+.45*after),
                         faded("fx_ritual",3,aura_alpha,0,-37,.62+.24*after,.75+.15*after)]
                for i in range(6):
                    drift = max(0, t-1.7)
                    angle = i*pi/3+drift*.32
                    radius = 39+drift*12
                    alpha = envelope(t-1.7,duration-1.7,.25,.9,.30)
                    frame.append(faded("fx_ritual",2,alpha,cos(angle)*radius,
                                       -27+sin(angle)*14-drift*(8+i),.14,angle=angle+.25*drift))
            else:
                alpha = envelope(t,duration,.4,duration*.60,.48)
                radius = 1.15-.9*smooth(u) if clip in ("capture","rift") else .45+.9*smooth(u)
                frame = [faded("fx_ritual",0,alpha,0,-3,radius,angle=.08*sin(pi*u)),
                         faded("fx_ritual",1,alpha*.85,0,-25-12*smooth(u),radius*.9)]
                if clip == "rift":
                    frame.append(faded("fx_ritual",3,alpha*.75,0,-35,.6-.2*smooth(u),.65))
                for i in range(6):
                    angle = i*pi/3+u*.8
                    radius = 80-65*smooth(u) if clip in ("capture","rift") else 14+65*smooth(u)
                    frame.append(faded("fx_ritual",2,alpha*.62,cos(angle)*radius,
                                       -18+sin(angle)*radius*.48,.18,angle=angle))
            frames.append(frame)
        clips.append((clip,255,FPS,frames))
    return clips


def tracks(bank):
    if bank == "pc_fx_scatter": return scatter_tracks()
    if bank == "pc_fx_ground": return ground_tracks()
    if bank == "pc_fx_proj":
        return [("flight",255,FPS,[[element("fx_proj",n,0,0,1)] for n in range(4)])]
    if bank == "pc_fx_ritual": return ritual_tracks()
    if bank not in SYMBOLS: raise ValueError(f"Unknown FX bank: {bank}")
    kind = bank.removeprefix("pc_fx_")
    count = MAIN_LENGTHS[kind]
    duration = (count-1)/FPS
    frames = []
    for n in range(count):
        t,u = n/FPS,n/(count-1)
        symbol = SYMBOLS[bank]
        alpha = envelope(t,duration,*MAIN_PROFILES[kind])
        def cel(index,x,y,sx,sy=None,angle=0,a=alpha):
            return faded(symbol,index,a,x,y,sx,sy,angle)
        if kind == "slash":
            sweep = smooth(t/.12)
            drift = smooth((t-.12)/(duration-.12))
            x, y, angle = -65+130*sweep+8*drift, -18-15*sin(pi*sweep)-3*drift, -.65+1.3*sweep
            frame = [cel(min(3,int(sweep*4)),x,y,.8,.65,angle,a=alpha*(1-.55*drift)),
                     cel(4,x,y,.8,.65,angle,a=alpha*.35*drift)]
        elif kind == "burst":
            core = envelope(t,.20,.025,.14,.58)
            frame = [cel(min(3,int(t/.18*4)),0,-12,.75+.15*smooth(t/.18),.52,a=core*.85),
                     cel(4,0,-10,.65+.4*smooth(u),.45+.16*smooth(u),a=alpha*.40)]
        elif kind == "fire":
            roll = smooth(t/.45)
            tail = smooth((t-.45)/(duration-.45))
            frame = [cel(0,-42+92*roll,-12-4*tail,.68+.12*sin(pi*roll),.82,
                         .08*sin(pi*roll),a=alpha*.85*(1-.78*tail)),
                     cel(2,-48+70*roll,-9-7*tail,.6+.1*tail,.6,a=alpha*.25)]
            for i in range(3):
                ember = envelope(t-.10,duration-.10,.28,1.1,.24)
                frame.append(cel(1,-15+45*roll-i*18+t*(4-i),-8-(12+i*4)*t,
                                 .23,angle=.3*i+t*.35,a=ember))
        elif kind == "ice":
            radius=.42+.55*smooth(t/.35)
            tail=smooth((t-.35)/(duration-.35))
            frame=[cel(0,0,-7,radius,a=alpha*.90*(1-.75*tail)),
                   cel(1,0,-4,.65+.3*smooth(u),a=alpha*.55)]
            for i in range(4):
                frame.append(cel(2,(i-1.5)*(12+22*smooth(t/.35)+5*tail),
                                 -16+12*tail,.22,angle=i*.7,a=alpha*.40))
        elif kind == "bolt":
            strike = envelope(t,.14,.025,.10,.62)
            frame=[cel(0,0,-178+130*smooth(t/.10),.7,.9,a=strike),
                   cel(1,0,-2,.45+.5*smooth(t/.14),a=alpha*.78),
                   cel(2,0,-3,.6+.25*smooth(u),a=alpha*.55)]
        elif kind == "shadow":
            inhale=smooth(t/.5)
            tail=smooth((t-.5)/(duration-.5))
            radius=1.05-.58*inhale
            frame=[cel(0,0,-7,radius,angle=-.18*inhale,a=alpha*.90*(1-.75*tail)),
                   cel(1,0,-5-6*tail,radius*(.8+.5*tail),a=alpha*.30)]
            for i in range(3):
                a=i*2*pi/3+t*.4
                frame.append(cel(2,cos(a)*(50-30*inhale+12*tail),
                                 -7+sin(a)*12-tail*(9+i*3),.4+.12*tail,angle=a,a=alpha*.35))
        elif kind == "lunar":
            frame=[cel(0,0,-14,.45+.65*smooth(u),angle=.12*u,a=alpha*.90)]
            for i in range(4):
                a=i*pi/2+u*.6
                frame.append(cel(1 if i%2 else 2,cos(a)*(28+38*u),-14+sin(a)*(18+22*u),.32,angle=a,a=alpha*.70))
        else:
            frame=[cel(0,0,-5,.85+.025*sin(2*pi*u),a=alpha)]
            for i in range(3):
                a=i*2*pi/3
                frame.append(cel(1,cos(a)*45+u*5,-10+sin(a)*14+u*12,.2,angle=a,a=alpha*.6))
        frames.append(frame)
    return [("burst",255,FPS,frames)]


def compile_packs(raw, output):
    sources = source_images(raw)
    with TemporaryDirectory() as directory:
        for name, (package, bank) in PACKS.items():
            size = pack_size(name)
            images = ({"fx_particle": [(size, size)]*(3*ALPHA_TIERS)} if package == "anim_only" else sources[name])
            path = Path(directory, name + ".zip")
            stats = encode(name, images, [] if package == "build_only" else tracks(bank), path,
                           package=package, bank=bank)
            destination = output / "anim" / path.name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, destination)
            print(f"{name}: {package}, bank={bank}, {FPS:g} FPS, {destination.stat().st_size} bytes, "
                  f"{stats['frames']} encoded frames, {size}x{size} cells")
    validate_fx(output)


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def take(self, fmt):
        size = struct.calcsize("<" + fmt)
        if self.pos + size > len(self.data):
            raise ValueError("Truncated FX binary")
        values = struct.unpack_from("<" + fmt, self.data, self.pos)
        self.pos += size
        return values

    def string(self):
        return self.take(f"{self.take('I')[0]}s")[0].decode("utf8")

    def names(self, expected):
        pairs = [(self.take("I")[0], self.string()) for _ in range(self.take("I")[0])]
        if (pairs != sorted(pairs) or len(dict(pairs)) != len(pairs)
                or dict(pairs) != {ident(s): s for s in expected} or self.pos != len(self.data)):
            raise ValueError("Invalid FX symbol table or trailing bytes")


def read_build(data, name):
    r = Reader(data)
    expected_size = (pack_size(name),) * 2
    magic, version, symbols, total = r.take("4sIII")
    if (magic, version, r.string(), r.take("I")[0], r.string()) != (b"BILD", 6, name, 1, "atlas-0.tex"):
        raise ValueError("Invalid FX BILD v6 header")
    result, meshes, vertices = {}, [], 0
    for _ in range(symbols):
        key, length = r.take("II")
        if not length or key in result:
            raise ValueError("Empty or duplicate FX symbol")
        result[key] = []
        for i in range(length):
            index, duration, x, y, w, h, offset, count = r.take("II4fII")
            if (index, duration, x, y, offset) != (i, 1, 0, 0, vertices) or not count or count%6 or (w,h) != expected_size:
                raise ValueError(f"Invalid FX BILD frame: {name}, expected {expected_size}, got {(w,h)}")
            result[key].append((w, h))
            meshes.append((w,h,count))
            vertices += count
    if total != sum(map(len, result.values())) or r.take("I")[0] != vertices:
        raise ValueError("Invalid FX vertex count")
    for w,h,count in meshes:
        for _ in range(count):
            x,y,z,u,v,atlas = r.take("6f")
            if not (abs(x)<=w/2 and abs(y)<=h/2 and z==atlas==0 and 0<=u<=1 and 0<=v<=1):
                raise ValueError("Invalid FX vertex")
    bank = PACKS[name][1]
    symbol = SYMBOLS[bank]
    r.names({symbol})
    return result


def read_anim(data, bank):
    r = Reader(data)
    magic, version, total_elements, total_frames, events, count = r.take("4s5I")
    if (magic,version,events) != (b"ANIM",4,0) or not 0<count<=1000:
        raise ValueError("Invalid FX ANIM v4 header")
    refs, clips, elements, nframes = {bank}, {}, 0, 0
    for _ in range(count):
        clip = r.string()
        facing, root, fps, length = r.take("BIfI")
        if facing!=255 or root!=ident(bank) or fps!=FPS or not length or clip in clips:
            raise ValueError("Invalid FX bank, clip or 40 FPS clock")
        frames = clips[clip] = []
        for _ in range(length):
            bounds = r.take("4f")
            events, n = r.take("II")
            if events or not 1<=n<=32 or not all(map(isfinite,bounds)) or min(bounds[2:])<=0:
                raise ValueError("Invalid FX animation frame")
            frame = []
            for i in range(n):
                row = r.take("III7f")
                if row[2]!=ident("fx") or not all(map(isfinite,row[3:])) or not -5<=row[-1]<5:
                    raise ValueError("Invalid FX transform")
                frame.append(row)
            frames.append(frame)
            elements += n
        nframes += length
    symbol = SYMBOLS[bank]
    refs.update((symbol,"fx"))
    r.names(refs)
    if (elements,nframes)!=(total_elements,total_frames):
        raise ValueError("FX animation header totals disagree")
    return clips


def validate_fx(root):
    actual = {p.stem for p in (root/"anim").glob("pc_fx_*.zip")}
    if actual != PACKS.keys():
        raise ValueError(f"Unexpected or missing FX packs: {actual ^ PACKS.keys()}")
    builds, animations = {}, {}
    for name,(package,bank) in PACKS.items():
        with ZipFile(root/"anim"/(name+".zip")) as z:
            expected = (["anim.bin"] if package=="anim_only" else ["atlas-0.tex","build.bin"]
                        if package=="build_only" else ["anim.bin","atlas-0.tex","build.bin"])
            if sorted(z.namelist())!=expected or z.testzip() is not None:
                raise ValueError(f"Invalid {package} members: {name}")
            if package!="anim_only":
                validate_ktex(z.read("atlas-0.tex"),name)
                builds[name] = read_build(z.read("build.bin"),name)
            if package!="build_only":
                animations[bank] = read_anim(z.read("anim.bin"),bank)
                lengths = (SCATTER_LENGTHS if bank=="pc_fx_scatter" else GROUND_LENGTHS
                           if bank=="pc_fx_ground" else {"flight":4} if bank=="pc_fx_proj"
                           else RITUAL_LENGTHS if bank=="pc_fx_ritual"
                           else {"burst":MAIN_LENGTHS[bank.removeprefix("pc_fx_")]})
                if {clip:len(frames) for clip,frames in animations[bank].items()} != lengths:
                    raise ValueError(f"Missing FX clips: {name}")
                if bank == "pc_fx_scatter" and any(len(frame)!=SCATTER_COUNTS[clip]
                        for clip,frames in animations[bank].items() for frame in frames):
                    raise ValueError("Scatter particle count differs from its restrained recipe")
    for name,build in builds.items():
        bank = PACKS[name][1]
        peers = [other for other in builds if PACKS[other][1] == bank]
        if any(build != builds[other] for other in peers):
            raise ValueError(f"FX bank/build canvas or frame mismatch: {name}")
        for frames in animations[bank].values():
            for frame in frames:
                for key,index,*_ in frame:
                    if key not in build or index>=len(build[key]):
                        raise ValueError(f"FX bank/build symbol mismatch: {name}")
    return builds, animations


def validate_assets(root):
    """Keep the legacy validator strict, then validate the complete FX registry.

    A temporary symlink view excludes only explicitly named FX files. Unexpected
    files, nested files and legacy ZIP contents remain subject to the old checks.
    """
    directory_files = {p for p in (root/"anim").rglob("*") if not p.is_dir()}
    top_level = {p for p in (root/"anim").glob("pc_*.zip") if p.is_file()}
    if directory_files != top_level:
        raise ValueError(f"Unexpected animation files: {directory_files ^ top_level}")
    from asset_contracts import native_skins, validate_native_skin, validate_camp_ambient
    from build_camp_fx import BANK as camp_bank
    extras = {name+".zip" for name in PACKS} | {camp_bank+".zip"} | {name+".zip" for name in native_skins()}
    with TemporaryDirectory() as directory:
        stage = Path(directory)
        (stage/"images").symlink_to((root/"images").resolve(),target_is_directory=True)
        (stage/"anim").mkdir()
        for p in (root/"anim").iterdir():
            if p.name not in extras:
                (stage/"anim"/p.name).symlink_to(p.resolve(),target_is_directory=p.is_dir())
        atlases, legacy = validate_legacy(stage, extra_atlases=("ui/pc_myth_ui",))
        legacy_names = [p.name for p in legacy]
    validate_fx(root)
    validate_camp_ambient(root)
    for name in native_skins(): validate_native_skin(root, name)
    return atlases, [root/"anim"/name for name in sorted(legacy_names+list(extras))]


def decoded_images(root, name):
    """Reconstruct BILD sprites from the shipped DXT5 texture, for honest previews."""
    with ZipFile(root/"anim"/(name+".zip")) as z:
        r = Reader(z.read("build.bin"))
        _,_,symbols,_ = r.take("4sIII")
        r.string(); r.take("I"); r.string()
        specs = []
        for _ in range(symbols):
            key,count = r.take("II")
            for _ in range(count):
                index,_,_,_,w,h,offset,length = r.take("II4fII")
                specs.append((key,index,int(w),int(h),offset,length))
        vertices = [r.take("6f") for _ in range(r.take("I")[0])]
        atlas = decode_ktex(z.read("atlas-0.tex")).convert("RGBA")
    result = {}
    for key,index,w,h,offset,length in specs:
        sprite = Image.new("RGBA",(w,h))
        for n in range(offset,offset+length,6):
            tl,tr,bl = vertices[n:n+3]
            box = (round(tl[3]*atlas.width),round((1-tl[4])*atlas.height),
                   round(tr[3]*atlas.width),round((1-bl[4])*atlas.height))
            sprite.paste(atlas.crop(box),(round(tl[0]+w/2),round(tl[1]+h/2)))
        result[key,index] = sprite
    return result


def render_frame(images, frame, size=(220,180), ground=False, flip=False, scale=1, baseline=None):
    canvas = Image.new("RGBA",size)
    for key,index,_,a,b,c,d,x,y,_ in reversed(frame):
        if ground: b,d,y = b*.38,d*.38,y*.38
        sign = -scale if flip else scale
        a,c,x,b,d,y = a*sign,c*sign,x*sign,b*scale,d*scale,y*scale
        det = a*d-b*c
        if abs(det)<1e-8:
            continue
        sprite = images[key,index]
        tx,ty = x+size[0]/2,y+(size[1]-15 if baseline is None else baseline)
        inverse = (d/det,-c/det,sprite.width/2+(-d*tx+c*ty)/det,
                   -b/det,a/det,sprite.height/2+(b*tx-a*ty)/det)
        # Match the client's bilinear sampler without bicubic alpha overshoot.
        layer = sprite.transform(size,Image.Transform.AFFINE,inverse,Image.Resampling.BILINEAR)
        canvas.alpha_composite(layer)
    return canvas


def sheet(root, raw, output):
    """Seven temporal samples decoded from the shipped BILD/ANIM/BC3, including zero endpoints."""
    _, animations = validate_fx(root)
    rows = [("pc_fx_"+skin,"pc_fx_scatter",clip) for skin,clip in (
        ("chips","work_chips"),("chips","work_chips_light"),("shards","work_shards"),
        ("frost","work_shards"),("shards","soil_clods"),("splash","water_drop"),
        ("splash","watering"),("spark","handoff"),("spark","side_sparks"),
        ("spark","side_sparks_d2"),("shadow_wisp","smoke_drift"),("frost","snow_fall"))]
    rows.insert(4,("pc_fx_shards_lunar","pc_fx_scatter","work_shards"))
    rows += [("pc_fx_"+s,"pc_fx_"+s,"burst") for s in ("slash","burst",*ELEMENTS)]
    rows += [("pc_fx_ground","pc_fx_ground",c) for c in ("shock","crack","ripple")]
    rows += [("pc_fx_"+skin,"pc_fx_scatter",clip) for skin,clip in (
        ("shards","burst1"),("spark","burst2_d0"),("spark","burst2_d2"),
        ("shadow_wisp","vortex"),("spark","fall"))]
    rows += [("pc_fx_ritual","pc_fx_ritual",c) for c in ("capture","release","evolve")]
    rows += [("pc_fx_ritual_"+s,"pc_fx_ritual","rift") for s in ("shadow","lunar")]
    fractions = (0,.08,.28,.5,.75,.92,1)
    board = Image.new("RGB", (1780, 64+len(rows)*170), "#ddd2b9")
    pen = ImageDraw.Draw(board)
    pen.text((10,8), "WAVE 18C / SOFT PAINTERLY FX / NATIVE 40 FPS / DECODED BC3 / OFFLINE - NO ENGINE BLOOM", fill="#282820")
    for col,title in enumerate(("START / zero", "GATHER / 8%", "FORM / 28%", "HANG / 50%",
                                "DISSOLVE / 75%", "TAIL / 92%", "END / zero")):
        pen.text((230+col*220,32),title,fill="#282820")
    endpoints = 0
    cache = {}
    for i,(name,bank,clip) in enumerate(rows):
        y=64+i*170
        pen.text((9,y+12),name.removeprefix("pc_fx_"),fill="#282820")
        pen.text((9,y+30),clip,fill="#282820")
        frames=animations[bank][clip]
        pen.text((9,y+48),f"{len(frames)}f / {len(frames)/FPS:.2f}s",fill="#282820")
        if clip == "evolve":
            pen.text((9,y+70),"I 0-.9 / II .9-1.7",fill="#282820")
            pen.text((9,y+88),"III 1.7-3.2s",fill="#282820")
        if name not in cache: cache[name]=decoded_images(root,name)
        for col,fraction in enumerate(fractions):
            n=round((len(frames)-1)*fraction)
            x=230+col*220
            pen.rectangle((x,y,x+214,y+160),fill="#283239")
            baseline = 120 if bank == "pc_fx_scatter" else 100
            layer=render_frame(cache[name],frames[n],size=(214,160),ground=bank=="pc_fx_ground",scale=.65,baseline=baseline)
            if fraction in (0,1):
                if layer.getchannel("A").getbbox():
                    raise ValueError(f"Nonzero decoded endpoint: {name}/{clip}, frame {n}")
                endpoints += 1
            board.paste(layer,(x,y),layer)
            pen.line((x,y+baseline,x+213,y+baseline),fill="#55605d")
            peak = layer.getchannel("A").getextrema()[1]/255
            pen.text((x+5,y+144),f"f{n:03d} / {n/FPS:.3f}s / A {peak:.2f}",fill="#bcbba9")
    output.parent.mkdir(parents=True,exist_ok=True)
    board.save(output,quality=70,method=6)
    print(f"Wave 18C decoded motion sheet: {output} ({output.stat().st_size} bytes), "
          f"{len(rows)} clips, {endpoints} transparent decoded endpoints")


def validate_contracts(root):
    """Static Lua whitelist/selector inspection, without running Lua or QA suites."""
    _, animations = validate_fx(root)
    expected = {"ground": set(GROUND_LENGTHS), "scatter": set(SCATTER_BASE_LENGTHS), "ritual": set(RITUAL_LENGTHS)}
    paths = ("scripts/palcraft/motion_effects.lua", "scripts/prefabs/pc_fx_myth.lua", "scripts/prefabs/pc_skill_fx.lua")
    tuples = set()
    for rel in paths:
        source = (ROOT/rel).read_text()
        for resource in re.findall(r'"(pc_fx_[a-z_]+)"',source):
            if resource.endswith("_") or resource.endswith("_fx") or resource in {
                    "pc_fx_afterimage", "pc_fx_projectile", "pc_fx_status"}: continue
            if resource not in PACKS and resource not in animations:
                raise ValueError(f"{rel}: missing FX resource {resource}")
        for group, clips in expected.items():
            pattern = r"local\s+"+group+r"(?:_clips)?\s*=\s*\{([^}]+)\}"
            found = re.search(pattern,source,re.S)
            if found:
                declared = set(re.findall(r"(\w+)\s*=\s*true",found[1]))
                if declared != clips: raise ValueError(f"{rel}: {group} whitelist drift: {declared ^ clips}")
                tuples.update(("pc_fx_"+group,c) for c in declared)
        for bank,clip in re.findall(r'bank\s*=\s*"(pc_fx_\w+)"[^{}]*?clip\s*=\s*"(\w+)"',source,re.S):
            tuples.add((bank,clip))
        for group,clip in re.findall(r'\b(ground|scatter)\("(\w+)"',source):
            tuples.add(("pc_fx_"+group,clip))
        # Every animation-looking literal must belong to a known world FX bank,
        # including dynamic dispatch maps, rituals, status, and projectiles.
        known = set().union(*(set(clips) for clips in animations.values()))
        for clip in re.findall(r'"((?:rune_|orbit_)[a-z]+|burst[12]?|fountain|vortex|flight|work_chips(?:_light)?|work_shards|soil_clods|water_drop|watering|side_sparks|handoff|trail|smoke_drift|steam_drift|snow_fall|pollen|crack|ripple|capture|release|evolve|rift)"',source):
            if clip not in known: raise ValueError(f"{rel}: missing dynamic clip {clip}")
        if rel.endswith("pc_fx_myth.lua"):
            directions = re.search(r"local directional_clips\s*=\s*\{([^}]+)\}",source,re.S)
            if set(re.findall(r"(\w+)\s*=\s*true",directions[1])) != set(DIRECTIONAL_CLIPS):
                raise ValueError("Client direction selectors disagree with encoded tracks")
            lengths = re.search(r"local scatter_lengths\s*=\s*\{([^}]+)\}",source,re.S)
            seconds = {k:float(v) for k,v in re.findall(r"(\w+)\s*=\s*([.\d]+)",lengths[1])}
            if seconds != {k:n/FPS for k,n in SCATTER_BASE_LENGTHS.items()}:
                raise ValueError("Lua scatter lifetimes disagree with encoded 40 FPS tracks")
            for table, expected_lengths in (
                    ("glow_lengths", {"pc_fx_"+k:n/FPS for k,n in MAIN_LENGTHS.items()}),
                    ("ritual_lengths", {k:n/FPS for k,n in RITUAL_LENGTHS.items()})):
                found = re.search(r"local "+table+r"\s*=\s*\{([^}]+)\}",source,re.S)
                seconds = {k:float(v) for k,v in re.findall(r"(\w+)\s*=\s*([.\d]+)",found[1])}
                if seconds != expected_lengths:
                    raise ValueError(f"Lua {table} disagree with encoded 40 FPS tracks")
    asset_paths = set(re.findall(r'"anim/(pc_fx_\w+)\.zip"',(ROOT/"scripts/palcraft/fx_assets.lua").read_text()))
    if asset_paths != set(PACKS): raise ValueError(f"FX asset registry drift: {asset_paths ^ PACKS.keys()}")
    for name,(_,bank) in PACKS.items():
        if bank not in animations: raise ValueError(f"Unknown build bank {name}: {bank}")
        tuples.update((bank,clip) for clip in animations[bank])
    for bank,clip in tuples:
        if bank not in animations or clip not in animations[bank]:
            raise ValueError(f"Missing runtime FX tuple: {bank}/{clip}")
    print(f"Static Lua bank/clip contracts: {len(tuples)} tuples, 3 source files, all valid")


def preview(root, output, raw=None):
    _,animations = validate_fx(root)
    motion = output/"motion"
    motion.mkdir(parents=True,exist_ok=True)
    sources = source_images(raw or ROOT/"art_raw")
    board = Image.new("RGB",(1024,((len(sources)+3)//4)*210),"#d9cfb7")
    pen = ImageDraw.Draw(board)
    for i,(name,images) in enumerate(sources.items()):
        x,y = i%4*256,i//4*210
        pen.text((x+6,y+5),name.removeprefix("pc_fx_"),fill="#211e1a")
        sprites = next(iter(images.values()))[-CEL_COUNTS[PACKS[name][1]]:]
        columns = 4 if len(sprites)>3 else 3
        for k,im in enumerate(sprites):
            thumb = im.resize((58,58),Image.Resampling.LANCZOS)
            board.paste(thumb,(x+6+(k%columns)*61,y+25+(k//columns)*59),thumb)
    board.save(motion/"fx-source-sheet.webp",quality=65,method=6)
    variants = [(name,bank,clip) for name,(package,bank) in PACKS.items() if package!="anim_only"
                for clip in animations[bank]]
    decoded = {name:decoded_images(root,name) for name in PACKS if PACKS[name][0]!="anim_only"}
    scenes = []
    for night in (False,True):
        for s in ELEMENTS:
            particle = dict(fire="ember",ice="frost",bolt="spark",shadow="shadow_wisp",lunar="frost",heal="petal")[s]
            clip = dict(fire="trail",ice="snow_fall",bolt="side_sparks",shadow="vortex",lunar="pollen",heal="pollen")[s]
            scenes.append((s+" / 3 layers / "+("night" if night else "day"), night, False,
                [("pc_fx_ground_"+s,"pc_fx_ground","shock"),("pc_fx_"+s,"pc_fx_"+s,"burst"),
                 ("pc_fx_"+particle,"pc_fx_scatter",clip)]))
    for label,particle,flip in (("slash RIGHT","chips",False),("slash LEFT","chips",True)):
        scenes.append((label,False,flip,[("pc_fx_ground","pc_fx_ground","shock"),
            ("pc_fx_slash","pc_fx_slash","burst"),("pc_fx_"+particle,"pc_fx_scatter","burst2")]))
    scenes.append(("bounded lunar aura: pre / loop / pst",True,False,
        [("pc_fx_ground_lunar","pc_fx_ground","rune_pre"),("pc_fx_frost","pc_fx_scatter","orbit_pre")]))
    scenes.append(("bounded guard: pre / loop / pst",False,False,
        [("pc_fx_ground","pc_fx_ground","rune_pre"),("pc_fx_shards","pc_fx_scatter","orbit_pre")]))
    scenes += [(name[6:]+" / "+clip,False,False,[(name,bank,clip)]) for name,bank,clip in variants]

    def tile(scene,n,still=False):
        label,night,flip,layers = scene
        canvas = Image.new("RGBA",(220,202),"#15202a" if night else "#d9cfb7")
        for name,bank,clip in layers:
            if clip in ("rune_pre","orbit_pre") and len(layers)>1:
                prefix = "rune" if bank=="pc_fx_ground" else "orbit"
                phase = "pre" if n<16 else "loop" if n<96 else "pst"
                clip = prefix+"_"+phase
                index = n if n<16 else (n-16)%80 if n<96 else n-96
            else:
                index = n%len(animations[bank][clip]) if clip.endswith("_loop") else n%120
            frames = animations[bank][clip]
            if still: index = len(frames)//2
            if index < len(frames):
                layer = render_frame(decoded[name],frames[index],ground=bank=="pc_fx_ground",
                                     scale=.64 if len(layers)>1 and bank=="pc_fx_scatter" else 1,
                                     flip=flip and (bank=="pc_fx_slash" or clip=="burst2"))
                canvas.alpha_composite(layer,(0,20))
        ImageDraw.Draw(canvas).text((5,3),label,fill="#d9cfb7" if night else "#211e1a")
        return canvas

    sheet = Image.new("RGB",(880,((len(scenes)+3)//4)*202),"#d9cfb7")
    for i,scene in enumerate(scenes): sheet.paste(tile(scene,8,True),(i%4*220,i//4*202))
    sheet.save(motion/"fx-40fps-sheet.webp",quality=65,method=6)
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        bundled = Path("/tmp/pc-careers-video-tools/imageio_ffmpeg/binaries/ffmpeg-linux-x86_64-v9.0.2")
        if bundled.is_file(): ffmpeg = str(bundled)
    if not ffmpeg:
        from imageio_ffmpeg import get_ffmpeg_exe
        ffmpeg = get_ffmpeg_exe()
    video = motion/"fx-40fps-preview.mp4"
    command = [ffmpeg,"-y","-loglevel","error","-f","rawvideo","-pixel_format","rgb24",
               "-video_size","880x808","-framerate","40","-i","-","-an","-c:v","libx264",
               "-pix_fmt","yuv420p","-crf","20","-movflags","+faststart",str(video)]
    process = subprocess.Popen(command,stdin=subprocess.PIPE)
    try:
        for page in range((len(scenes)+15)//16):
            group = scenes[page*16:(page+1)*16]
            for n in range(120):
                canvas = Image.new("RGB",(880,808),"#d9cfb7")
                for i,scene in enumerate(group):
                    x,y = i%4*220,i//4*202
                    canvas.paste(tile(scene,n),(x,y))
                process.stdin.write(canvas.tobytes())
    finally:
        process.stdin.close()
    if process.wait():
        raise RuntimeError("FX preview video encoding failed")
    (output/"fx-preview.html").write_text('''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Pal-Craft | Woodcut FX</title>
<style>body{margin:0;background:repeating-linear-gradient(14deg,#ded3bd,#ded3bd 3px,#e6dcc8 4px);color:#29241e;font:18px Georgia,serif}main{max-width:1000px;margin:auto;padding:24px}h1{font-size:clamp(28px,5vw,52px)}video,img{width:100%;height:auto;border:1px solid #82725d}a{color:#375d59}p{line-height:1.6}</style>
<main><a href="./">Game review</a><h1>Woodcut in motion · 40 FPS</h1>
<p>Wave 2A 原创木刻 FX · 六元素独立轮廓、地面环 / 主体 / 16 粒子三层、左右斩击、昼夜底色与有界光环。实际 BILD/ANIM 与 DXT5 包离线解码；地面透视为离线近似，夜间底色不模拟引擎 Bloom，非实机联机验收。</p>
<video controls muted autoplay loop playsinline preload="metadata" src="motion/fx-40fps-preview.mp4"></video>
<p>40 FPS 无音轨，每页 3 秒；24 包、23 张源图、86 种包与动作组合，另含 16 个合成场景。前页展示六元素昼夜三层、左右方向及 pre → loop → pst 生命周期；后页逐项展示全部动画。</p>
<a href="motion/fx-source-sheet.webp">原画总览</a><img alt="Original hand-drawn source sheets" src="motion/fx-source-sheet.webp">
<a href="motion/fx-40fps-sheet.webp">40 FPS 解码总览</a><img alt="All decoded FX variants" src="motion/fx-40fps-sheet.webp"></main></html>''',encoding="utf8")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--art-raw",type=Path,default=ROOT/"art_raw")
    p.add_argument("--output",type=Path,default=ROOT)
    p.add_argument("--generate",action="store_true")
    p.add_argument("--register-sources",action="store_true",help="Re-register newly generated elemental/ground sheets")
    p.add_argument("--jobs",type=int,choices=range(1,5),default=4)
    p.add_argument("--preview",type=Path)
    p.add_argument("--sheet",type=Path,help="Write the decoded soft FX motion contact sheet with zero endpoints")
    p.add_argument("--twice",action="store_true",help="Build twice and require every FX ZIP to be byte identical")
    p.add_argument("--contracts",action="store_true",help="Inspect the three Lua bank/clip dispatch contracts offline")
    args = p.parse_args()
    if args.generate:
        generate(args.jobs)
    if args.register_sources:
        register_sources(args.art_raw)
    compile_packs(args.art_raw,args.output)
    if args.twice:
        before={name:sha256((args.output/"anim"/(name+".zip")).read_bytes()).hexdigest() for name in PACKS}
        compile_packs(args.art_raw,args.output)
        after={name:sha256((args.output/"anim"/(name+".zip")).read_bytes()).hexdigest() for name in PACKS}
        if before != after: raise ValueError("Non-deterministic FX ZIP build")
        digest=sha256("".join(name+before[name] for name in sorted(before)).encode()).hexdigest()
        print(f"Byte-identical double build: {len(before)} ZIPs, SHA256 registry {digest}")
    if args.contracts:
        validate_contracts(args.output)
    if args.sheet:
        sheet(args.output,args.art_raw,args.sheet)
    if args.preview:
        preview(args.output,args.preview,args.art_raw)


if __name__=="__main__":
    main()
