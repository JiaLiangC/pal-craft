"""Original native 40 FPS FX: generate, compile, validate, and preview.

python3 tools/build_fx.py --generate --preview /srv/pal-craft-preview/game-review
Image generation is opt-in; ordinary builds are entirely offline.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from math import cos, sin, pi, isfinite
from pathlib import Path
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
SCATTER = ("burst1", "burst2", "fall", "orbit_pre", "orbit_loop", "orbit_pst")
PACKS = {"pc_fx_slash": ("build+anim", "pc_fx_slash"),
         "pc_fx_burst": ("build+anim", "pc_fx_burst"),
         "pc_fx_scatter_anim": ("anim_only", "pc_fx_scatter")}
PACKS.update({"pc_fx_slash_" + s: ("build_only", "pc_fx_slash") for s in ("shadow", "lunar")})
PACKS.update({"pc_fx_burst_" + s: ("build_only", "pc_fx_burst")
              for s in ("fire", "ice", "bolt", "shadow", "lunar", "heal")})
PACKS.update({"pc_fx_" + s: ("build_only", "pc_fx_scatter")
              for s in ("chips", "shards", "petal", "ember", "frost", "splash")})


def manifest():
    return json.loads(MANIFEST.read_text(encoding="utf8"))


def generate(jobs):
    cli = Path("/root/.agents/skills/sub2api-image/scripts/sub2api_image.py")
    def run(item):
        subprocess.run([sys.executable, str(cli), "batch", "--manifest", str(MANIFEST),
                        "--out-dir", str(ROOT / "art_raw"), "--only", item["id"],
                        "--skip-existing"], check=True)
    items = manifest()["items"]
    # References must exist before the edit requests begin.
    for has_refs in (False, True):
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            list(pool.map(run, [it for it in items if bool(it.get("refs")) == has_refs]))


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
            frames = []
            for y in range(rows):
                for x in range(cols):
                    im = source.crop((x*256, y*256, (x+1)*256, (y+1)*256))
                    alpha = im.getchannel("A")
                    if not alpha.getbbox() or alpha.histogram()[0] < 256*256*.25:
                        raise ValueError(f"Invisible or non-transparent FX cell: {item['id']} {x,y}")
                    # Fixed canvas registration is shared across every build_only skin.
                    frames.append(im.resize((128, 128), Image.Resampling.LANCZOS))
            images["pc_" + item["id"]] = {item["symbol"]: frames}
    return images


def tracks(bank):
    if bank != "pc_fx_scatter":
        symbol = "fx_slash" if bank == "pc_fx_slash" else "fx_burst"
        return [("burst", 255, FPS, [[(symbol, i, "fx", (1, 0, 0, 1, 0, -55))]
                                      for i in range(8)])]
    clips = []
    for clip in SCATTER:
        count = 40 if clip == "orbit_loop" else 24 if clip in ("burst1", "burst2", "fall") else 8
        frames = []
        for n in range(count):
            t = n / (count if clip == "orbit_loop" else count-1)
            frame = []
            for i in range(6):
                phase = i*pi/3
                if clip.startswith("orbit"):
                    radius = 55 * (t if clip == "orbit_pre" else 1-t if clip == "orbit_pst" else 1)
                    angle = phase + 2*pi*t
                    x, y = cos(angle)*radius, sin(angle)*radius*.4 - 60
                    size = .30 if clip == "orbit_loop" else .30*max(.03, radius/55)
                elif clip == "fall":
                    x, y = cos(phase)*50 + sin(t*pi*2+phase)*12, -115 + t*110
                    size = .30 * (1-.96*t**4)
                else:
                    angle = phase + (.25 if clip == "burst2" else 0)
                    x = cos(angle)*85*t
                    y = -35 - sin(angle)*50*t - 90*t + 120*t*t
                    size = .32 * (1-.97*t**3)
                rotation = phase + t*4
                a, b = cos(rotation)*size, sin(rotation)*size
                frame.append(("fx_particle", i%3, "fx", (a, b, -b, a, x, y)))
            frames.append(frame)
        clips.append((clip, 255, FPS, frames))
    return clips


def compile_packs(raw, output):
    sources = source_images(raw)
    with TemporaryDirectory() as directory:
        for name, (package, bank) in PACKS.items():
            images = ({"fx_particle": [(128, 128)]*3} if package == "anim_only" else sources[name])
            path = Path(directory, name + ".zip")
            stats = encode(name, images, [] if package == "build_only" else tracks(bank), path,
                           package=package, bank=bank)
            destination = output / "anim" / path.name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, destination)
            print(f"{name}: {package}, bank={bank}, {FPS:g} FPS, {destination.stat().st_size} bytes, "
                  f"{stats['frames']} encoded frames")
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
            if (index, duration, x, y, offset) != (i, 1, 0, 0, vertices) or not count or count%6 or (w,h) != (128,128):
                raise ValueError("Invalid FX BILD frame")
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
    symbol = "fx_particle" if bank == "pc_fx_scatter" else "fx_slash" if bank == "pc_fx_slash" else "fx_burst"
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
    symbol = "fx_particle" if bank=="pc_fx_scatter" else "fx_slash" if bank=="pc_fx_slash" else "fx_burst"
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
                expected_clips = set(SCATTER) if package=="anim_only" else {"burst"}
                if animations[bank].keys()!=expected_clips:
                    raise ValueError(f"Missing FX clips: {name}")
    for name,build in builds.items():
        for frames in animations[PACKS[name][1]].values():
            for frame in frames:
                for key,index,*_ in frame:
                    if key not in build or index>=len(build[key]):
                        raise ValueError(f"FX bank/build symbol mismatch: {name}")
    return builds, animations


def validate_assets(root):
    """Keep the unmodified 166-pack validator strict, then validate all 17 FX packs.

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
        atlases, legacy = validate_legacy(stage)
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


