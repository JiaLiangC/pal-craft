#!/usr/bin/env python3
"""Offline fixed-base camp animation compiler (no tests, game or publishing).

Capture the untouched native contracts once with --capture-native. Generate art
separately, then compile with --twice. The immutable body and masked local cels
are separate BILD symbols, so the compressed foundation is shared by ALL frames.
"""
import argparse
import ctypes
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi, sin
import os
from pathlib import Path
import platform
from random import Random
from struct import pack, unpack_from
import sysconfig
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image, ImageChops, ImageDraw, ImageFilter, PngImagePlugin

from build_world import ident, next_power, string, symbols
import dxt5

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "art_raw/buildings_hd"
MANIFEST = ROOT / "tools/art/camp-anims.json"
CONTRACT = ART / "native-contract.json"
SHEET = Path("/tmp/wave11a-buildings-sheet.webp")
MAX_SIDE = 2048
MODEL = "gpt-image-2.6-sunburst"
LOCAL = "body_local"


def load_manifest():
    manifest = json.loads(MANIFEST.read_text())
    if (manifest["schema"] != 1 or manifest["model"] != MODEL
            or manifest["quality"] != "high" or manifest["grid"] != [4, 4]
            or manifest["working_cels"] != 12):
        raise ValueError("Changed source/model/grid contract")
    names = [name for item in manifest["buildings"].values() for name in item["packs"]]
    if len(names) != 16 or len(set(names)) != 16:
        raise ValueError("Expected exactly 16 distinct native packs")
    return manifest


def canonical(entry, level=0):
    """Use the SAME normalization/palette/outline as the existing world builder."""
    from art_pipeline import Asset, calibrate, clean_alpha, normalize, outline
    path = ROOT / "art_raw" / entry["master"]
    crate = entry["asset"] == "prop_pigking_crate"
    side = 256 if crate else 512
    asset = Asset(entry["asset"], "gear" if crate else "buildings", path,
                  (side, side), (.5, .5 if crate else .88), .08)
    palette = json.loads((ROOT / "tools/art/style-bible.json").read_text())["palette_rules"]
    with Image.open(path) as source:
        base = outline(calibrate(normalize(clean_alpha(source.convert("RGBA")), asset), palette))
    if level:
        pen = ImageDraw.Draw(base)
        for mark in range(level):
            x, y = base.width * (.37 + mark * .055), base.height * .65
            pen.polygon(((x, y-6), (x+5, y), (x, y+6), (x-5, y)),
                        fill="#B49A70", outline="#1D1B18")
    return base


def read_anim(data):
    if data[:8] != b"ANIM\x04\0\0\0":
        raise ValueError("Expected ANIM v4")
    position, clips = 24, {}
    for _ in range(unpack_from("<I", data, 20)[0]):
        length = unpack_from("<I", data, position)[0]
        position += 4
        name = data[position:position+length].decode()
        position += length
        facing, bank, fps, count = unpack_from("<BIfI", data, position)
        position += 13
        frames = []
        for _ in range(count):
            bounds = unpack_from("<4f", data, position)
            events, elements = unpack_from("<II", data, position+16)
            position += 24 + 4*events
            rows = [unpack_from("<III7f", data, position+i*40) for i in range(elements)]
            position += elements*40
            frames.append((bounds, rows))
        if name in clips:
            raise ValueError("Duplicate animation track")
        clips[name] = dict(facing=facing, bank=bank, fps=fps, frames=frames)
    return clips


def read_build(data):
    if data[:8] != b"BILD\x06\0\0\0":
        raise ValueError("Expected BILD v6")
    length = unpack_from("<I", data, 16)[0]
    name = data[20:20+length].decode()
    pos = 20+length
    atlases = unpack_from("<I", data, pos)[0]
    pos += 4
    if atlases != 1:
        raise ValueError("Expected one atlas")
    length = unpack_from("<I", data, pos)[0]
    if data[pos+4:pos+4+length] != b"atlas-0.tex":
        raise ValueError("Unexpected atlas name")
    pos += 4+length
    records = {}
    for _ in range(unpack_from("<I", data, 8)[0]):
        symbol, count = unpack_from("<II", data, pos)
        pos += 8
        records[symbol] = []
        for _ in range(count):
            records[symbol].append(unpack_from("<II4fII", data, pos))
            pos += 32
    count = unpack_from("<I", data, pos)[0]
    pos += 4
    vertices = [unpack_from("<6f", data, pos+24*i) for i in range(count)]
    if any(not (0 <= v[3] <= 1 and 0 <= v[4] <= 1) for v in vertices):
        raise ValueError("Atlas UV outside canvas")
    return name, records, vertices


