"""Paint tiled native BILD textures without changing any geometry bytes."""
from hashlib import sha256
from functools import lru_cache
from io import BytesIO
from pathlib import Path
from struct import pack, unpack_from
from zipfile import ZipFile
import math
from PIL import Image, ImageDraw, ImageFont
from build_handdrawn_batch2 import archive_bytes
from build_world import ident, string, symbols
from dxt5 import decode_ktex, encode_ktex, validate_ktex

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DST = Path("/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together")
INK, TEAL, GOLD = "#1b1410", "#2f6664", "#cc9135"


class Build:
    def __init__(self, data):
        if data[:8] != b"BILD\x06\0\0\0":
            raise ValueError("Expected BILD v6")
        self.data = data
        length = unpack_from("<I", data, 16)[0]
        self.name = data[20:20+length].decode()
        self.tail = data[20+length:]
        p = 20+length
        count = unpack_from("<I", data, p)[0]
        p += 4
        self.atlases = []
        for _ in range(count):
            length = unpack_from("<I", data, p)[0]
            p += 4
            self.atlases.append(data[p:p+length].decode())
            p += length
        frames = {}
        for _ in range(unpack_from("<I", data, 8)[0]):
            key, count = unpack_from("<II", data, p)
            p += 8
            frames[key] = [unpack_from("<II4fII", data, p+i*32) for i in range(count)]
            p += count*32
        count = unpack_from("<I", data, p)[0]
        p += 4
        self.vertices = [unpack_from("<6f", data, p+i*24) for i in range(count)]
        p += count*24
        count = unpack_from("<I", data, p)[0]
        p += 4
        self.names = {}
        for _ in range(count):
            key, length = unpack_from("<II", data, p)
            p += 8
            self.names[key] = data[p:p+length].decode()
            p += length
        if p != len(data):
            raise ValueError("Trailing BILD bytes")
        self.frames = {self.names[k]: rows for k, rows in frames.items()}
        for rows in self.frames.values():
            for row in rows:
                if row[6]+row[7] > len(self.vertices) or row[7] % 6:
                    raise ValueError("Invalid mesh range")

    def renamed(self, name):
        return self.data[:16] + string(name) + self.tail

    def quads(self, frame, textures):
        for start in range(frame[6], frame[6]+frame[7], 6):
            quad = self.vertices[start:start+6]
            atlas = int(quad[0][5])
            texture = textures[atlas]
            xy = (min(v[0] for v in quad), min(v[1] for v in quad),
                  max(v[0] for v in quad), max(v[1] for v in quad))
            uv = (round(min(v[3] for v in quad)*texture.width),
                  round((1-max(v[4] for v in quad))*texture.height),
                  round(max(v[3] for v in quad)*texture.width),
                  round((1-min(v[4] for v in quad))*texture.height))
            yield atlas, xy, uv

    def sprite(self, frame, textures):
        x0, y0 = frame[2]-frame[4]/2, frame[3]-frame[5]/2
        sprite = Image.new("RGBA", (round(frame[4]), round(frame[5])))
        for atlas, xy, uv in self.quads(frame, textures):
            box = tuple(round(v) for v in (xy[0]-x0, xy[1]-y0, xy[2]-x0, xy[3]-y0))
            tile = textures[atlas].crop(uv)
            if tile.size != (box[2]-box[0], box[3]-box[1]):
                tile = tile.resize((box[2]-box[0], box[3]-box[1]), Image.Resampling.BILINEAR)
            sprite.paste(tile, box[:2])
        return sprite

    def replace(self, frame, sprite, textures):
        x0, y0 = frame[2]-frame[4]/2, frame[3]-frame[5]/2
        for atlas, xy, uv in self.quads(frame, textures):
            box = tuple(round(v) for v in (xy[0]-x0, xy[1]-y0, xy[2]-x0, xy[3]-y0))
            tile = sprite.crop(box)
            if tile.size != (uv[2]-uv[0], uv[3]-uv[1]):
                tile = tile.resize((uv[2]-uv[0], uv[3]-uv[1]), Image.Resampling.BILINEAR)
            textures[atlas].paste(tile, uv[:2])


def load_build(path):
    with ZipFile(path) as archive:
        build = Build(archive.read("build.bin"))
        textures = [decode_ktex(archive.read(name)).convert("RGBA") for name in build.atlases]
    return build, textures


