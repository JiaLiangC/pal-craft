"""Compile project-only attachments. Game sprites are read only by the local preview."""
import argparse
from hashlib import sha256
import json
from struct import pack
from pathlib import Path
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageOps
from build_native_skins import arrange, build_bytes
from build_hound_skins import SKINS
from pilot_preview import Board, font, save_thumb
from vanilla_skin import (Build, ROOT, DEFAULT_DST, archive_bytes, composite, encode_ktex,
                          ident, load_build)
from build_world import string, symbols

PACKS = {"pigman": "pc_swine_contract", "bee": "pc_honey_contract", "hound": "pc_canine_contract"}
PIGS = ("pc_pigman_skin", "pc_pigman_forest_foreman_skin", "pc_pigman_moon_pig_skin")
BEES = ("pc_bee_skin", "pc_bee_apiary_steward_skin", "pc_bee_holy_honey_healer_skin")
NAMES = ("契约伙伴", "林场领班", "月光狂猪", "契约伙伴", "蜂场管家", "圣蜜医蜂",
         "猎犬", "火猎犬", "冰猎犬", "冰火变种", "群猎头犬", "灶火大厨", "冰霜巡查员",
         "炽焰狼王", "月辉雪狼", "暗影冥犬", "灰烬猎犬", "霜牙猎犬", "双温看守")
LABELS = dict(zip((*PIGS, *BEES, *SKINS), NAMES, strict=True))
LABELS["pc_hound_tusk_skin"] = "巨獠兽王"
LEADERS = {"pc_hound_alpha_skin", "pc_hound_tusk_skin"}
LEADER_PACK = "pc_hound_leaders"
LEADER_CELS = {"ear":4, "eye":4, "nose":2, "tail":1, "upperjaw":5}


def leader_parts(stem):
    return {"hound_"+key: stem if key=="upperjaw" else stem+"_"+key
            for key in LEADER_CELS}


def project_package(name, records, images, width=2048):
    """Pack only caller-supplied original pixels, without a game texture input."""
    atlas = arrange(images, width)
    return archive_bytes([("build.bin", build_bytes(name, records, [atlas])),
                          ("atlas-0.tex", encode_ktex(atlas[0]))])


def append_project_page(original, addition):
    """Retain every old frame, vertex and TEX byte; append a new original page."""
    from io import BytesIO
    with ZipFile(BytesIO(original)) as archive:
        base = Build(archive.read("build.bin"))
        payload = [(n, archive.read(n)) for n in archive.namelist() if n != "build.bin"]
    with ZipFile(BytesIO(addition)) as archive:
        extra = Build(archive.read("build.bin"))
        if sorted(archive.namelist()) != sorted(["build.bin", *extra.atlases]):
            raise ValueError("Expected a build-only addition, not an exported animation")
        textures = [(f"atlas-{len(base.atlases)+i}.tex", archive.read(n))
                    for i, n in enumerate(extra.atlases)]
    if set(base.frames) & set(extra.frames):
        raise ValueError("An incremental page must not replace existing symbols")
    frames = dict(base.frames)
    vertices = list(base.vertices)
    for symbol, rows in extra.frames.items():
        frames[symbol] = [(*row[:6], row[6]+len(base.vertices), row[7]) for row in rows]
    vertices.extend((*v[:5], v[5]+len(base.atlases)) for v in extra.vertices)
    data = bytearray(pack("<4sIII", b"BILD", 6, len(frames), sum(map(len, frames.values()))))
    data += string(base.name)+pack("<I", len(base.atlases)+len(textures))
    for name in [*base.atlases, *(n for n, _ in textures)]:
        data += string(name)
    for symbol in sorted(frames, key=ident):
        data += pack("<II", ident(symbol), len(frames[symbol]))
        for row in frames[symbol]:
            data += pack("<II4fII", *row)
    data += pack("<I", len(vertices))
    for vertex in vertices:
        data += pack("<6f", *vertex)
    data += symbols(frames)
    merged = Build(bytes(data))
    assert merged.vertices[:len(base.vertices)] == base.vertices
    assert all(merged.frames[k] == v for k, v in base.frames.items())
    return archive_bytes([("build.bin", bytes(data)), *payload, *textures])