def capture_native(manifest):
    if CONTRACT.exists() or manifest.get("native_packs"):
        raise ValueError("Native snapshot already exists; refusing overwrite")
    result = {}
    for entry in manifest["buildings"].values():
        for name in entry["packs"]:
            path = ROOT / "anim" / f"{name}.zip"
            raw = path.read_bytes()
            with ZipFile(BytesIO(raw)) as archive:
                clips = read_anim(archive.read("anim.bin"))
                build, records, _ = read_build(archive.read("build.bin"))
                tex = archive.read("atlas-0.tex")
            if list(clips) != manifest["clips"] or build != name:
                raise ValueError(f"{name}: unexpected original bank or clips")
            body = records[ident("body")][0]
            side = int(body[4])
            first = clips["idle"]["frames"][0]
            level = int(name[-1]) if "_lv" in name else 0
            base = canonical(entry, level)
            result[name] = dict(build=build, bank=ident(name), canvas=[side, side],
                world_bounds=first[0], matrix=first[1][0][3:9],
                pivot=[.5, .5 if side == 256 else .88],
                native_atlas=list(unpack_from("<HH", tex, 8)),
                native_zip_bytes=len(raw), native_zip_sha256=sha256(raw).hexdigest(),
                base_sha256=sha256(base.tobytes()).hexdigest(), footprint=list(base.getbbox()),
                master_sha256=sha256((ROOT/"art_raw"/entry["master"]).read_bytes()).hexdigest(),
                clips={key: dict(fps=value["fps"], frames=len(value["frames"]),
                    facing=value["facing"]) for key, value in clips.items()})
            print(f"CAPTURE {name}: {side}px, {list(clips)}, facing={clips['idle']['facing']}")
    ART.mkdir(parents=True, exist_ok=True)
    CONTRACT.write_text(json.dumps(result, indent=2)+"\n")


def region_mask(size, shapes, ground):
    mask = Image.new("L", size)
    pen = ImageDraw.Draw(mask)
    for kind, coords in shapes:
        if kind == "ellipse":
            pen.ellipse(coords, fill=255)
        elif kind == "polygon":
            pen.polygon([tuple(p) for p in coords], fill=255)
        else:
            raise ValueError(f"Unknown region shape: {kind}")
    mask = mask.filter(ImageFilter.GaussianBlur(.7))
    ImageDraw.Draw(mask).rectangle((0, ground, size[0], size[1]), fill=0)
    return mask


