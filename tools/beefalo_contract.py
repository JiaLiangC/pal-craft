"""Compile the ox contract and render a review on the native animation bank.

Only the local preview renderer reads the game's textures. The exported Build
contains project artwork only. Never install a candidate into the live anim/.
"""
import argparse
import json
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile

from PIL import Image, ImageOps, ImageDraw, ImageChops

from beefalo_plate import BaseCoat
from build_beefalo_skin import approved_coat
from build_native_skins import arrange, build_bytes
from pilot_preview import Board, Tile, save_thumb, font
from vanilla_skin import Build, DEFAULT_DST, ROOT, archive_bytes, composite, encode_ktex, ident, load_build

BUILD = "pc_ox_contract"
MANE, HORN = "beefalo_headbase", "beefalo_antler"
SADDLE = "swap_saddle"
BEARD = "beefalo_beard"
LOOKS = {
    "bond": {MANE: "pc_leaf"},
    "caravan": {MANE: "pc_trail", HORN: "pc_gilt"},
    "guard": {MANE: "pc_visor", HORN: "pc_iron", BEARD: "pc_beard"},
}
BAYS = ("pc_empty", "pc_half", "pc_full")
PLATES = ("pc_plate", "pc_plate_half", "pc_plate_full")
# Extra canvas for the swept tips and shield point, not whole-part scaling.
TIP_OUT, TIP_UP, BROW_DIP = .09, .28, .14
# (flap centre x, saddle roll y, width, drop, load centre x) in swap_saddle space.
# The bank already pitches the side-run socket and occludes the rear with the rump.
MOUNTS = ((-189, -281, 537, 495, -119), (-326, -296, 467, 427, -308),
          (-100, -392, 549, 386, -100))


def read_parts(sheet_name):
    data = json.loads((ROOT / "tools/art" / (sheet_name + ".json")).read_text())
    source = ROOT / "art_raw" / data["sheet"]
    if sha256(source.read_bytes()).hexdigest() != data["sha256"]:
        raise ValueError("Register a revised sheet before changing the cut lines")
    parts = {}
    with Image.open(source) as sheet:
        if sheet.mode != "RGBA" or list(sheet.size) != data["actual_size"]:
            raise ValueError("Expected the registered transparent ox accessory sheet")
        cuts, ys = data["columns"], data["rows"]
        for slot, name in enumerate(data["pieces"]):
            row, col = divmod(slot, 3)
            xs = cuts[row] if isinstance(cuts[0], list) else cuts
            art = sheet.crop((xs[col], ys[row], xs[col+1], ys[row+1]))
            bounds = art.getchannel("A").point(lambda a: 255 if a > 12 else 0).getbbox()
            if not bounds:
                raise ValueError(f"Empty accessory: {name}")
            parts[name] = art.crop(bounds)
    return parts


def fit(canvas, part, box):
    left, top, right, bottom = (round(n * dim) for n, dim in zip(box, canvas.size * 2))
    image = part.resize((right-left, bottom-top), Image.Resampling.LANCZOS)
    canvas.alpha_composite(image, (left, top))


def shape_iron(part, *, horn):
    """Reshape only the tip or brow, keeping the rivets and ties registered."""
    w, h = part.size
    if horn:
        # The extra span is mostly vertical so that the tip clears the
        # shoulder. The last third (ivory socket) keeps its exact dimensions.
        add_x, add_y = round(w*TIP_OUT), round(h*TIP_UP)
        pivot = round(w*.66)
        part = ImageOps.expand(part, (0, add_y, 0, 0))
        fixed = 0

        def column(x):
            t = min(1, x/(pivot+add_x))
            src = x-add_x*t
            y = add_y*(1-t)**2
            return src, y, src, y+part.height
    else:
        # Only the central lower edge dips, leaving the eye lanes unchanged.
        add_x, add_y = 0, round(h*BROW_DIP)
        part = ImageOps.expand(part, (0, 0, 0, add_y))
        fixed = round(h*.39)

        def column(x):
            dip = add_y*max(0, 1-abs(x/w-.5)/.16)
            return x, fixed, x, part.height-dip
    size = w+add_x, h+add_y
    mesh = [((0,0,w,fixed), (0,0,0,fixed,w,fixed,w,0))] if fixed else []
    for left in range(0, size[0], 4):
        right = min(left+4, size[0])
        x0, y0, x1, y1 = column(right)
        mesh.append(((left, fixed, right, size[1]), column(left)+(x1, y1, x0, y0)))
    return part.transform(size, Image.Transform.MESH, mesh, Image.Resampling.BICUBIC)