def compile_skin(dst, source, name, painter):
    build, originals = load_build(dst / "data/anim" / (source+".zip"))
    textures = [im.copy() for im in originals]
    for symbol, frames in build.frames.items():
        for frame in frames:
            sprite = build.sprite(frame, originals)
            painted = painter(symbol, frame[0], sprite)
            if painted is not None:
                if painted.size != sprite.size:
                    raise ValueError("Painter changed sprite dimensions")
                if symbol != "hound_eye":
                    painted.putalpha(sprite.getchannel("A"))
                build.replace(frame, painted, textures)
    encoded = archive_bytes([("build.bin", build.renamed(name)),
                             *((n, encode_ktex(im)) for n, im in zip(build.atlases, textures))])
    validate(encoded, name, build)
    return encoded


def validate(encoded, name, original=None):
    with ZipFile(BytesIO(encoded)) as archive:
        build = Build(archive.read("build.bin"))
        if build.name != name or set(archive.namelist()) != {"build.bin", *build.atlases}:
            raise ValueError("Expected complete build_only skin, zero ANIM")
        if original is not None and (build.data[:16] != original.data[:16] or build.tail != original.tail):
            raise ValueError("Native BILD geometry/UV/symbol/index bytes changed")
        for atlas in build.atlases:
            validate_ktex(archive.read(atlas), name)
    return sum(len(rows) for rows in build.frames.values()), len(build.vertices)


def write_skin(name, encoded, twice):
    output = ROOT / "anim" / (name+".zip")
    output.write_bytes(encoded)
    frames, vertices = validate(encoded, name)
    print(f"{name} build_only frames={frames} vertices={vertices} geometry_preserved=100% "
          f"anim=0 sha256={sha256(encoded).hexdigest()} byte_identical={twice}", flush=True)


def cargo_bytes(raw):
    """Add full/half cargo aliases for all three native saddle facing indices.

    Retain the original prop, ANIM and texture bytes. Only the new aliases use
    registration/scaling calibrated to the native Beefalo saddle attachment.
    """
    with ZipFile(BytesIO(raw)) as archive:
        build = Build(archive.read("build.bin"))
        payload = [(n,archive.read(n)) for n in archive.namelist() if n != "build.bin"]
    entries = {"slot_cargo": [(f,build.vertices[f[6]:f[6]+f[7]]) for f in build.frames["slot_cargo"]]}
    # Side walk and front share 0; side run uses 1; the rear saddle sits behind the coat.
    offsets = ((-108, -238), (-280, -238), (-120, -324))
    scale = 3.0
    # The half-load straps end three source pixels lower than the full-load straps.
    for name, index, strap in (("native_cargo_half", 1, 3), ("native_cargo_full", 2, 0)):
        frame = build.frames["slot_cargo"][index]
        entries[name] = []
        for i, (dx, dy) in enumerate(offsets):
            dy -= strap * scale
            vertices = [(x*scale+dx, y*scale+dy, z, u, v, s)
                        for x,y,z,u,v,s in build.vertices[frame[6]:frame[6]+frame[7]]]
            entries[name].append(((i,1,frame[2]*scale+dx,frame[3]*scale+dy,
                frame[4]*scale,frame[5]*scale,0,len(vertices)),vertices))
    out = bytearray(pack("<4sIII",b"BILD",6,len(entries),sum(map(len,entries.values()))))
    out += string(build.name)+pack("<I",len(build.atlases))
    for atlas in build.atlases: out += string(atlas)
    vertices = []
    for name in sorted(entries,key=ident):
        out += pack("<II",ident(name),len(entries[name]))
        for frame,mesh in entries[name]:
            out += pack("<II4fII",*frame[:6],len(vertices),len(mesh))
            vertices.extend(mesh)
    out += pack("<I",len(vertices))
    for vertex in vertices: out += pack("<6f",*vertex)
    out += symbols(entries)
    return archive_bytes([("build.bin",bytes(out)),*payload])


def palette(sprite, shadow, middle, light):
    """Keep native engraved contours/luminance, replace only coat pigments."""
    colors = [tuple(bytes.fromhex(c.lstrip("#"))) for c in (shadow, middle, light)]
    pixels = []
    for r, g, b, a in sprite.getdata():
        value = max(r, g, b)
        if value < 48:
            color = (27, 20, 16)
        else:
            t = min(2, max(0, (value-48)/100))
            index = min(1, int(t))
            f = t-index
            color = tuple(round(colors[index][i]*(1-f)+colors[index+1][i]*f) for i in range(3))
        pixels.append((*color, a))
    out = Image.new("RGBA", sprite.size)
    out.putdata(pixels)
    return out