def render_frame(images, frame, size=(220,180)):
    canvas = Image.new("RGBA",size)
    for key,index,_,a,b,c,d,x,y,_ in reversed(frame):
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


def preview(root, output, raw=None):
    _,animations = validate_fx(root)
    motion = output/"motion"
    motion.mkdir(parents=True,exist_ok=True)
    sources = source_images(raw or ROOT/"art_raw")
    board = Image.new("RGB",(768,4*150),"#d9cfb7")
    pen = ImageDraw.Draw(board)
    for i,(name,images) in enumerate(sources.items()):
        x,y = i%4*192,i//4*150
        pen.text((x+6,y+5),name.removeprefix("pc_fx_"),fill="#211e1a")
        sprites = next(iter(images.values()))
        for k,im in enumerate(sprites):
            thumb = im.resize((43,52) if len(sprites)==8 else (56,100),Image.Resampling.LANCZOS)
            board.paste(thumb,(x+6+(k%4)*45,y+24+(k//4)*57),thumb)
    board.save(motion/"fx-source-sheet.webp",quality=70,method=6)
    variants = [(name,PACKS[name][1],"burst") for name in PACKS if PACKS[name][0]!="anim_only" and PACKS[name][1]!="pc_fx_scatter"]
    variants += [(name,"pc_fx_scatter",clip) for name in PACKS if PACKS[name][1]=="pc_fx_scatter" and PACKS[name][0]=="build_only" for clip in SCATTER]
    decoded = {name:decoded_images(root,name) for name in PACKS if PACKS[name][0]!="anim_only"}
    sheet = Image.new("RGB",(880,((len(variants)+3)//4)*202),"#d9cfb7")
    for i,(name,bank,clip) in enumerate(variants):
        frames = animations[bank][clip]
        tile = render_frame(decoded[name],frames[len(frames)//3])
        x,y = i%4*220,i//4*202
        sheet.paste(tile,(x,y+20),tile)
        ImageDraw.Draw(sheet).text((x+5,y+3),name[6:]+" / "+clip,fill="#211e1a")
    sheet.save(motion/"fx-40fps-sheet.webp",quality=70,method=6)
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        from imageio_ffmpeg import get_ffmpeg_exe
        ffmpeg = get_ffmpeg_exe()
    video = motion/"fx-40fps-preview.mp4"
    command = [ffmpeg,"-y","-loglevel","error","-f","rawvideo","-pixel_format","rgb24",
               "-video_size","880x808","-framerate","40","-i","-","-an","-c:v","libx264",
               "-pix_fmt","yuv420p","-crf","20","-movflags","+faststart",str(video)]
    process = subprocess.Popen(command,stdin=subprocess.PIPE)
    try:
        for page in range((len(variants)+15)//16):
            group = variants[page*16:(page+1)*16]
            for n in range(120):
                canvas = Image.new("RGB",(880,808),"#d9cfb7")
                for i,(name,bank,clip) in enumerate(group):
                    frames = animations[bank][clip]
                    frame = (frames[n%len(frames)] if clip=="orbit_loop"
                             else frames[n%48] if n%48<len(frames) else None)
                    x,y = i%4*220,i//4*202
                    if frame:
                        tile = render_frame(decoded[name],frame)
                        canvas.paste(tile,(x,y+20),tile)
                    ImageDraw.Draw(canvas).text((x+5,y+3),name[6:]+" / "+clip+" / 40 FPS",fill="#211e1a")
                process.stdin.write(canvas.tobytes())
    finally:
        process.stdin.close()
    if process.wait():
        raise RuntimeError("FX preview video encoding failed")
    (output/"fx-preview.html").write_text('''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Pal-Craft | Woodcut FX</title>
<style>body{margin:0;background:repeating-linear-gradient(14deg,#ded3bd,#ded3bd 3px,#e6dcc8 4px);color:#29241e;font:18px Georgia,serif}main{max-width:1000px;margin:auto;padding:24px}h1{font-size:clamp(28px,5vw,52px)}video,img{width:100%;height:auto;border:1px solid #82725d}a{color:#375d59}p{line-height:1.6}</style>
<main><a href="./">Game review</a><h1>Woodcut in motion · 40 FPS</h1>
<p>原创木刻 FX · 斩击、冲击、元素换皮与散射/环绕。此页从实际 BILD/ANIM 与 DXT5 包离线解码，非实机联机验收。</p>
<video controls muted autoplay loop playsinline preload="metadata" src="motion/fx-40fps-preview.mp4"></video>
<p>每页循环 3 秒；全部 46 种包与动作组合。原画与解码总览可放大查看。</p>
<a href="motion/fx-source-sheet.webp">原画总览</a><img alt="Original hand-drawn source sheets" src="motion/fx-source-sheet.webp">
<a href="motion/fx-40fps-sheet.webp">40 FPS 解码总览</a><img alt="All decoded FX variants" src="motion/fx-40fps-sheet.webp"></main></html>''',encoding="utf8")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--art-raw",type=Path,default=ROOT/"art_raw")
    p.add_argument("--output",type=Path,default=ROOT)
    p.add_argument("--generate",action="store_true")
    p.add_argument("--jobs",type=int,choices=range(1,5),default=4)
    p.add_argument("--preview",type=Path)
    args = p.parse_args()
    if args.generate:
        generate(args.jobs)
    compile_packs(args.art_raw,args.output)
    if args.preview:
        preview(args.output,args.preview,args.art_raw)


if __name__=="__main__":
    main()