def forge_parts():
    parts = read_parts("beefalo-guard")
    for name, sprite in parts.items():
        if name == "beard":
            continue
        # Preserve the ink blacks, but separate the teal ties and cloth
        # from cold steel under the warm ambient light in the world.
        r, g, b, alpha = sprite.split()
        teal = ImageChops.subtract(g, r).point(lambda x: min(255, max(0, x-2)*22))
        mid = lambda v: min(255, max(0, (v-15)*1.32+10))
        iron = Image.merge("RGB", (r.point(mid), g.point(mid), b.point(mid)))
        fabric = Image.merge("RGB", (r, g.point(lambda v: v*2.15), b.point(lambda v: v*1.83)))
        parts[name] = Image.composite(fabric, iron, teal)
        parts[name].putalpha(alpha)
    parts["visor"] = shape_iron(parts["visor"], horn=False)
    return parts


def mane(undercoat, ornament, index, variant):
    # Reuse only the registered project mane. Leave the game's separate
    # expression, eye, jaw, muzzle, tail and body tracks entirely alone.
    guard = variant == "visor"
    trail = variant == "trail"
    light = "#c5b99f" if guard else "#e3c89c" if trail else "#e0d6ba"
    art = ImageOps.colorize(ImageOps.grayscale(undercoat), "#201918", light)
    art.putalpha(undercoat.getchannel("A"))
    running = index == 3
    x = .58 if running else .50
    w = .79 if running else .87
    # Grow around the native face. Keep the brow at its original socket even
    # when the hair extends above the skull or below the cheeks.
    width, height = art.size
    pad = round(width*(.06 if guard else .05 if trail else 0))
    top = round(height*(.22 if guard else .09 if trail else 0))
    bottom = round(height*.115) if trail and not running else 0
    art = art.resize((width+2*pad, height+top+bottom), Image.Resampling.LANCZOS)
    if guard:
        w = .82 if running else .92
    y0, y1 = (-.12, .34+.46*BROW_DIP) if guard else (-.01, .37)
    fit(art, ornament, ((pad+(x-w/2)*width)/art.width, (top+y0*height)/art.height,
                        (pad+(x+w/2)*width)/art.width, (top+y1*height)/art.height))
    return art, 0, (bottom-top)/2


def horn(size, part, index, iron):
    # The forged sleeve and the ivory root are one painting. Preserve its
    # facets and forward bend. Index 2 is the foreshortened far horn.
    w, h = size
    far = index == 2
    width = round(w*(.79 if far else .96 if iron else 1.09))
    height = round(h*(.70 if iron else .77))
    if iron:
        # The original ivory section takes only the last fifth of the
        # sheet. Allow for the mane occluding its innermost edge.
        edge = round(part.width*.79)
        root = part.crop((edge,0,part.width,part.height))
        sleeve = part.crop((0,0,edge,part.height))
        part = Image.new("RGBA", (round(edge/.67),part.height))
        part.paste(sleeve)
        part.paste(root.resize((part.width-edge,part.height), Image.Resampling.LANCZOS), (edge,0))
    if iron:
        part = shape_iron(part, horn=True)
        width, height = round(width*(1+TIP_OUT)), round(height*(1+TIP_UP))
    art = part.resize((width, height), Image.Resampling.LANCZOS)
    # The lowered side-run head projects farther forward than the near
    # socket. Seat the cut end of the bone under the mane, not on the plate.
    dx_root, dy_root = (35, 12)
    if iron:
        dx_root, dy_root = (47, -42) if index == 3 else (-12, -12)
    right = w*(.96 if far else .90) + (0 if far else dx_root)
    bottom = h*.96 + (0 if far else dy_root)
    dx = right-(width+w)/2
    if index == 1:
        art = ImageOps.mirror(art)
        dx = -dx
    return art, dx, bottom-(height+h)/2