def clean_spa(base, entry):
    """Remove the master's two static tendrils, preserving all visible structure.

    The only reconstructed rock pixels are those formerly hidden by steam.
    Coordinates refer to the immutable native 512px registration, not the sheet.
    """
    plumes = [
        [(244,194),(229,198),(225,205),(225,212),(229,217),(241,223),
         (240,230),(233,234),(225,238),(219,243),(217,249),(217,255),
         (222,261),(233,266),(238,271),(233,274),(226,276),(219,280),
         (216,285),(215,290),(219,297),(229,301),(231,305),(230,309),
         (240,310),(243,302),(238,296),(235,291),(237,287),(246,282),
         (252,276),(254,269),(251,262),(242,257),(237,254),(236,250),
         (240,246),(252,243),(258,237),(260,229),(258,221),(253,216),
         (243,212),(236,210),(237,205)],
        [(284,220),(276,225),(271,231),(271,237),(277,244),(281,247),
         (276,250),(267,254),(262,260),(263,266),(269,272),(273,277),
         (270,281),(263,285),(259,291),(260,298),(265,304),(269,307),
         (267,312),(262,317),(261,322),(272,324),(282,317),(285,310),
         (282,303),(277,297),(278,293),(286,288),(290,283),(292,277),
         (287,269),(282,265),(279,262),(288,259),(297,253),(300,247),
         (298,241),(291,237),(283,234),(281,230)],
    ]
    mask = Image.new("L", base.size)
    pen = ImageDraw.Draw(mask)
    for points in plumes:
        pen.polygon(points, fill=255)
    mask = mask.filter(ImageFilter.MaxFilter(5))
    pen = ImageDraw.Draw(mask)
    # Include the old dark contour/antialias fringe in the transparent air.
    pen.polygon([(222,194),(248,194),(264,212),(265,239),(263,255),
                 (265,273),(218,252),(219,238),(222,222)],fill=255)
    pen.polygon([(268,218),(288,218),(303,239),(303,263),(264,273),
                 (259,252)],fill=255)
    # The hanging awning tip is close to the first curl; retain its exact pixels.
    ImageDraw.Draw(mask).rectangle((0,0,511,194),fill=0)
    ImageDraw.Draw(mask).rectangle((250,180,280,213),fill=0)
    replacement = Image.new("RGBA", base.size)
    pixels = replacement.load()
    # Sample the original exposed rock, retaining its irregular woodcut grain.
    for y in range(246, 324):
        for x in range(213, 301):
            ridge = (265 + (x-219)*.22) if x < 259 else (274-(x-259)*.27)
            if y < ridge:
                continue
            u,v = (x-213)%28,(y-266)%22
            u,v = (u if u < 14 else 27-u),(v if v < 11 else 21-v)
            r,g,b,_ = base.getpixel((247+u,289+v))
            shade = 2 if x < 259 else 9
            pixels[x,y] = (min(255,r+shade),min(255,g+shade),min(255,b+shade),255)
    draw = ImageDraw.Draw(replacement)
    draw.line([(217,265),(232,268),(247,272),(260,274),(279,269),(299,263)],fill=(39,38,32,255),width=2)
    draw.line([(220,267),(233,270),(248,274)],fill=(127,121,104,255),width=1)
    draw.line([(257,275),(248,287),(247,303)],fill=(42,42,36,255),width=2)
    result = Image.composite(replacement, base, mask)
    # Restore the whole interior so no tail-shaped paint stamp survives on water.
    water = region_mask(base.size, entry["regions"]["open"], entry["ground_lock_y"])
    surface = Image.new("RGBA", base.size)
    p = surface.load()
    rng = Random(18018)
    for y in range(303, 346):
        for x in range(155, 340):
            grain = rng.randrange(-2,3)+round(1.5*sin(x*.13+y*.7))
            p[x,y] = (109+grain,125+grain,112+grain,255)
    draw = ImageDraw.Draw(surface)
    for radius in (12,20,29):
        draw.arc((204-radius,326-radius*.23,204+radius,326+radius*.23),
                 5,170,fill=(183,195,167,255),width=1)
    for x,y,r in ((232,315,2),(249,321,2),(283,332,3),(263,335,2),(309,321,2),(174,324,2)):
        draw.ellipse((x-r,y-1,x+r,y+1),outline=(177,190,164,255))
    result = Image.composite(surface, result, water)
    stream = region_mask(base.size, [entry["regions"]["working"][1]], entry["ground_lock_y"])
    return Image.composite(base,result,stream)