def sheet(kind):
    spec = json.loads((ROOT/"tools/art/companion-contracts.json").read_text())[kind]
    if kind == "pigman":
        from pigman_evolution import load_parts
        return load_parts(spec)
    path = ROOT/"art_raw"/spec["sheet"]
    if sha256(path.read_bytes()).hexdigest() != spec["sha256"]:
        raise ValueError(f"Unregistered sheet: {path}")
    result = {}
    with Image.open(path) as im:
        rows, cols = spec["rows"], spec["cols"]
        for j, name in enumerate(spec["names"]):
            row, col = divmod(j, spec.get("grid_cols", 3))
            xs = cols[row] if isinstance(cols[0], list) else cols
            part = im.crop((xs[col], rows[row], xs[col+1], rows[row+1]))
            bounds = part.getchannel("A").point(lambda v: 255 if v>90 else 0).getbbox()
            if not bounds:
                raise ValueError(f"Missing {kind}/{name}")
            result[name] = part.crop(bounds)
    return result


class Outfit:
    def __init__(self, kind, art=None):
        self.art = sheet(kind) if art is None else art
        self.name = PACKS[kind]
        self.parts = {}
        self.images = {}
        self.looks = {}

    def place(self, sym, i, x, y, w, h, pic, hold=1):
        piece = pic.copy()
        piece.thumbnail((max(58, round(w*.75)), max(58, round(h*.75))), Image.Resampling.LANCZOS)
        key = piece.size, sha256(piece.tobytes()).digest()
        self.images.setdefault(key, piece)
        self.parts.setdefault(sym, []).append((i,hold,x,y,w,h,key))

    def save(self, out, extra=None):
        atlas = arrange(self.images, 1024)
        data = build_bytes(self.name, self.parts, [atlas])
        package = archive_bytes([("build.bin", data), ("atlas-0.tex", encode_ktex(atlas[0]))])
        if extra is not None:
            package = append_project_page(package, extra)
        (out/(self.name+".zip")).write_bytes(package)
        with ZipFile(out/(self.name+".zip")) as z:
            build = Build(z.read("build.bin"))
        print(self.name,len(build.frames),sum(map(len,build.frames.values())),len(package),flush=True)


def paint_on(base, part, box):
    """Expand outside the original rectangle without moving its registration."""
    x,y,w,h,pic = base
    u,v,r,b = box
    left,top = min(0,u),min(0,v)
    right,bottom = max(1,r),max(1,b)
    W,H = pic.size
    art = Image.new("RGBA",(round((right-left)*W),round((bottom-top)*H)))
    art.alpha_composite(pic,(round(-left*W),round(-top*H)))
    accessory = part.resize((round((r-u)*W),round((b-v)*H)),Image.Resampling.LANCZOS)
    art.alpha_composite(accessory,(round((u-left)*W),round((v-top)*H)))
    return (x+w*(left+right-1)/2,y+h*(top+bottom-1)/2,w*(right-left),h*(bottom-top),art)


def pigman(outfit):
    from pigman_evolution import compile_parts
    compile_parts(outfit)


def bee(outfit):
    build,tex = load_build(ROOT/"anim"/"pc_bee_skin.zip")
    for j, skin in enumerate(BEES):
        style = ("leaf","wax","flower")[j]
        look = outfit.looks[skin] = {"face":style}
        for row in build.frames["face"]:
            face = build.sprite(row,tex)
            box = ((.07,-.19,.93,.34),(-.07,-.37,1.07,.34),(-.04,-.42,1.04,.37))[j]
            outfit.place(style,row[0],*paint_on((*row[2:6],face),outfit.art[style],box),row[1])
        if j:
            look["body"] = abdomen = "milk" if j==2 else "hive"
            outfit.place(abdomen,0,3,33,82,118,outfit.art[abdomen])
        if j==2:
            look["stinger"] = "bud"
            outfit.place("bud",0,0,18,40,56,outfit.art["bud"])