def saddle(parts, view, load):
    cx, _, span, drop, centre = MOUNTS[view]
    art = Image.new("RGBA", (span, round(drop*4/3)))
    # The three-quarter sheet hides its lamp behind the near horn on frame 0.
    # Project the same outward-facing pannier for the shared walk and pitched run.
    saddle_art = parts["rear"] if view == 2 else ImageOps.mirror(parts["side"])
    fit(art, saddle_art, (0, .25, 1, 1))
    x = .5 + (centre-cx)/span
    if load == 1:
        fit(art, parts["half"], (x-.28, .19, x+.28, .355))
    elif load == 2:
        fit(art, parts["full"], (x-.35, .111, x+.35, .37))
    return art


def armour(parts, view, load):
    # Keep the same lower edge and socket in all three loads. No riding seat.
    cx, top, span, drop = ((-198,-259,552,365), (-312,-252,446,329),
                           (-108,-368,576,305))[view]
    art = Image.new("RGBA", (span, drop+120))
    plate = parts[("plate_front", "plate_side", "plate_rear")[view]]
    art.alpha_composite(plate.resize((span,drop), Image.Resampling.LANCZOS), (0,120))
    if load:
        x = (.61, .52, .5)[view]
        w, h = (.48, 76) if load == 1 else (.57, 136)
        fit(art, parts["half" if load == 1 else "full"],
            (x-w/2, (166-h)/art.height, x+w/2, 166/art.height))
    return cx, top+(drop-120)/2, art


def compile_delta(dst):
    with ZipFile(dst / "data/anim/beefalo_build.zip") as z:
        ref = Build(z.read("build.bin"))
    painter = BaseCoat(approved_coat())
    images, bind = {}, {}

    def register(symbol, i, hold, cx, cy, w, h, picture, raster):
        # Keep socket coordinates in world art units, independent of atlas downsampling.
        l, t, r, b = picture.getchannel("A").getbbox()
        sx, sy = w / picture.width, h / picture.height
        cx += (l + r - picture.width) * sx / 2
        cy += (t + b - picture.height) * sy / 2
        piece = picture.crop((l, t, r, b))
        piece.thumbnail((raster, raster), Image.Resampling.LANCZOS)
        key = (piece.size, sha256(piece.tobytes()).digest())
        images.setdefault(key, piece)
        bind.setdefault(symbol, []).append((i, hold, cx, cy, (r-l)*sx, (b-t)*sy, key))

    parts = read_parts("beefalo-contract")
    parts.update(forge_parts())
    for key, variants in ((MANE, ("leaf", "trail", "visor")), (HORN, ("gilt", "iron"))):
        for i, hold, cx, cy, w, h, *_ in ref.frames[key]:
            size = (round(w), round(h))
            undercoat = painter(key, i, size) if key == MANE else None
            for variant in variants:
                if key == MANE:
                    ornament = parts["visor" if variant == "visor" else "leaf"]
                    art, dx, dy = mane(undercoat, ornament, i, variant)
                else:
                    art, dx, dy = horn(size, parts[variant], i, variant == "iron")
                register("pc_" + variant, i, hold, cx+dx, cy+dy, art.width, art.height,
                         art, 246 if key == MANE else 136)
    for i, hold, cx, cy, w, h, *_ in ref.frames[BEARD]:
        # This socket dips under the chin while grazing; keep the tuft short.
        register("pc_beard", i, hold, cx, cy-h*.55, w*.78, h*.44, parts["beard"], 88)
    for idx, (cx, roll, span, drop, centre) in enumerate(MOUNTS):
        for load, sym in enumerate(PLATES):
            x, y, plate = armour(parts, idx, load)
            register(sym, idx, 1, x, y, plate.width, plate.height, plate, 210)
        for load, sym in enumerate(BAYS):
            register(sym, idx, 1, cx, roll+drop/3, span, drop*4/3, saddle(parts, idx, load), 215)
        for name, width, height in (("half", 224, 96), ("full", 248, 202)):
            register("pc_parcel_" + name, idx, 1, centre, roll+95-height/2, width, height, parts[name], 160)
    atlas = arrange(images, 1024)
    bild = build_bytes(BUILD, bind, [atlas])
    return archive_bytes([("build.bin", bild), ("atlas-0.tex", encode_ktex(atlas[0]))])