def repaint_spa(entry):
    """Deterministic local restoration of original art; no regenerated structure."""
    base = clean_spa(canonical(entry), entry)
    sheet = Image.new("RGBA", (2048,2048))
    water = region_mask(base.size, entry["regions"]["open"], entry["ground_lock_y"])
    stream = region_mask(base.size, [entry["regions"]["working"][1]], entry["ground_lock_y"])
    for i in range(16):
        frame = base.copy()
        overlay = Image.new("RGBA", (2048,2048))
        pen = ImageDraw.Draw(overlay)
        phase = (i % 12)/12
        if i < 15:
            for j,(cx,cy,rx,ry) in enumerate(((206,327,27,6),(266,326,39,9),(294,330,26,6))):
                q = (phase+j*.31) % 1
                radius = .65+.35*q
                points = [(4*(cx+rx*radius*cos(a)),4*(cy+ry*radius*sin(a)))
                          for a in (pi*(.10+k*.75/40) for k in range(41))]
                pen.line(points,fill=(194,204,171,round(110*sin(pi*q))),width=3)
            # Advect fine glints DOWN the unchanged continuous water column.
            for j in range(4):
                q = (phase+j/4) % 1
                y = 276+43*q
                x = 191+14*q
                pen.line([(round(4*x),round(4*y)),(round(4*(x+1)),round(4*(y+3)))],
                         fill=(221,226,196,160),width=3)
        overlay = overlay.resize(base.size,Image.Resampling.LANCZOS)
        overlay.putalpha(ImageChops.multiply(overlay.getchannel("A"),ImageChops.lighter(water,stream)))
        frame = Image.alpha_composite(frame,overlay)
        if i == 15:
            dark = Image.new("RGBA",base.size,(79,99,91,255))
            frame = Image.composite(Image.blend(base,dark,.22),base,water)
        sheet.paste(frame,(i%4*512,i//4*512))
    info = PngImagePlugin.PngInfo()
    for key,value in dict(pc_model=MODEL,pc_quality="high",pc_grid="4x4",pc_building="spa",
            pc_master_sha256=sha256((ROOT/"art_raw"/entry["master"]).read_bytes()).hexdigest(),
            pc_registration="canonical-512",pc_edit="Original master locally restored: zero steam; water/spout only").items():
        info.add_text(key,value)
    sheet.save(ART/"spa_painted.png",pnginfo=info)


def register_cels(kind, entry, base):
    path = ART / f"{kind}_painted.png"
    with Image.open(path) as source:
        sheet, info = source.convert("RGBA"), source.info
    master_hash = sha256((ROOT/"art_raw"/entry["master"]).read_bytes()).hexdigest()
    if (info.get("pc_model") != MODEL or info.get("pc_quality") != "high"
            or info.get("pc_master_sha256") != master_hash or info.get("pc_grid") != "4x4"):
        raise ValueError(f"{kind}: missing canonical sunburst provenance")
    if entry.get("clean_water") and info.get("pc_registration") != "canonical-512":
        raise ValueError("Spa requires the steam-free native repaint; use --repaint-spa")
    target = base.getchannel("A").getbbox()
    ground = entry["ground_lock_y"]
    footprint = base.getchannel("A").crop((0,ground,base.width,base.height)).getbbox()
    if not footprint:
        raise ValueError(f"{kind}: original has no fixed foundation")
    cells, registration = [], []
    for i in range(16):
        left, top = i % 4*sheet.width//4, i//4*sheet.height//4
        right, bottom = (i % 4+1)*sheet.width//4, (i//4+1)*sheet.height//4
        cell = sheet.crop((left, top, right, bottom))
        if entry.get("clean_water") and info.get("pc_registration") == "canonical-512":
            if cell.size != base.size:
                raise ValueError("Spa repaint lost its native pixel registration")
            cells.append(cell)
            registration.append(dict(cel=i+1,registration="native pixels; restored steam occlusions only",scale=1,offset=[0,0]))
            continue
        cell.putalpha(cell.getchannel("A").point(lambda a: a if a >= 20 else 0))
        box = cell.getchannel("A").getbbox()
        if not box or min(box[0], box[1], cell.width-box[2], cell.height-box[3]) < 2:
            raise ValueError(f"{kind}/{i+1}: empty or clipped source cel: {box}")
        # Register by the immobile footprint, not a changing flame/raised-lid silhouette.
        # Only the painted insert is resampled; the original base is NEVER transformed.
        band_height=max(4,round((target[3]-ground)/(target[3]-target[1])*(box[3]-box[1])))
        band_top=box[3]-band_height
        foot=cell.getchannel("A").crop((0,band_top,cell.width,cell.height)).getbbox()
        if not foot:
            raise ValueError(f"{kind}/{i+1}: missing foundation registration anchor")
        ratio=(footprint[2]-footprint[0])/(foot[2]-foot[0])
        dx=(footprint[0]+footprint[2])/2-ratio*(foot[0]+foot[2])/2
        dy=target[3]-ratio*box[3]
        registered=cell.transform(base.size,Image.Transform.AFFINE,
            (1/ratio,0,-dx/ratio,0,1/ratio,-dy/ratio),Image.Resampling.BICUBIC)
        cells.append(registered)
        registration.append(dict(cel=i+1, source_alpha_bbox=list(box),
            source_footprint_bbox=[foot[0],band_top+foot[1],foot[2],band_top+foot[3]],
            original_footprint_bbox=[footprint[0],ground+footprint[1],footprint[2],ground+footprint[3]],
            registration="uniform scale + fixed footprint translation",scale=ratio,offset=[dx,dy],
            registered_bbox=list(registered.getchannel("A").getbbox())))
    if len({sha256(c.tobytes()).digest() for c in cells[:12]}) != 12:
        raise ValueError(f"{kind}: repeated working source drawings")
    return cells, registration


def make_frames(kind, entry, name, native):
    level = int(name[-1]) if "_lv" in name else 0
    base = canonical(entry, level)
    if sha256(base.tobytes()).hexdigest() != native["base_sha256"]:
        raise ValueError(f"{name}: changed original base")
    if entry.get("clean_water"):
        base = clean_spa(base, entry)
    cells, registration = register_cels(kind, entry, base)
    masks = {key: region_mask(base.size, value, entry["ground_lock_y"])
             for key, value in entry["regions"].items()}
    if entry.get("protected_regions"):
        protected=region_mask(base.size,entry["protected_regions"],entry["ground_lock_y"])
        protected=protected.point(lambda a:255 if a else 0)
        masks={k:ImageChops.subtract(v,protected) for k,v in masks.items()}
    # Tier marks were painted by the original builder; keep them immutable too.
    if level:
        protected = Image.new("L", base.size)
        pen = ImageDraw.Draw(protected)
        for mark in range(level):
            x, y = base.width*(.37+mark*.055), base.height*.65
            pen.polygon(((x,y-7),(x+6,y),(x,y+7),(x-6,y)),fill=255)
        masks = {k: ImageChops.subtract(v, protected) for k,v in masks.items()}
    union = Image.new("L", base.size)
    for mask in masks.values():
        union = ImageChops.lighter(union, mask)
    support = union.point(lambda a: 255 if a else 0)
    if entry.get("clean_water"):
        outside = ImageChops.invert(support)
        for cell in cells:
            difference = ImageChops.difference(cell.convert("RGBa"),base.convert("RGBa"))
            if any(ImageChops.multiply(ch,outside).getbbox() for ch in difference.split()):
                raise ValueError("Spa source contains paint/steam outside water and spout")
        print("SPA SOURCE: all 16 cels fixed outside water/spout; no baked steam in the air",flush=True)
    fixed = base.copy()
    fixed.putalpha(ImageChops.multiply(base.getchannel("A"), ImageChops.invert(support)))
    frames, sequences = [base], {"idle": [0]*8, "closed": [0]}

    def add(image):
        difference = ImageChops.difference(image, base)
        outside = ImageChops.multiply(difference.getchannel("A"), ImageChops.invert(support))
        if outside.getbbox() or any(ImageChops.multiply(ch, ImageChops.invert(support)).getbbox()
                                    for ch in difference.split()[:3]):
            raise ValueError(f"{name}: modification outside local-part support")
        ground = (0,entry["ground_lock_y"],base.width,base.height)
        if image.crop(ground).tobytes() != base.crop(ground).tobytes():
            raise ValueError(f"{name}: moving ground contact")
        digest = sha256(image.tobytes()).digest()
        for i, previous in enumerate(frames):
            if sha256(previous.tobytes()).digest() == digest:
                return i
        frames.append(image)
        return len(frames)-1

    working=[]
    for cell in cells[:12]:
        cell=cell.copy()
        for box in entry.get("emission_filter_boxes",[]):
            # Keep painted warm embers in air; reject stray dark roof strokes.
            crop=cell.crop(box)
            red,green,blue,alpha=crop.split()
            warm=ImageChops.multiply(red.point(lambda v:255 if v>=180 else 0),
                                    green.point(lambda v:255 if v>=100 else 0))
            warm=ImageChops.multiply(warm,blue.point(lambda v:255 if v<190 else 0))
            warm=ImageChops.multiply(warm,ImageChops.subtract(red,green).point(lambda v:255 if v>=20 else 0))
            crop.putalpha(ImageChops.multiply(alpha,warm))
            cell.paste(crop,box[:2])
        working.append(add(Image.composite(cell,base,masks["working"])))
    sequences["working"]=working
    if len(set(sequences["working"])) != 12:
        raise ValueError(f"{name}: local working mask erased unique cels")
    if entry.get("idle_shimmer"):
        indices = []
        for i in (0,3,6,9):
            painted = Image.composite(cells[i], base, masks["working"])
            shimmer = Image.blend(base, painted, .12)
            shimmer.putalpha(base.getchannel("A"))
            indices.append(add(shimmer))
        sequences["idle"] = [i for i in indices for _ in range(2)]
    sequences["open"] = ([add(Image.composite(cells[i], base, masks["open"])) for i in (13,14)]
                         if entry["regions"]["open"] else [0])
    sequences["spent"] = ([add(Image.composite(cells[15], base, masks["spent"]))]
                          if entry["regions"]["spent"] else [0])
    pieces = []
    for frame in frames:
        piece = frame.copy()
        piece.putalpha(ImageChops.multiply(piece.getchannel("A"), support))
        clean = Image.new("RGBA", piece.size)
        clean.alpha_composite(piece)
        pieces.append(clean)
        reconstructed = Image.alpha_composite(fixed, clean)
        if reconstructed.tobytes() != frame.tobytes():
            # Hidden RGB on fully transparent source pixels has no rendering effect.
            if ImageChops.difference(reconstructed.convert("RGBa"),frame.convert("RGBa")).getbbox():
                raise ValueError(f"{name}: split layers changed rendered pixels")
    fps = {key: (entry["fps"] if key == "working" else 12) for key in sequences}
    return fixed, pieces, frames, sequences, fps, registration, support


def cached_codec():
    """Reuse a preexisting codec only; never compile into an unapproved directory."""
    source = Path(dxt5.__file__).with_suffix(".c")
    abi = (sysconfig.get_platform(), platform.machine(), ctypes.sizeof(ctypes.c_void_p))
    digest = sha256(source.read_bytes()+repr(abi).encode()).hexdigest()
    library = Path(tempfile.gettempdir())/f"palcraft-dxt5-{os.getuid()}"/(digest+".so")
    encode = None
    if library.is_file():
        encode = ctypes.CDLL(str(library)).encode_bc3
        encode.argtypes = (ctypes.c_char_p,ctypes.c_int,ctypes.c_int,ctypes.c_void_p)
        encode.restype = None
    dxt5._native = lambda: encode


def atlas_layout(images):
    boxes = [im.getchannel("A").getbbox() for im in images]
    if any(box is None for box in boxes):
        raise ValueError("Empty atlas element")
    # Align padded slots to BC3 blocks so the shared fixed body has no neighboring bleed.
    order = sorted(range(len(images)),key=lambda i:(-(boxes[i][3]-boxes[i][1]),i))
    choices = []
    for width in (512,1024,2048):
        x=y=row=0
        slots = {}
        for i in order:
            l,t,r,b=boxes[i]
            w,h=(r-l+11)//4*4,(b-t+11)//4*4
            if w > width:
                break
            if x+w > width:
                x,y,row=0,y+row,0
            slots[i]=(x+4,y+4)
            x+=w
            row=max(row,h)
        else:
            height=next_power(y+row)
            if height <= MAX_SIDE:
                choices.append((width*height,width,height,slots))
    if not choices:
        raise ValueError("Local cels do not fit <=2048x2048; refusing downscale")
    _,width,height,slots=min(choices,key=lambda c:(c[0],c[1]))
    sheet=Image.new("RGBA",(width,height))
    for i,image in enumerate(images):
        x,y=slots[i]
        tile=image.crop(boxes[i]);w,h=tile.size
        sheet.paste(tile,(x,y))
        for offset in range(1,5):
            sheet.paste(tile.crop((0,0,1,h)),(x-offset,y))
            sheet.paste(tile.crop((w-1,0,w,h)),(x+w-1+offset,y))
            sheet.paste(tile.crop((0,0,w,1)),(x,y-offset))
            sheet.paste(tile.crop((0,h-1,w,h)),(x,y+h-1+offset))
    return sheet,boxes,slots


def encode_pack(name, native, fixed, pieces, sequences, fps):
    images=[fixed]+pieces
    atlas,boxes,slots=atlas_layout(images)
    side=native["canvas"][0]
    entries,vertices=bytearray(),bytearray()
    symbol_names=sorted(("body",LOCAL),key=ident)
    for symbol in symbol_names:
        indices=[0] if symbol == "body" else list(range(1,len(images)))
        entries+=pack("<II",ident(symbol),len(indices))
        for index,slot in enumerate(indices):
            l,t,r,b=boxes[slot];x,y=slots[slot]
            entries+=pack("<II4fII",index,1,0,0,side,side,len(vertices)//24,6)
            for u,v in ((0,0),(1,0),(0,1),(1,0),(1,1),(0,1)):
                px,py=l+u*(r-l),t+v*(b-t)
                vertices+=pack("<6f",px-side/2,py-side/2,0,
                    (x+u*(r-l))/atlas.width,1-(y+v*(b-t))/atlas.height,0)
    build=(pack("<4sIII",b"BILD",6,2,len(images))+string(name)+pack("<I",1)
           +string("atlas-0.tex")+entries+pack("<I",len(vertices)//24)+vertices+symbols(symbol_names))
    frame_count=sum(len(v) for v in sequences.values())
    anim=bytearray(pack("<4sIIIII",b"ANIM",4,frame_count*2,frame_count,0,len(sequences)))
    for clip in native["clips"]:
        indices=sequences[clip]
        anim+=string(clip)+pack("<BIfI",native["clips"][clip]["facing"],native["bank"],fps[clip],len(indices))
        for index in indices:
            anim+=pack("<4fII",*native["world_bounds"],0,2)
            anim+=pack("<III7f",ident(LOCAL),index,ident(LOCAL),*native["matrix"],-5)
            anim+=pack("<III7f",ident("body"),0,ident("body"),*native["matrix"],0)
    anim+=symbols([name,"body",LOCAL])
    payload=(("anim.bin",bytes(anim)),("build.bin",build),("atlas-0.tex",dxt5.encode_ktex(atlas)))
    buffer=BytesIO()
    with ZipFile(buffer,"w") as archive:
        for filename,data in payload:
            info=ZipInfo(filename,date_time=(1980,1,1,0,0,0))
            info.create_system=3
            info.external_attr=0o100644<<16
            archive.writestr(info,data,compress_type=ZIP_DEFLATED,compresslevel=9)
    return buffer.getvalue(),list(atlas.size)


def inspect_pack(raw, name, native, sequences, fps, shape):
    """Compiler readback of emitted records; deliberately invokes no test runner."""
    with ZipFile(BytesIO(raw)) as archive:
        if archive.namelist() != ["anim.bin","build.bin","atlas-0.tex"]:
            raise ValueError("Unexpected ZIP entries")
        clips=read_anim(archive.read("anim.bin"))
        build,records,vertices=read_build(archive.read("build.bin"))
        tex=archive.read("atlas-0.tex")
    if build != name or list(clips) != list(native["clips"]):
        raise ValueError("Lost native bank/build/clip contract")
    if tex[:4] != b"KTEX" or list(unpack_from("<HH",tex,8)) != shape or max(shape)>MAX_SIDE:
        raise ValueError("Unsafe KTEX canvas")
    flags=unpack_from("<I",tex,4)[0]
    if (flags>>4)&31 != 2:
        raise ValueError("Expected DXT5 encoding")
    count=(flags>>13)&31
    pos=8
    expected=8+10*count
    w,h=shape
    for _ in range(count):
        tw,th,pitch,length=unpack_from("<HHHI",tex,pos);pos+=10
        if (tw,th,pitch,length)!=(w,h,((w+3)//4)*16,((w+3)//4)*((h+3)//4)*16):
            raise ValueError("Invalid KTEX mip chain")
        expected+=length;w,h=max(1,w//2),max(1,h//2)
    if len(tex)!=expected:
        raise ValueError("Truncated KTEX payload")
    for clip,value in clips.items():
        if value["bank"]!=native["bank"] or value["facing"]!=255 or value["fps"]!=fps[clip]:
            raise ValueError("Changed native identity/facing or requested FPS")
        if len(value["frames"])!=len(sequences[clip]):
            raise ValueError("Lost animation exposures")
        for i,(bounds,rows) in enumerate(value["frames"]):
            if list(bounds)!=native["world_bounds"] or len(rows)!=2:
                raise ValueError("Changed native bounds or layer count")
            if rows[0][1]!=sequences[clip][i] or rows[1][:3]!=(ident("body"),0,ident("body")):
                raise ValueError("Lost fixed-base reference")
            if any(list(row[3:9])!=native["matrix"] for row in rows):
                raise ValueError("Whole-building transform is not identity")
            for row in rows:
                if row[0] not in records or row[1]>=len(records[row[0]]):
                    raise ValueError("Invalid symbol frame index")
    return dict(format="BILD6/ANIM4/KTEX-DXT5",atlas=shape,mipmaps=count,
                fixed_body_cels=1,constant_native_matrix=native["matrix"],
                bank_build_preserved=True,clips_preserved=True)


def contact_sheet(rows):
    tile,step,height=112,116,158
    sheet=Image.new("RGB",(24*step,len(rows)*height),(226,218,194))
    pen=ImageDraw.Draw(sheet)
    for row,(name,entry,base,frames,sequences,_) in enumerate(rows):
        y=row*height
        pen.text((6,y+3),name+" | raw master / native master / every idle cel / working 01-12 / open / spent",fill="#312b22")
        with Image.open(ROOT/"art_raw"/entry["master"]) as original:
            selections=[("raw master",original.convert("RGBA")),("native master",base)]
        idle=list(dict.fromkeys(sequences["idle"]))
        selections += [("idle "+str(i+1),frames[index]) for i,index in enumerate(idle)]
        selections += [(f"work {i+1:02}",frames[index]) for i,index in enumerate(sequences["working"])]
        selections += [("open "+str(i+1),frames[index]) for i,index in enumerate(sequences["open"])]
        selections += [("spent",frames[sequences["spent"][0]])]
        for col,(label,frame) in enumerate(selections):
            image=frame.resize((tile,tile),Image.Resampling.LANCZOS)
            x=col*step+2
            sheet.paste(image,(x,y+19),image)
            if col:
                baseline=y+19+round(base.getbbox()[3]*tile/base.height)
                pen.line((x,baseline,x+tile,baseline),fill="#8c9d8b")
            pen.text((x+2,y+135),label,fill="#312b22")
    sheet.save(SHEET,quality=76,method=6)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture-native",action="store_true")
    parser.add_argument("--twice",action="store_true")
    parser.add_argument("--only",nargs="+")
    parser.add_argument("--sheet-only",action="store_true")
    parser.add_argument("--repaint-spa",action="store_true",help="restore only the spa source from its original master")
    parser.add_argument("--no-sheet",action="store_true",help="do not write the general building review sheet")
    parser.add_argument("--no-report",action="store_true",help="do not write the shared building report")
    args=parser.parse_args()
    manifest=load_manifest()
    if args.repaint_spa:
        if args.only != ["pc_shadow_spa"]:
            parser.error("--repaint-spa requires --only pc_shadow_spa")
        repaint_spa(manifest["buildings"]["spa"])
    if args.capture_native:
        capture_native(manifest)
        return
    contract=manifest.get("native_packs") or json.loads(CONTRACT.read_text())
    if args.only and set(args.only)-set(contract):
        parser.error("Unknown native bank selection")
    cached_codec()
    rows,report=[],{}
    for kind,entry in manifest["buildings"].items():
        for name in entry["packs"]:
            if args.only and name not in args.only:
                continue
            native=contract[name]
            fixed,pieces,frames,sequences,fps,registration,support=make_frames(kind,entry,name,native)
            base=canonical(entry,int(name[-1]) if "_lv" in name else 0)
            rows.append((name,entry,base,frames,sequences,fps))
            if args.sheet_only:
                continue
            raw,shape=encode_pack(name,native,fixed,pieces,sequences,fps)
            checks=inspect_pack(raw,name,native,sequences,fps,shape)
            identical=None
            if args.twice:
                fixed2,pieces2,_,sequences2,fps2,_,_=make_frames(kind,entry,name,native)
                second,second_shape=encode_pack(name,native,fixed2,pieces2,sequences2,fps2)
                identical=raw==second and shape==second_shape
                if not identical:
                    raise ValueError(f"{name}: double build differs")
            (ROOT/"anim"/f"{name}.zip").write_bytes(raw)
            frame_sheet=Image.new("RGBA",(base.width*4,base.height*4))
            selected=[0]+sequences["working"]+sequences["open"]+[sequences["spent"][0]]
            for i,index in enumerate(selected[:16]):
                frame_sheet.paste(frames[index],(i%4*base.width,i//4*base.height))
            frame_sheet.save(ART/f"{name}_registered.png")
            report[name]=dict(bytes=len(raw),sha256=sha256(raw).hexdigest(),unique_cels=len(frames),
                fps=fps,clips={key:dict(frames=len(value),unique_cels=len(set(value)),indices=value)
                              for key,value in sequences.items()},byte_identical=identical,
                original_canvas=native["canvas"],pivot=native["pivot"],
                master=entry["master"],source_model=MODEL,registration=registration,
                ground_contact_pixel_identical=True,immutable_outside_local_regions=True,
                local_mask_bbox=support.getbbox(),**checks)
            print(f"BUILT {name}.zip {len(raw)} bytes; cels={len(frames)}, "
                  f"working=12@{entry['fps']}, atlas={shape}, identical={identical}",flush=True)
    if not rows:
        parser.error("No selected banks")
    if not args.no_sheet:
        contact_sheet(rows)
    if report and not args.no_report:
        path=ART/"build-report.json"
        previous=json.loads(path.read_text()) if path.exists() else {}
        previous.update(report)
        path.write_text(json.dumps(previous,indent=2)+"\n")
    if not args.no_sheet:
        print(f"SHEET {SHEET} {SHEET.stat().st_size} bytes",flush=True)


if __name__=="__main__":
    main()