@lru_cache(maxsize=None)
def master_palette(master, pigments):
    """Sample nearby opaque pigments from the immutable canonical drawing."""
    with Image.open(ROOT / "art_raw/pets" / master) as image:
        histogram = image.convert("RGBA").getcolors(image.width*image.height)
    result = []
    for pigment in pigments:
        target = bytes.fromhex(pigment.lstrip("#"))
        nearest = sorted(((sum((p[i]-target[i])**2 for i in range(3)), count, p)
                          for count,p in histogram if p[3]>=240),key=lambda row:row[0])
        count, total = 0, [0,0,0]
        for _, amount, pixel in nearest:
            take = min(amount, 256-count)
            for i in range(3): total[i] += pixel[i]*take
            count += take
            if count == 256: break
        if count == 0: raise ValueError(f"No opaque canonical pigments: {master}")
        result.append("#"+"".join(f"{round(value/count):02x}" for value in total))
    return tuple(result)


def moon(draw, center, radius, color=TEAL, twin=False):
    x, y = center
    outer = [(x+radius*math.cos(t), y+radius*math.sin(t))
             for t in [math.pi*.30+i*math.pi*1.4/32 for i in range(33)]]
    inner = [(x+radius*.38+radius*.72*math.cos(t), y+radius*.72*math.sin(t))
             for t in [math.pi*1.60-i*math.pi*1.20/32 for i in range(33)]]
    points = outer+inner
    draw.polygon(points, fill=color)
    draw.line(points+[points[0]], fill=INK, width=max(2, round(radius*.09)), joint="curve")
    if twin:
        moon(draw, (x+radius*.85, y+radius*.10), radius*.62, GOLD)
        star(draw, (x+radius*.5, y-radius*.9), radius*.22)


def star(draw, center, radius):
    x, y = center
    draw.polygon([(x,y-radius),(x+radius*.3,y-radius*.3),(x+radius,y),
                  (x+radius*.3,y+radius*.3),(x,y+radius),(x-radius*.3,y+radius*.3),
                  (x-radius,y),(x-radius*.3,y-radius*.3)], fill=GOLD, outline=INK)


def leaf(draw, x, y, size, flip=1, color=TEAL):
    pts = [(x,y), (x-size*.95*flip,y-size*.4), (x-size*1.18*flip,y-size*1.35),
           (x-size*.40*flip,y-size*1.12), (x+size*.15*flip,y-size*.3)]
    draw.polygon(pts, fill=color)
    draw.line(pts+[pts[0]], fill=INK, width=max(2,round(size*.10)), joint="curve")
    draw.line((x,y,x-size*.92*flip,y-size*1.06), fill=INK, width=max(1,round(size*.06)))
    for i in (.35,.62):
        draw.line((x-size*.92*i*flip,y-size*1.06*i,
                   x-size*(.92*i+.23)*flip,y-size*1.06*i+.03*size),fill=INK,width=1)


def braid(draw, box, ornate=False, iron=False):
    x0, y0, x1, y1 = box
    w, h = x1-x0, y1-y0
    points = [(x0+w*i/32, y0+h*.5-h*.45*(1-(2*i/32-1)**2)) for i in range(33)]
    draw.line(points, fill=INK, width=round(h+4), joint="curve")
    draw.line(points, fill=TEAL, width=round(h), joint="curve")
    turns=max(5,round(w/h/1.2))
    for i in range(turns):
        for strand,color in ((0,TEAL),(1,GOLD)):
            points=[]
            for j in range(13):
                t=(i+j/12)/turns
                y=y0+h*.5-h*.45*(1-(2*t-1)**2)
                y+=h*.25*math.sin((t*turns+strand)*math.pi)
                points.append((x0+w*t,y))
            draw.line(points,fill=INK,width=max(3,round(h*.64)),joint="curve")
            draw.line(points,fill=color,width=max(2,round(h*.44)),joint="curve")
    knotx,knoty=x0+w*.18,y0+h*.25
    draw.ellipse((knotx-h*.5,knoty-h*.4,knotx+h*.5,knoty+h*.4),fill=GOLD,outline=INK,width=2)
    leaf(draw,knotx,knoty,h*1.3,color=TEAL)
    leaf(draw,knotx+h*.35,knoty-h*.15,h*.95,flip=-1,color=GOLD)
    if ornate:
        leaf(draw,x1-w*.18,knoty,h*1.15,flip=-1)
        leaf(draw,x1-w*.18-h*.3,knoty,h*.8,color=GOLD)
        cx,cy=x0+w*.5,y0+h*.65
        draw.ellipse((cx-h,cy-h,cx+h,cy+h),fill=INK)
        draw.ellipse((cx-h*.85,cy-h*.85,cx+h*.85,cy+h*.85),fill=GOLD)
        moon(draw,(cx,cy),h*.58)
        star(draw,(cx+h*.3,cy-h*.1),h*.24)
    if iron:
        cx=x0+w*.50
        plate=[(cx-w*.25,y0-h*.3),(cx+w*.25,y0-h*.3),(cx+w*.22,y0+h*1.2),
               (cx,y0+h*1.5),(cx-w*.22,y0+h*1.2)]
        draw.polygon(plate,fill="#564b3c",outline=INK,width=3)
        draw.line(plate+[plate[0]],fill=GOLD,width=2)
        for x in (cx-w*.19,cx+w*.19):
            draw.ellipse((x-2,y0,x+2,y0+4),fill=GOLD,outline=INK)
        moon(draw,(cx-h*.4,y0+h*.55),h*.5,GOLD,twin=True)


