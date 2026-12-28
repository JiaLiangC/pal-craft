"""Pigman-only biological outfits and local, native ANIM/BILD review boards.

Native textures remain in memory for offline review and never enter an outfit
archive. This module does not launch the game or execute any tests.
"""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageEnhance

from layer_cut import cut_source
from pilot_preview import font, save_thumb
from vanilla_skin import DEFAULT_DST, ROOT, animations, composite, ident, load_build

PIGS = ("pc_pigman_skin", "pc_pigman_forest_foreman_skin", "pc_pigman_moon_pig_skin")
HEADS = ("pc_ear_knot", "pc_foreman_mane", "pc_lunar_crest")
RENDER_SIZE, RENDER_ROOT = (1400, 1250), (700, 950)


def registered_sheet(spec):
    path = ROOT/"art_raw"/spec["sheet"]
    if sha256(path.read_bytes()).hexdigest() != spec["sha256"]:
        raise ValueError(f"Unregistered headpiece sheet: {path}")
    with Image.open(path) as image:
        return image.convert("RGBA")


def foreman_parts(spec, mounts, knots):
    sheet = registered_sheet(spec)
    pieces, centers = [], []
    for i, (box, root, (cx,cy,w), knot) in enumerate(zip(
            spec["bounds"], spec["roots"], mounts, knots, strict=True)):
        h = w*knot.height/knot.width
        leaf = knot.resize((round(w),round(h)),Image.Resampling.LANCZOS)
        mane = sheet.crop(box)
        mane = mane.resize(tuple(round(n*spec["scale"]) for n in mane.size),Image.Resampling.LANCZOS)
        if i == 2:
            mane = mane.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        # Grow the canvas around the original ear knot, never fit either piece to the other.
        x0, y0 = cx-w/2, cy-h/2
        dx, dy = round(root[0]-mane.width/2-x0), round(root[1]-mane.height-y0)
        left, top = min(0,dx), min(0,dy)
        width = max(leaf.width,dx+mane.width)-left
        height = max(leaf.height,dy+mane.height)-top
        composite_piece = Image.new("RGBA",(width,height))
        composite_piece.alpha_composite(mane,(dx-left,dy-top))
        composite_piece.alpha_composite(leaf,(-left,-top))
        centers.append((x0+left+width/2,y0+top+height/2,width))
        pieces.append(composite_piece)
    return centers, pieces


