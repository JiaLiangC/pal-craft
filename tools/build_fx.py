"""Original native 40 FPS FX: generate, compile, validate, and preview.

python3 tools/build_fx.py --generate --preview /srv/pal-craft-preview/game-review
Image generation is opt-in; ordinary builds are entirely offline.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from math import cos, sin, pi, isfinite
from pathlib import Path
from random import Random
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from PIL import Image, ImageDraw

from build_world import ident
from dxt5 import validate_assets as validate_legacy, validate_ktex, decode_ktex
from petanim.encoder import encode

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "tools/art/fx-40fps.json"
FPS = 40.0
ELEMENTS = ("fire", "ice", "bolt", "shadow", "lunar", "heal")
SCATTER_LENGTHS = dict(burst1=24, burst2=24, fall=28, fountain=28, vortex=32,
                       orbit_pre=12, orbit_loop=40, orbit_pst=12)
GROUND_LENGTHS = dict(shock=16, rune_pre=12, rune_loop=40, rune_pst=12)
GROUND_ALPHA = (1., .82, .64, .46, .30, .17, .075, .025)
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
            if item["symbol"] == "fx_ground":
                originals, frames = frames, []
                for opacity in GROUND_ALPHA:
                    for im in originals:
                        faded = im.copy()
                        faded.putalpha(im.getchannel("A").point(lambda a: round(a*opacity)))
                        frames.append(faded)
            images["pc_" + item["id"]] = {item["symbol"]: frames}
    return images


def smooth(t):
    t = max(0., min(1., t))
    return t*t*(3-2*t)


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
    for clip, count in SCATTER_LENGTHS.items():
        frames = []
        for n in range(count):
            t = n/(count if clip == "orbit_loop" else count-1)
            frame = []
            for i, p in enumerate(specs):
                phase, base = p["phase"], p["size"]
                age = max(0, (t-p["t0"])/(1-p["t0"]))
                envelope = smooth(age/.12)*(1-smooth((age-.65)/.35))
                size = max(.001, base*envelope)
                spin = phase+p["spin"]*age
                if clip.startswith("orbit"):
                    gate = smooth(t) if clip == "orbit_pre" else 1-smooth(t) if clip == "orbit_pst" else 1
                    ring = i%3
                    angle = phase+2*pi*t*(1 if ring != 1 else -1)
                    radius = (34+ring*18)*gate
                    x = cos(angle)*radius
                    y = -52+sin(angle)*radius*p["depth"]*.52+(ring-1)*12
                    size = max(.001, base*gate*(.78+.22*sin(angle)**2))
                    spin = angle+p["spin"]*.08
                elif clip == "vortex":
                    angle = phase+age*2*pi*(1.1+i%3*.14)
                    radius = (18+70*sin(age*pi*.85))*p["depth"]
                    x, y = cos(angle)*radius, -30-72*age+sin(angle)*radius*.48
                elif clip == "fall":
                    x = cos(phase)*65+sin(age*2*pi+phase)*p["sway"]
                    y = -150+age*(128+p["speed"]*.2)
                elif clip == "fountain":
                    x = cos(phase)*age*38+sin(age*2*pi+phase)*p["sway"]*age
                    y = -12-p["speed"]*age+32*age*age
                else:
                    # Cone travels along +X. Radial debris has gravity and nonlinear drag.
                    angle = (phase-pi)*.21 if clip == "burst2" else phase
                    distance = p["speed"]*(age-.32*age*age)
                    x = cos(angle)*distance
                    y = -28-sin(angle)*distance*p["depth"]-64*age+88*age*age
                frame.append(element("fx_particle", i%3, x, y, size, angle=spin))
            # Native ANIM elements are front-to-back; particles cross depth naturally.
            frame.sort(key=lambda row: row[3][5], reverse=True)
            frames.append(frame)
        clips.append((clip, 255, FPS, frames))
    return clips


def ground_tracks():
    clips = []
    for clip,count in GROUND_LENGTHS.items():
        frames = []
        for n in range(count):
            t = n/(count if clip == "rune_loop" else count-1)
            if clip == "shock":
                level = round(smooth((t-.48)/.52)*(len(GROUND_ALPHA)-1))*3
                radius = .22+1.85*(1-(1-t)**3)
                frame = [element("fx_ground", level, 0, 0, radius, angle=.12*t),
                         element("fx_ground", level+2, 0, 0, max(.001,1.1*sin(pi*t)), angle=-.4*t)]
            else:
                gate = smooth(t) if clip == "rune_pre" else 1-smooth(t) if clip == "rune_pst" else 1
                level = round((1-gate)*(len(GROUND_ALPHA)-1))*3
                # Gentle periodic rotation avoids a discontinuity at the loop seam.
                angle = .16*sin(2*pi*t)
                frame = [element("fx_ground", level+1, 0, 0, max(.001,1.4*gate), angle=angle),
                         element("fx_ground", level+2, 0, 0, max(.001,.85*gate), angle=-angle*1.6)]
            frames.append(frame)
        clips.append((clip,255,FPS,frames))
    return clips


def tracks(bank):
    if bank == "pc_fx_scatter": return scatter_tracks()
    if bank == "pc_fx_ground": return ground_tracks()
    if bank == "pc_fx_proj":
        return [("flight",255,FPS,[[element("fx_proj",n,0,0,1)] for n in range(4)])]
    if bank == "pc_fx_ritual":
        # Twelve cels over .6 seconds, with native rise/expansion on every 40 FPS tick.
        frames = []
        for n in range(24):
            t = n/23
            rise = smooth(t/.3)
            sx,sy = 1.5+.15*rise,1.7+.15*rise
            anchor = -84*sy-24*smooth((t-.6)/.4)
            frames.append([element("fx_ritual",n//2,0,anchor,sx,sy)])
        return [("burst",255,FPS,frames)]
    if bank not in SYMBOLS: raise ValueError(f"Unknown FX bank: {bank}")
    neutral = bank in ("pc_fx_slash", "pc_fx_burst")
    indices = ([0,0,1,2,2,3,3,4,4,5,5,6,6,7,7,7] if neutral
               else [0,1,2,3,4,5,6,6,7,7,8,8,9,10,11,11])
    frames = []
    for n,index in enumerate(indices):
        t = n/15
        pop = .38+.84*smooth(t/.24) if t < .24 else 1.22-.43*smooth((t-.24)/.76)
        fade = 1-.92*smooth((t-.78)/.22)
        stretch = .16*sin(t*pi*2)*(1-t)
        sx,sy = pop*fade*(1+stretch),pop*fade*(1-stretch*.65)
        anchor = -58
        if bank == "pc_fx_bolt" and index < 3:
            # Source cells share a foot line; pin the pilot flash above the strike.
            anchor = -112-48*sy
        elif bank in ("pc_fx_fire","pc_fx_heal") and index >= 8:
            anchor -= 44*smooth((index-8)/3)
        frames.append([element(SYMBOLS[bank],index,0,anchor,sx,sy)])
    return [("burst",255,FPS,frames)]


def compile_packs(raw, output):
    sources = source_images(raw)
    with TemporaryDirectory() as directory:
        for name, (package, bank) in PACKS.items():
            size = pack_size(name)
            images = ({"fx_particle": [(size, size)]*3} if package == "anim_only" else sources[name])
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
                           else {"burst":24} if bank=="pc_fx_ritual" else {"burst":16})
                if {clip:len(frames) for clip,frames in animations[bank].items()} != lengths:
                    raise ValueError(f"Missing FX clips: {name}")
                if bank == "pc_fx_scatter" and any(len(frame)!=16 for frames in animations[bank].values() for frame in frames):
                    raise ValueError("Expected sixteen asymmetric scatter elements")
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
    with TemporaryDirectory() as directory:
        stage = Path(directory)
        (stage/"images").symlink_to((root/"images").resolve(),target_is_directory=True)
        (stage/"anim").mkdir()
        for p in (root/"anim").iterdir():
            if p.name not in {name+".zip" for name in PACKS}:
                (stage/"anim"/p.name).symlink_to(p.resolve(),target_is_directory=p.is_dir())
        atlases, legacy = validate_legacy(stage, extra_atlases=("ui/pc_myth_ui",))
        legacy_names = [p.name for p in legacy]
    validate_fx(root)
    return atlases, [root/"anim"/name for name in sorted(legacy_names+[n+".zip" for n in PACKS])]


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


def render_frame(images, frame, size=(220,180), ground=False, flip=False, scale=1):
    canvas = Image.new("RGBA",size)
    for key,index,_,a,b,c,d,x,y,_ in reversed(frame):
        if ground: b,d,y = b*.38,d*.38,y*.38
        sign = -scale if flip else scale
        a,c,x,b,d,y = a*sign,c*sign,x*sign,b*scale,d*scale,y*scale
        det = a*d-b*c
        if abs(det)<1e-8:
            continue
        sprite = images[key,index]
        tx,ty = x+size[0]/2,y+size[1]-15
        inverse = (d/det,-c/det,sprite.width/2+(-d*tx+c*ty)/det,
                   -b/det,a/det,sprite.height/2+(b*tx-a*ty)/det)
        layer = sprite.transform(size,Image.Transform.AFFINE,inverse,Image.Resampling.BICUBIC)
        canvas.alpha_composite(layer)
    return canvas


def sheet(root, raw, output):
    """Compact source/DXT5 comparison; no video, game client or test runner."""
    items = [item for item in manifest()["items"] if item["id"] in {
        "fx_shadow_wisp", "fx_spark", "fx_proj", "fx_ritual",
        *("fx_proj_"+s for s in ELEMENTS if s != "heal"),
        "fx_ritual_shadow", "fx_ritual_lunar"}]
    board = Image.new("RGB", (1024, ((len(items)+1)//2)*222), "#d9cfb7")
    pen = ImageDraw.Draw(board)
    for i,item in enumerate(items):
        ox,oy = i%2*512,i//2*222
        name = "pc_"+item["id"]
        pen.text((ox+8,oy+4), name, fill="#211e1a")
        pen.text((ox+8,oy+22), "SOURCE RGBA", fill="#211e1a")
        pen.text((ox+264,oy+22), "DECODED DXT5 / BILD", fill="#211e1a")
        with Image.open(raw/item["out"]) as image:
            cols,rows = item["grid"]
            originals = [image.crop((x*256,y*256,(x+1)*256,(y+1)*256)).convert("RGBA")
                         for y in range(rows) for x in range(cols)]
        sprites = list(decoded_images(root,name).values())
        for side,frames in enumerate((originals,sprites)):
            for n,frame in enumerate(frames):
                x,y = ox+8+side*256+(n%4)*61,oy+40+(n//4)*59
                pen.rectangle((x,y,x+57,y+57), fill="#253039")
                thumb = frame.resize((58,58),Image.Resampling.LANCZOS)
                board.paste(thumb,(x,y),thumb)
    output.parent.mkdir(parents=True,exist_ok=True)
    board.save(output,quality=70,method=6)
    print(f"Source/DXT5 sheet: {output} ({output.stat().st_size} bytes)")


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
        sprites = next(iter(images.values()))
        if PACKS[name][1] == "pc_fx_ground": sprites = sprites[:3]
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
            clip = "fountain" if s in ("heal","fire") else "vortex" if s in ("shadow","lunar") else "burst1"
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
                phase = "pre" if n<12 else "loop" if n<96 else "pst"
                clip = prefix+"_"+phase
                index = n if n<12 else (n-12)%40 if n<96 else n-96
            else:
                index = n%40 if clip.endswith("_loop") else n%48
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
    p.add_argument("--sheet",type=Path,help="Write a compact Wave 6A source/DXT5 contact sheet")
    args = p.parse_args()
    if args.generate:
        generate(args.jobs)
    if args.register_sources:
        register_sources(args.art_raw)
    compile_packs(args.art_raw,args.output)
    if args.sheet:
        sheet(args.output,args.art_raw,args.sheet)
    if args.preview:
        preview(args.output,args.preview,args.art_raw)


if __name__=="__main__":
    main()