def reel(folder, pose, board):
    """Compare the three assembled looks on one clock, without simulating gameplay."""
    from imageio_ffmpeg import write_frames
    output = folder.parent / "beefalo-contract.mp4"
    stream = write_frames(str(output), (1152, 480), fps=30, codec="libx264", quality=6,
                          output_params=["-movflags", "+faststart", "-threads", "3"])
    takes = [
        ("idle_loop", 1, 0, "待机", 1), ("walk_pre", 1, 0, "起步", 1),
        ("walk_loop", 1, 1, "侧向行走", 1), ("walk_loop", 16, 2, "背向行走", 1),
        ("walk_pst", 16, 2, "收步", 1), ("run_pre", 1, 2, "起跑", 1),
        ("run_loop", 1, 2, "负重奔跑", 3), ("run_pst", 1, 2, "制动", 1),
        ("graze_loop", 1, 0, "卸空后吃草", 2), ("atk_pre", 1, 0, "起手", 1),
        ("atk", 1, 0, "攻击", 1), ("bellow", 1, 0, "吼叫", 1),
        ("idle_loop", 1, 0, "特殊变异", 1),
    ]
    stream.send(None)
    try:
        for clip, facing, load, title, repeats in takes:
            fps, frames = board.clip(clip, facing)
            bg = Image.new("RGB", (1152,480), "#e6dbc3")
            pen = ImageDraw.Draw(bg)
            pen.rectangle((0,0,1151,71),fill="#233932")
            pen.text((26,34), "皮弗娄牛   /   "+title,font=font(25,True),fill="#fff2d2",anchor="lm")
            pen.text((1124,34), f"{clip}    {fps:g} fps    /    离线装配 · 非实机",
                     font=font(17),fill="#ddc18c",anchor="rm")
            for x, name in zip((192,576,960), ("一阶伙伴", "商队头牛", "铁角护卫")):
                pen.line((x-161,375,x+161,375),fill="#ac9d80",width=2)
                pen.text((x,413),name,font=font(22,True),anchor="mm",fill="#263830")
            pen.text((576,450),("两分支空载","两分支半载","两分支满载")[load],font=font(16),anchor="mm",fill="#71552d")
            for tick in range(round(len(frames)*repeats*30/fps)):
                frame = bg.copy()
                for x, look in zip((192,576,960), ("bond","caravan","guard")):
                    # One fixed lens for all poses, including the wide forward run.
                    t = pose(look, "", clip, int(tick*fps/30)%len(frames), facing, load,
                             title == "特殊变异", zoom=.255)
                    l, top, _, _ = t.box
                    frame.paste(t.image,(x-41+l,374+top),t.image)
                stream.send(frame.tobytes())
    finally:
        stream.close()