def load_parts(spec):
    recipe = ROOT/spec["recipe"]
    info = json.loads(recipe.read_text())
    source = ROOT/info["source"]
    if sha256(source.read_bytes()).hexdigest() != info["source_sha256"]:
        raise ValueError("Unregistered pigman profile")
    _, layers, _, _ = cut_source(source, recipe, (1,1), 0)
    reg = info["side_preview"]
    side = layers[reg["layer"]]
    side = side.crop(side.getbbox())
    side = side.crop((0, 0, reg["visible_width_from_alpha_left"], side.height))
    sheet = registered_sheet(spec)

    def trim(row):
        part = sheet.crop((0, row*sheet.height//2, sheet.width, (row+1)*sheet.height//2))
        bounds = part.getchannel("A").point(lambda v: 255 if v >= 20 else 0).getbbox()
        if not bounds:
            raise ValueError(f"Missing ear knot row {row}")
        return part.crop(bounds)

    # The native rear track mirrors swap_hat. Keep the leaves on the same ear.
    knots = [trim(0), side, trim(1).transpose(Image.Transpose.FLIP_LEFT_RIGHT)]
    mounts = [spec["front"], (*reg["center"], reg["width"]), spec["back"]]
    moon = registered_sheet(spec["moon"])
    crests = [moon.crop(box) for box in spec["moon"]["bounds"]]
    return {HEADS[0]: (mounts, knots), HEADS[1]: foreman_parts(spec["foreman"], mounts, knots),
            HEADS[2]: (spec["moon"]["mounts"], crests)}


def compile_parts(outfit):
    for skin, symbol in zip(PIGS, HEADS, strict=True):
        outfit.looks[skin] = {"swap_hat": symbol}
    for symbol, (mounts, pictures) in outfit.art.items():
        for i, ((x,y,w), picture) in enumerate(zip(mounts, pictures, strict=True)):
            outfit.place(symbol, i, x, y, w, w*picture.height/picture.width, picture)


class Review:
    def __init__(self, dst, package):
        self.dst = dst / "data/anim"
        self.patch = load_build(package)
        self.tracks = {}
        for source in ("ds_pig_basic", "ds_pig_actions", "ds_pig_attacks", "werepig_basic", "werepig_actions"):
            for name, face, fps, frames in animations(self.dst / (source+".zip"), bank_name="pigman"):
                self.tracks.setdefault(name, []).append((face, fps, frames))
        self.bases = {name: load_build(self.dst/(name+".zip")) for name in ("pig_build", "werepig_build")}

    def clip(self, name, face):
        return next((fps, frames) for mask, fps, frames in self.tracks[name] if mask & face)

    def pose(self, skin, look, name, face=1, at=0):
        origin = "werepig_build" if skin == PIGS[2] else "pig_build"
        base, textures = self.bases[origin]
        over = {ident(k): (*self.patch, v) for k, v in look.items()}
        hidden = {ident(k) for k in ("ARM_carry", "ARM_ carry_up", "ARM_carry_up", "belt")}
        _, frames = self.clip(name, face)
        _, layers = frames[at % len(frames)]
        layers = [r for r in layers if r[2] not in hidden]
        overlap = "pig_torso" if face == 2 else "pig_arm" if name == "atk" and face in (1,4,5) else None
        if overlap:
            depths = {r[0]: r[-1] for r in layers if r[0] in (ident("swap_hat"), ident(overlap))}
            if len(depths) == 2:
                layers = [(*r[:-1], depths[ident(overlap) if r[0] == ident("swap_hat") else ident("swap_hat")])
                          if r[0] in depths else r for r in layers]
                layers.sort(key=lambda r: r[-1])
        # The root is fixed for all poses, not derived from per-frame bounds.
        return composite(base, textures, ((0, RENDER_SIZE[1]-18-RENDER_ROOT[1], 0, 0), layers),
                         size=RENDER_SIZE, scale=1, overrides=over)


def closeups(renderer, out, index, key):
    board = Image.new("RGB", (1200, 803), "#e7dbc3")
    pen = ImageDraw.Draw(board)
    poses = [("正面","idle_loop",8,0), ("侧面","idle_loop",1,0), ("背面","idle_loop",2,0),
             ("跑动","run_loop",1,3), ("正面出力","atk",8,13), ("侧面出力","atk",1,13)]
    for i, (label, clip, face, frame) in enumerate(poses):
        pose = renderer.pose(PIGS[index], {"swap_hat": HEADS[index]}, clip, face, frame)
        cx, root = RENDER_ROOT
        cx += 73 if face == 1 else 0
        head = pose.crop((cx-164, root-397, cx+164, root-93))
        x, y = (i%3)*400, (i//3)*400
        board.paste(head, (x+36, y+18), head)
        pen.text((x+200,y+351), label, font=font(20,True), fill="#234139", anchor="mm")
    board.save(out/(key+".png"))
    save_thumb(board, out/(key+".webp"))


def native_preview(dst, out, contract=ROOT/"anim/pc_swine_contract.zip",
                   catalog=ROOT/"scripts/palcraft/companion_parts.lua"):
    rows = catalog.read_text().splitlines()
    renderer = Review(dst, contract)
    labels = ("收服伙伴", "林场领班", "月光狂猪")
    samples = (("正面", "idle_loop", 8, 0), ("侧面", "idle_loop", 1, 0),
               ("背面", "idle_loop", 2, 0), ("行走", "walk_loop", 1, 5),
               ("奔跑", "run_loop", 1, 3), ("空手出力", "atk", 1, 13))
    cells = []
    for skin, symbol in zip(PIGS, HEADS, strict=True):
        row = next(line for line in rows if line.strip().startswith(skin+" =")).split("world=")[0]
        look = dict(re.findall(r'(\w+)="([^"]+)"', re.search(r'parts=\{([^}]*)\}', row)[1]))
        if look != {"swap_hat": symbol} or 'pack="pc_swine_contract"' not in row:
            raise ValueError("Expected just the native headpiece: "+skin)
        moon = skin == PIGS[2]
        if moon:
            # Approximate UI-only colour operations, not the world's lighting.
            def colour(key):
                return tuple(map(float,re.search(r'\b'+key+r'=\{([^}]+)\}', row)[1].split(',')))
            saturation = float(re.search(r'\bsaturation=([\d.]+)', row)[1])
            brightness = float(re.search(r'\bbrightness=([\d.]+)', row)[1])
            build, textures = renderer.bases["werepig_build"]
            palette = []
            for tex in textures:
                channels = list(ImageEnhance.Color(tex).enhance(saturation).split())
                for i, (factor, add) in enumerate(zip(colour("tint")[:3], colour("add"))):
                    channels[i] = channels[i].point([min(255, round(v*brightness*factor+255*add)) for v in range(256)])
                palette.append(Image.merge("RGBA", channels))
            renderer.bases["werepig_build"] = (build, palette)
        for _, clip, face, at in samples:
            # The 15-frame werepig prelude precedes local attack frame 2.
            name = "were_"+clip if moon else clip
            frame = 2 if moon and clip == "atk" else at
            cel = renderer.pose(skin, look, name, face, frame)
            bounds = cel.getbbox()
            if not bounds:
                raise ValueError(f"No visible body: {skin} {name}")
            cells.append((cel.crop(bounds), bounds))

    # One viewing scale and one ground line for every pose. No per-part fitting.
    left = min(box[0] for _,box in cells)
    right = max(box[2] for _,box in cells)
    top = min(box[1] for _,box in cells)
    bottom = max(box[3] for _,box in cells)
    factor = min(213/(right-left), 210/(bottom-top))
    board = Image.new("RGB", (1470, 849), "#ede3ce")
    draw = ImageDraw.Draw(board)
    draw.rectangle((0, 0, 1470, 64), fill="#243a36")
    draw.text((60,32), "原生基底", anchor="mm", font=font(19,True), fill="#f9d791")
    for i, (label, *_) in enumerate(samples):
        draw.text((231+222*i,32), label, anchor="mm", font=font(20), fill="#fff7e0")
    for i, (image, box) in enumerate(cells):
        r,c = divmod(i, len(samples))
        y = 67 + 239*r
        if not c:
            draw.text((60,y+113),labels[r],font=font(19,True),fill="#243a36",anchor="mm")
            draw.line((16,y+235,1454,y+235),fill="#bcaf92")
        x = 231 + c*222 + round((box[0]-(left+right)/2)*factor)
        photo = image.resize(tuple(round(n*factor) for n in image.size), Image.Resampling.LANCZOS)
        board.paste(photo, (x,y+10+round((box[1]-top)*factor)), photo)
    draw.text((24,798),"离线姿势预览  /  同一倍率、同一地面线，不含世界光照。领班保留青金双叶，增加自然后梳硬鬃。",
              font=font(18),fill="#344d46")
    out.mkdir(parents=True, exist_ok=False)
    board.save(out/"native.png")
    save_thumb(board, out/"native.webp")
    # Larger labelled plates for phones. Use the same world origin in every cell.
    for i, key in enumerate(("base", "forest_foreman", "moon_pig")):
        tile = 480
        scale = min(1, (tile-30)/(right-left), (tile-64)/(bottom-top))
        detail = Image.new("RGB", (tile*2, 70+tile*3), "#ede3ce")
        draw = ImageDraw.Draw(detail)
        draw.rectangle((0, 0, detail.width, 69), fill="#243a36")
        draw.text((22,34), labels[i]+"  /  原生姿势 · 离线预览", anchor="lm",
                  font=font(26,True), fill="#fff7e0")
        for j,(label,*_) in enumerate(samples):
            image, box = cells[i*len(samples)+j]
            row, col = divmod(j,2)
            cx, y = tile*col+tile//2, 70+tile*row
            x = cx + round((box[0]-(left+right)/2)*scale)
            photo = image.resize(tuple(round(n*scale) for n in image.size), Image.Resampling.LANCZOS)
            detail.paste(photo, (x,y+12+round((box[1]-top)*scale)), photo)
            draw.text((cx,y+tile-30),label,anchor="mm",font=font(23,True),fill="#344d46")
        detail.save(out/(key+".png"))
        save_thumb(detail, out/(key+".webp"))
    closeups(renderer, out, 0, "ear-knot")
    closeups(renderer, out, 1, "mane")
    manifest = {
        "headpiece": HEADS[0],
        "contract": sha256(contract.read_bytes()).hexdigest(),
        "catalog": sha256(catalog.read_bytes()).hexdigest(),
        "files": {p.name:sha256(p.read_bytes()).hexdigest() for p in sorted(out.iterdir())},
    }
    (out/"native.json").write_text(json.dumps(manifest, indent=2)+"\n")
    print(out/"native.webp")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    preview = commands.add_parser("native-preview", help="Static in-memory review of the installed swine build")
    preview.add_argument("--dst", type=Path, default=DEFAULT_DST)
    preview.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    native_preview(args.dst, args.out)


if __name__ == "__main__":
    main()