def animations(path, *, bank_name=None):
    with ZipFile(path) as archive:
        data = archive.read("anim.bin")
    if data[:8] != b"ANIM\x04\0\0\0":
        raise ValueError("Expected ANIM v4")
    p, result = 24, []
    for _ in range(unpack_from("<I",data,20)[0]):
        length = unpack_from("<I",data,p)[0]
        p += 4
        name = data[p:p+length].decode()
        p += length
        mask, bank, fps, count = unpack_from("<BIfI",data,p)
        p += 13
        poses = []
        for _ in range(count):
            bounds = unpack_from("<4f",data,p)
            p += 16
            events = unpack_from("<I",data,p)[0]
            p += 4+events*4
            count = unpack_from("<I",data,p)[0]
            p += 4
            rows = [unpack_from("<III7f",data,p+i*40) for i in range(count)]
            p += count*40
            poses.append((bounds, rows))
        if bank_name is None or bank == ident(bank_name):
            result.append((name,mask,fps,poses))
    return result


def clip(path, name, mask, frame=0):
    rows = [row for row in animations(path) if row[0] == name and row[1]&mask]
    if not rows:
        raise ValueError(f"Missing {path.stem}:{name} facing={mask}")
    return rows[0][3][frame % len(rows[0][3])]


def composite(build, textures, pose, size=(360,330), scale=.5, tint=None, overrides=None):
    image = Image.new("RGBA",size)
    bounds, rows = pose
    cx = size[0]/2-bounds[0]*scale
    ground = size[1]-18-max(0,bounds[1]+bounds[3]/2)*scale
    for key, index, layer, a,b,c,d,tx,ty,z in reversed(rows):
        part, sheets, symbol = (overrides or {}).get(key,(build,textures,build.names.get(key)))
        if not symbol or ident("HEAT") == layer:
            continue
        frame = next((f for f in part.frames[symbol] if f[0] <= index < f[0]+f[1]),None)
        if frame is None:
            continue
        sprite = part.sprite(frame,sheets)
        sx0,sy0 = frame[2]-frame[4]/2, frame[3]-frame[5]/2
        det=a*d-b*c
        if abs(det) < 1e-9:
            continue
        aa,bb,cc,dd = d/det/scale,-c/det/scale,-b/det/scale,a/det/scale
        ox,oy=cx+tx*scale,ground+ty*scale
        transform=(aa,bb,-aa*ox-bb*oy-sx0,cc,dd,-cc*ox-dd*oy-sy0)
        image.alpha_composite(sprite.transform(size,Image.Transform.AFFINE,transform,Image.Resampling.BICUBIC))
    if tint:
        channels=list(image.split())
        for i in range(3):
            channels[i]=channels[i].point([round(v*tint[i]) for v in range(256)])
        image=Image.merge("RGBA",channels)
    return image


def sheet(rows, output, width=360, height=355):
    result=Image.new("RGB",(max(map(len,rows))*width,len(rows)*height),"#b7aa8d")
    draw=ImageDraw.Draw(result)
    font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",14)
    for y,row in enumerate(rows):
        for x,(label,image) in enumerate(row):
            if image.size != (width,height-25):
                image.thumbnail((width-20,height-45),Image.Resampling.LANCZOS)
                result.paste(image,(x*width+(width-image.width)//2,y*height+height-25-image.height),image)
            else:
                result.paste(image,(x*width,y*height),image)
            draw.text((x*width+8,y*height+height-23),label,fill=INK,font=font)
    result.save(output,quality=92,method=6)
    print(f"preview={output} size={result.width}x{result.height}",flush=True)