def hound(outfit):
    for skin,(_,_,style) in SKINS.items():
        if skin == "pc_hound_skin":
            # The Klei-compiled upper jaw includes the braid. Inherit native eyes and ears.
            outfit.looks[skin] = {"hound_upperjaw": "pc_hound_braid"}
            continue
        if skin == "pc_hound_alpha_skin":
            outfit.looks[skin] = leader_parts("pc_pack_scar")
            continue
        build,tex = load_build(ROOT/"anim"/(skin+".zip"))
        look = outfit.looks[skin] = {}
        slots = ["hound_upperjaw","hound_eye","hound_ear"]
        if style not in ("fire","ice"):
            slots.append("hound_body")
        if style in ("ash","fang"):
            slots.append("hound_lowerjaw")
        for slot in slots:
            tag = style+"_"+slot.removeprefix("hound_")
            look[slot] = tag
            for row in build.frames[slot]:
                i,hold = row[:2]
                base = (*row[2:6],build.sprite(row,tex))
                if slot == "hound_ear":
                    piece = "twin" if style in ("split","keeper") else "leaf"
                    base = paint_on(base,outfit.art[piece],(-.22,.37,1.22,.94))
                if slot == "hound_upperjaw" and i != 2:
                    hat = {"chef":"bonnet","warden":"patrol"}.get(style,"band")
                    box = (.03,-.28,.88,.28) if hat!="band" else (.06,-.04,.84,.24)
                    if i == 1:
                        box = (.14,-.32,.86,.26) if hat!="band" else (.14,-.09,.86,.21)
                    base = paint_on(base,outfit.art[hat],box)
                if slot == "hound_body":
                    collar = {"chef":"spoon","warden":"crystal","keeper":"ring"}.get(style)
                    if collar:
                        front = i in (1,2,8,12,13)
                        box = (.06,.15,.94,.64) if front else (.38,.06,.97,.73)
                        base = paint_on(base,outfit.art[collar],box)
                outfit.place(tag,i,*base,hold)
    outfit.looks["pc_hound_tusk_skin"] = leader_parts("pc_pack_tusk")
    return (ROOT/"art_raw/parts/hound_braid/pc_hound_braid.zip").read_bytes()


class MouthPreview:
    """Match the leader's runtime symbol tint, without altering the native atlas."""
    def __init__(self, build, factors):
        self.build, self.frames, self.factors = build, build.frames, factors

    def sprite(self, row, textures):
        channels = self.build.sprite(row, textures).split()
        return Image.merge("RGBA", [ch.point(lambda x: round(x*m))
                                    for ch,m in zip(channels,self.factors,strict=True)])