def review(dst, folder, video=False):
    board = Board("beefalo", dst, folder)
    stock, textures = load_build(dst / "data/anim/beefalo_build.zip")
    patch = board.build(BUILD)
    def pose(form, label, clip, frame, facing=1, load=0, shiny=False, zoom=.4, bare=False):
        _, layers = board.clip(clip, facing)[1][frame]
        lookup = dict(LOOKS[form])
        if form in ("caravan", "guard") and not bare:
            lookup[SADDLE] = (BAYS if form == "caravan" else PLATES)[load]
        else:
            layers = [r for r in layers if r[0] != ident(SADDLE) and r[2] != ident("SADDLE")]
        overrides = {ident(k): (*patch, sym) for k, sym in lookup.items()}
        if shiny:
            overrides[ident("beefalo_body")] = stock, blue, "beefalo_body"
        bounds = (0, (600-18-440)/zoom, 0, 0)
        art = composite(stock, textures, (bounds, layers), (700, 600), zoom, overrides=overrides)
        x, y, r, b = art.getchannel("A").getbbox()
        return Tile(label, art.crop((x, y, r, b)), (x-350, y-440, r-350, b-440))

    poses = [("待机", "idle_loop", 71), ("行走", "walk_loop", 18),
             ("背向", "walk_loop", 18, 16), ("侧跑", "run_loop", 5),
             ("吃草", "graze_loop", 15), ("普攻", "atk", 11)]
    rows = []
    for form, title, info in (("bond", "一阶伙伴", "叶结头带 · 原生身体与双角"),
                              ("caravan", "商队头牛", "长鬃 · 横展金环角 · 商队侧鞍"),
                              ("guard", "铁角护卫", "锻铁冲角 · 贴眉护额 · 低背甲")):
        rows.append((title, info, [pose(form, *p) for p in poses]))
    for form, title, note in (("caravan", "商队货物", "卸空保留卷包与提灯"),
                              ("guard", "护卫兼职", "卸空保留背甲与战帘")):
        rows.append((title, note, [
            pose(form, label, clip, frame, face, load) for label, clip, frame, face, load in
            (("半载", "walk_loop", 18, 1, 1), ("满载", "walk_loop", 18, 1, 2),
             ("正向", "walk_loop", 18, 64, 2), ("背向", "walk_loop", 18, 16, 2),
             ("侧跑", "run_loop", 5, 1, 2), ("卸空", "walk_loop", 18, 1, 0))]))
    blue = []
    for texture in textures:
        channels = list(texture.split())
        for i, factor in enumerate((.70,.84,1)):
            channels[i] = channels[i].point([round(v*factor) for v in range(256)])
        blue.append(Image.merge("RGBA", channels))
    rows.append(("特殊变异", "仅躯干偏色 · 头饰、职业件与鞍具保留原色", [
        pose(form, label, "walk_loop", 18, shiny=True, load=load)
        for form, label, load in (("bond","一阶",0), ("caravan","空鞍",0), ("caravan","半载",1),
                                  ("caravan","满载",2), ("guard","铁角",0))]))
    detail = Image.new("RGB", (960, 548), "#e5dac3")
    pen = ImageDraw.Draw(detail)
    pen.rectangle((0,0,959,57), fill="#223b36")
    pen.text((22,13),"皮弗娄牛   /   头部契约与进化",font=font(22,True),fill="#ffeaca")
    pen.text((936,30),"原生步态   ·   离线合成",anchor="rm",font=font(15),fill="#eac283")
    pen.rectangle((0,372,959,547), fill="#cbbd9f")
    pen.text((480,393), "卸下鞍具与背甲的剪影   /   仅作轮廓对照，非游戏空载状态",
             font=font(15), fill="#473929", anchor="mm")
    for i, (form,title) in enumerate((("bond","一阶伙伴"), ("caravan","商队头牛"), ("guard","铁角护卫"))):
        x = i*320+160
        t = pose(form,title,"walk_loop",18,zoom=.36)
        a,b,r,_ = t.box
        pen.line((x-136,310,x+136,310),fill="#b2a285")
        detail.paste(t.image,(x-(r-a)//2,310+b),t.image)
        pen.text((x,339),title,anchor="mm",font=font(19,True),fill="#24342f")
        bare = pose(form, title, "walk_loop", 18, zoom=.19, bare=True)
        detail.paste("#24342f", (x-bare.image.width//2, 532+bare.box[1]), bare.image.getchannel("A"))
    save_thumb(detail, folder.parent/"beefalo-detail.webp")
    if video:
        reel(folder, pose, board)
    return board.layout(rows, "头部契约 · 三形态")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--dst", type=Path, default=DEFAULT_DST)
    cli.add_argument("--out", type=Path, required=True)
    cli.add_argument("--video", action="store_true", help="also produce an offline MP4 (imageio-ffmpeg)")
    args = cli.parse_args()
    out = args.out.resolve()
    if out.is_relative_to(ROOT) and not out.is_relative_to(ROOT/".tmp"):
        cli.error("Use an isolated destination outside the repo or under .tmp/")
    package = compile_delta(args.dst)
    folder = out / "anim"
    folder.mkdir(parents=True, exist_ok=False)
    (folder / (BUILD + ".zip")).write_bytes(package)
    print(f"{BUILD}: {len(package)} bytes", flush=True)
    save_thumb(review(args.dst, folder, args.video), out/"beefalo-contract.webp")
    (out / "pc_ox_contract.sha256").write_text(sha256(package).hexdigest()+"\n")