def review(kind, out, dst, looks):
    board = Board(kind,dst,out)
    patches = {PACKS[kind]:load_build(out/(PACKS[kind]+".zip"))}
    if kind=="hound":
        patches[LEADER_PACK] = load_build(out/(LEADER_PACK+".zip"))
        leader = json.loads((ROOT/"tools/art/pack-coats.json").read_text())
    idle = "idle"
    travel = "walk_loop" if kind=="bee" else "run_loop"
    turn = travel if kind=="bee" else idle
    poses = [(idle,1,0),(turn,8,0),(turn,2,0),(travel,1,4),("atk",1,6),("sleep_loop",1,2)]
    for page in range(0,len(looks),5):
        items = list(looks.items())[page:page+5]
        canvas = Image.new("RGB",(984,156*len(items)+48),"#e5d8be")
        pen=ImageDraw.Draw(canvas)
        pen.rectangle((0,0,983,47),fill="#203832")
        for n,text in enumerate(("侧向","正向","背向","移动","普攻","睡眠")):
            pen.text((n*164+82,23),text,font=font(17),anchor="mm",fill="#fff0c8")
        for j,(skin,look) in enumerate(items):
            if kind=="bee":
                origin = "bee_build"
            elif skin.startswith("pc_hound_"):
                origin = leader["base"]
            else:
                origin = SKINS[skin][0]
            patch = patches[LEADER_PACK if skin in LEADERS else PACKS[kind]]
            b,t = load_build(dst/"data/anim"/(origin+".zip"))
            over = {ident(k):(*patch,v) for k,v in look.items()}
            if skin in LEADERS:
                over[ident("hound_maw")] = (MouthPreview(b,leader["native_maw_mult"]),t,"hound_maw")
            for col,(name,face,at) in enumerate(poses):
                fps,frames = board.clip(name,face)
                bounds,layers = frames[at%len(frames)]
                scale = {"hound":.54,"bee":1.5}[kind]
                img=composite(b,t,(bounds,layers),(630,710),scale,overrides=over)
                img=img.crop(img.getchannel("A").getbbox())
                img.thumbnail((159,127), Image.Resampling.LANCZOS)
                canvas.paste(img,(col*164+(164-img.width)//2,48+j*156+127-img.height),img)
            pen.text((8,178+j*156),LABELS[skin],font=font(15,True),fill="#263833")
            pen.line((0,203+j*156,984,203+j*156),fill="#b4a687")
        save_thumb(canvas,out.parent/(kind+str(page//5)+".webp"))


def write_catalog(out, looks):
    import re
    # Replace only compiled parts. Preserve unrelated species and hand-tuned UI/world palettes.
    text = (ROOT/"scripts/palcraft/companion_parts.lua").read_text()
    for skin,(pack,parts) in looks.items():
        fields = ", ".join(f'{k}="{v}"' for k,v in sorted(parts.items()))
        prefix = f'    {skin} = {{ pack="{pack}", parts={{'
        text, count = re.subn('^'+re.escape(prefix)+r'[^}]*}', prefix+' '+fields+' }', text, flags=re.M)
        if count != 1:
            raise ValueError(f"Expected one catalog entry for {skin}")
    (out/"companion_parts.lua").write_text(text)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--dst",type=Path,default=DEFAULT_DST)
    parser.add_argument("--only",choices=list(PACKS))
    args=parser.parse_args()
    out=args.out.resolve()/"anim"
    if out.is_relative_to(ROOT) and not out.is_relative_to(ROOT/".tmp"):
        parser.error("Compile outside the repository or into .tmp/")
    out.mkdir(parents=True,exist_ok=False)
    looks={}
    for key,make in (("pigman",pigman),("bee",bee),("hound",hound)):
        if args.only and key!=args.only:
            continue
        kit=Outfit(key)
        extra = make(kit)
        kit.save(out,extra)
        if key == "hound":
            spec = json.loads((ROOT/"tools/art/pack-coats.json").read_text())
            source = ROOT/spec["root"]/spec["build"]
            package = source.read_bytes()
            if source.name != LEADER_PACK+".zip" or sha256(package).hexdigest() != spec["sha256"]:
                raise ValueError("Unregistered leader Build; check the SCML export and art manifest")
            (out/source.name).write_bytes(package)
        for skin,parts in kit.looks.items():
            looks[skin]=(LEADER_PACK if skin in LEADERS else kit.name,parts)
        if key != "pigman":
            review(key,out,args.dst,kit.looks)
    if args.only in (None, "pigman"):
        from pigman_evolution import native_preview
        write_catalog(out.parent,looks)
        plates = out.parent/"pigman"
        native_preview(args.dst, plates, out/"pc_swine_contract.zip", out.parent/"companion_parts.lua")
        (out.parent/"pigman0.webp").write_bytes((plates/"native.webp").read_bytes())
    if not args.only:
        digests = {name: sha256((out/(name+".zip")).read_bytes()).hexdigest() for name in (*PACKS.values(),LEADER_PACK)}
        (out.parent/"outfits.json").write_text(json.dumps(digests,indent=2)+"\n")
