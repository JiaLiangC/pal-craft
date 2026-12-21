#!/usr/bin/env python3
"""Offline original camp FX compiler/inspector. Never runs tests or the game.

python3 -B tools/build_camp_fx.py --twice
All source cels, native bytes and the decoded all-frame inspection sheet are
deterministic. Shared low-level codecs are read-only; combat builders are unused.
"""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi, sin
from pathlib import Path
from random import Random
import re
from struct import pack, unpack_from
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from build_world import ident, string, symbols
from dxt5 import decode_ktex, encode_ktex, validate_ktex
from petanim.encoder import _animation, _layout

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "art_raw/camp_fx"
MANIFEST = ROOT / "tools/art/camp-fx.json"
OUTPUT = ROOT / "anim/pc_camp_ambient.zip"
SHEET = Path("/tmp/wave16b-camp-fx-sheet.webp")
BANK = "pc_camp_ambient"
STEPS = 16
FPS = 40
SUPERSAMPLE = 4


def smooth(t):
    t = max(0., min(1., t))
    return t*t*(3-2*t)


def opacity(t, name):
    # Long smoke/steam tails; short contact cues still have actual alpha ramps.
    attack = .27 if name in ("chimney_smoke", "spa_steam", "cool_mist") else .32
    release = .38 if name in ("hearth_glow", "rune_breath") else .30
    value = smooth(t/attack) * (1-smooth((t-release)/(1-release)))
    # Normalize each sampled envelope separately in tracks(), preserving 0 ends.
    return value


def source(name, size):
    """Paint original dry-ink silhouettes at 4x, with soft atmospheric edges."""
    w, h = size
    s = SUPERSAMPLE
    image = Image.new("RGBA", (w*s, h*s))
    pen = ImageDraw.Draw(image)

    def line(points, fill, width=1):
        pen.line([(round(x*s), round(y*s)) for x, y in points], fill=fill,
                 width=max(1, round(width*s)), joint="curve")

    def ellipse(box, fill=None, outline=None, width=1):
        pen.ellipse(tuple(round(v*s) for v in box), fill=fill, outline=outline,
                    width=max(1, round(width*s)))

    def ring(cx, cy, rx, ry, alpha, phase=0):
        points = []
        for i in range(121):
            a = 2*pi*i/120
            rough = 1 + .018*sin(7*a+phase) + .012*cos(11*a)
            points.append((cx+rx*cos(a)*rough, cy+ry*sin(a)*rough))
        line(points, (195, 214, 199, alpha), .85)

    if name in ("chimney_smoke", "spa_steam", "cool_mist"):
        horizontal = name == "cool_mist"
        # One tapered ribbon and two uneven ink filaments, never a particle cloud.
        for band in range(11):
            points = []
            for i in range(90):
                t = i/89
                taper = sin(pi*t)**.8
                if horizontal:
                    x, y = 8+63*t, 22+4*sin(2*pi*t)-band*.20*taper
                else:
                    x = w*.5 + sin(t*2*pi+.5)*w*.14 + (band-5)*.45*taper
                    y = h*.86-t*h*.70
                points.append((x, y))
            color = (170, 172, 157) if name == "chimney_smoke" else (203, 218, 206)
            line(points, (*color, max(24, 210-abs(band-5)*30)), 1.1 if horizontal else 1.5)
        image = image.filter(ImageFilter.GaussianBlur(.55*s))
    elif name == "hearth_glow":
        # Low oval with a quiet irregular edge; no pointed flame geometry.
        for radius in range(28, 1, -1):
            f = radius/28
            points = [(w/2+radius*cos(a)*(1+.035*sin(5*a)),
                       h/2+radius*.49*sin(a)*(1+.04*cos(7*a)))
                      for a in (2*pi*i/96 for i in range(97))]
            pen.polygon([(round(x*s), round(y*s)) for x, y in points],
                        fill=(238, 174, 87, round(255*(1-f)**.65)))
        image = image.filter(ImageFilter.GaussianBlur(.4*s))
    elif name in ("water_ripple", "dust_settle", "water_splash"):
        if name == "dust_settle":
            rng = Random(1602)
            for i in range(29):
                a = 2*pi*i/29
                radius = 28+rng.uniform(-3, 3)
                x, y = w/2+radius*cos(a), h/2+radius*sin(a)
                ellipse((x-3.8, y-1.8, x+3.8, y+1.8), (171, 151, 117, rng.randrange(90, 190)))
            image = image.filter(ImageFilter.GaussianBlur(1.1*s))
        else:
            flat = name == "water_splash"
            ring(w/2, h/2, w*.40, h*(.23 if flat else .40), 230, .2)
            ring(w/2-1, h/2, w*.28, h*(.15 if flat else .28), 145, 1.3)
    elif name == "rune_breath":
        line([(24, 6), (37, 23), (24, 40), (11, 23), (24, 6)], (167, 208, 202, 235), 1.1)
        line([(22, 15), (27, 22), (21, 29), (26, 33)], (221, 220, 167, 220), 1.0)
        for x, y, dx, dy in ((7, 20, -2, 5), (41, 19, 2, 5), (19, 4, 5, -1), (19, 43, 5, 1)):
            line([(x, y), (x+dx, y+dy)], (193, 207, 177, 135), .8)
    elif name == "mineral_glint":
        points = [(12, 2), (13.6, 9.8), (21, 12), (13.5, 13.4),
                  (12, 22), (10.6, 13.4), (3, 12), (10.4, 10.3)]
        pen.polygon([(round(x*s), round(y*s)) for x, y in points], fill=(245, 228, 171, 255))
        ellipse((10.5, 10.5, 13.5, 13.5), (255, 247, 215, 255))
    elif name == "transfer_glint":
        ellipse((13, 5, 19, 11), (245, 223, 161, 255))
        ellipse((8, 7, 10, 9), (227, 207, 155, 100))
        ellipse((4, 7.5, 5, 8.5), (215, 202, 160, 55))
        image = image.filter(ImageFilter.GaussianBlur(.25*s))
    elif name == "work_debris":
        pen.polygon([(3*s, 3*s), (8*s, 2*s), (9*s, 5*s), (5*s, 7*s)],
                    fill=(197, 168, 119, 255))
        line([(4, 3), (7, 3)], (227, 201, 151, 210), .7)
    elif name == "droplet":
        ellipse((2, 2, 6, 8), (187, 213, 205, 245))
        line([(3, 3), (3, 5)], (225, 235, 219, 235), .6)
    elif name == "sleep_zzz":
        line([(9, 9), (22, 9.7), (10, 22), (23, 22.4)], (205, 204, 175, 250), 1.7)
        line([(9, 9), (10.5, 8)], (205, 204, 175, 160), .7)
    else:
        raise ValueError(f"Unknown original brush: {name}")
    return image.resize(size, Image.Resampling.LANCZOS)


def sources(manifest):
    images = {}
    entries = [(name, item["size"]) for name, item in manifest["clips"].items()]
    entries.append(("droplet", [8, 10]))
    ART.mkdir(parents=True, exist_ok=True)
    for name, size in entries:
        base = source(name, tuple(size))
        cels = []
        sheet = Image.new("RGBA", (size[0]*4, size[1]*4))
        for level in range(STEPS):
            cel = base.copy()
            cel.putalpha(base.getchannel("A").point([round(a*level/15) for a in range(256)]))
            cels.append(cel)
            sheet.paste(cel, (level % 4*size[0], level // 4*size[1]))
        sheet.save(ART / f"{name}.png", optimize=False)
        images[name] = cels
    return images


def element(symbol, level, layer=None, sx=1., sy=None, x=0., y=0.):
    return (symbol, level, layer or symbol, (sx, 0., 0., sx if sy is None else sy, x, y))


def tracks(manifest):
    result = []
    for name, item in manifest["clips"].items():
        count = item["frames"]
        envelope = [opacity(i/(count-1), name) for i in range(count)]
        peak = max(envelope)
        frames = []
        for i in range(count):
            t = i/(count-1)
            level = round(15*envelope[i]/peak)
            if name == "chimney_smoke":
                rows = [element(name, level, sx=.72+.16*t, sy=.68+.25*t,
                                x=6*smooth(t), y=-20-13*t)]
            elif name == "hearth_glow":
                rows = [element(name, level, sx=.94+.025*sin(2*pi*t), sy=.94+.02*cos(2*pi*t))]
            elif name in ("water_ripple", "dust_settle"):
                rows = [element(name, level, sx=.38+.53*smooth(t))]
            elif name == "spa_steam":
                rows = [element(name, level, sx=.63+.16*t, sy=.71+.18*t,
                                x=5*sin(pi*t), y=-7-10*t)]
            elif name == "cool_mist":
                rows = [element(name, level, sx=.65+.20*t, sy=.65+.04*sin(pi*t), x=14*t)]
            elif name == "rune_breath":
                rows = [element(name, level, sx=.98+.02*sin(pi*t))]
            elif name == "water_splash":
                rows = [element(name, level, sx=.35+.45*t, y=0)]
                for j in range(4):
                    side = (-1.0, -.4, .4, 1.0)[j]
                    rows.append(element("droplet", level, f"drop{j+1}", sx=.6,
                                        x=side*(4+12*t), y=-(12+j%2*5)*sin(pi*t)))
            elif name == "work_debris":
                rows = [element(name, level, f"chip{j+1}", sx=.65+j*.08,
                                x=(j-1)*(3+7*t), y=2+(15+j*3)*t*t) for j in range(3)]
            elif name == "sleep_zzz":
                rows = [element(name, level, sx=.76, x=4*t, y=-2*t)]
            else:
                rows = [element(name, level)]
            frames.append(rows)
        if frames[0][0][1] or frames[-1][0][1]:
            raise ValueError(f"{name}: opaque endpoint")
        result.append((name, 255, FPS, frames))
    return result


def build(images, clips):
    """BILD writer accepting real transparent cels (the pet encoder rejects them)."""
    names = sorted(images, key=ident)
    cells = [(name, i, cel) for name in names for i, cel in enumerate(images[name])]
    layout = _layout([cel.size for _, _, cel in cells], 1024**2)
    if not layout or max(layout[0]) > 1024:
        raise ValueError("Camp atlas exceeds 1024x1024")
    shape, slots, _ = layout
    atlas = Image.new("RGBA", shape)
    data = bytearray(pack("<4sIII", b"BILD", 6, len(names), len(cells)))
    data += string(BANK) + pack("<I", 1) + string("atlas-0.tex")
    vertices = bytearray()
    quad = ((0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1))
    index = 0
    for name in names:
        data += pack("<II", ident(name), STEPS)
        for frame, cel in enumerate(images[name]):
            x, y = slots[index]
            w, h = cel.size
            atlas.paste(cel, (x, y))
            data += pack("<II4fII", frame, 1, 0., 0., w, h, len(vertices)//24, 6)
            for u, v in quad:
                vertices += pack("<6f", (u-.5)*w, (v-.5)*h, 0.,
                                 (x+u*w)/shape[0], 1-(y+v*h)/shape[1], 0.)
            index += 1
    data += pack("<I", len(vertices)//24) + vertices + symbols(names)
    anim, _, _, _ = _animation(BANK, images, clips)
    stream = BytesIO()
    with ZipFile(stream, "w") as archive:
        for name, payload in (("anim.bin", anim), ("build.bin", bytes(data)),
                              ("atlas-0.tex", encode_ktex(atlas))):
            info = ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, payload, compress_type=ZIP_DEFLATED, compresslevel=9)
    return stream.getvalue(), slots, shape, cells


def read_animation(raw):
    if raw[:8] != b"ANIM\x04\0\0\0":
        raise ValueError("Not native ANIM4")
    pos, clips = 24, {}
    for _ in range(unpack_from("<I", raw, 20)[0]):
        length = unpack_from("<I", raw, pos)[0]
        name = raw[pos+4:pos+4+length].decode()
        pos += 4+length
        facing, bank, fps, count = unpack_from("<BIfI", raw, pos)
        pos += 13
        frames = []
        for _ in range(count):
            bounds = unpack_from("<4f", raw, pos)
            events, elements = unpack_from("<II", raw, pos+16)
            pos += 24+events*4
            rows = [unpack_from("<III7f", raw, pos+i*40) for i in range(elements)]
            pos += elements*40
            frames.append(rows)
            if min(bounds[2:]) <= 0:
                raise ValueError("Empty native bounds")
        clips[name] = (bank, fps, frames)
        if facing != 255:
            raise ValueError("Camp clip must support every facing")
    return clips


def inspect(raw, manifest, slots, shape, cells):
    with ZipFile(BytesIO(raw)) as archive:
        if set(archive.namelist()) != {"anim.bin", "build.bin", "atlas-0.tex"}:
            raise ValueError("Unexpected camp ZIP member")
        clips = read_animation(archive.read("anim.bin"))
        texture = archive.read("atlas-0.tex")
        bild = archive.read("build.bin")
    if bild[:8] != b"BILD\x06\0\0\0" or set(clips) != set(manifest["clips"]):
        raise ValueError("Unexpected BILD/clip inventory")
    levels = validate_ktex(texture)
    if levels[0][:2] != shape or max(shape) > 1024:
        raise ValueError("Oversize native KTEX")
    # Inspect the ACTUAL decoded premultiplied archive texture, not source PNGs.
    atlas = decode_ktex(texture)
    decoded = {}
    for i, (name, frame, cel) in enumerate(cells):
        x, y = slots[i]
        decoded[ident(name), frame] = atlas.crop((x, y, x+cel.width, y+cel.height))
    for name in {row[0] for row in cells}:
        ceilings = [decoded[ident(name), level].split()[-1].getextrema()[1] for level in range(STEPS)]
        if ceilings[0] != 0 or len(set(ceilings)) != STEPS or ceilings != sorted(ceilings):
            raise ValueError(f"{name}: decoded texture lost its 16 ordered alpha steps")
    for name, (bank, fps, frames) in clips.items():
        expected = manifest["clips"][name]
        if bank != ident(BANK) or fps != FPS or len(frames) != expected["frames"]:
            raise ValueError(f"{name}: incorrect native timing/bank")
        for endpoint in (frames[0], frames[-1]):
            if any(decoded[row[0], row[1]].split()[-1].getbbox() for row in endpoint):
                raise ValueError(f"{name}: nonzero decoded endpoint")
        # Every encoded frame and element is checked, including chips/droplets.
        for frame in frames:
            for row in frame:
                if (row[0], row[1]) not in decoded or not 0 <= row[1] < STEPS:
                    raise ValueError(f"{name}: missing cel")
        if name == "work_debris":
            if any(len(frame) != 3 for frame in frames):
                raise ValueError("Contact debris must contain exactly three chips")
            for chip in range(3):
                heights = [frame[chip][8] for frame in frames]
                if heights != sorted(heights):
                    raise ValueError("Work chips must fall downward throughout")
        if name == "water_splash":
            if any(len(frame) != 5 for frame in frames):
                raise ValueError("Splash must contain a ripple and four droplets")
            for drop in range(1, 5):
                heights = [frame[drop][8] for frame in frames]
                if abs(heights[-1]) > 1e-5 or min(heights) >= -1 or heights[-2] <= heights[len(frames)//2]:
                    raise ValueError("Splash droplets must return to the water")
        print(f"CLIP {name}: {len(frames)} frames / {len(frames)/fps:.2f}s, "
              f"alpha<={expected['alpha_ceiling']:.2f}, endpoints=0")
    return clips, decoded


def inspect_runtime(clips):
    lua = (ROOT / "scripts/palcraft/camp_visuals.lua").read_text()
    if not re.search(r'local BANK = "pc_camp_ambient"', lua) or "pc_fx_" in lua:
        raise ValueError("Camp runtime still depends on a combat bank")
    table = re.search(r"local CLIPS = \{(.*?)\n\}", lua, re.S)
    if not table:
        raise ValueError("Missing runtime clip contract")
    used = set(re.findall(r"^\s*(\w+)\s*=", table[1], re.M))
    contract = re.findall(r"^\s*(\w+)\s*=\s*\{ duration = ([\d.]+), alpha = ([\d.]+)", table[1], re.M)
    manifest = json.loads(MANIFEST.read_text())["clips"]
    if len(contract) != len(clips):
        raise ValueError("Incomplete runtime timing/alpha contract")
    for name, duration, alpha in contract:
        if (name not in clips or abs(float(duration)-len(clips[name][2])/clips[name][1]) > 1e-6
                or abs(float(alpha)-manifest[name]["alpha_ceiling"]) > 1e-6):
            raise ValueError(f"{name}: runtime timing/alpha differs from native contract")
    requested = set(re.findall(r'clip\s*=\s*"(\w+)"', lua))
    requested.update(re.findall(r'cue\([^\n]*?"(\w+)"', lua))
    if not requested <= used or used != set(clips):
        raise ValueError(f"Runtime/ZIP mismatch: {sorted((requested-used) | (used ^ set(clips)))}")
    if re.search(r"inst\.(?:AnimState|Transform):SetScale\(", lua):
        raise ValueError("Camp feedback must never scale the whole building")
    for name in used:
        if clips[name][0] != ident(BANK):
            raise ValueError(f"{name}: incorrect bank hash")
    prefab = (ROOT / "scripts/prefabs/pc_camp_fx.lua").read_text()
    if re.findall(r'Asset\("ANIM", "([^"]+)"\)', prefab) != ["anim/pc_camp_ambient.zip"]:
        raise ValueError("Camp prefab must load only its own animation archive")
    print(f"STATIC (bank, clip): {len(used)}/{len(clips)} valid; all runtime requests resolved")


def render_frame(frame, decoded, size=72, gain=1., ground=False):
    image = Image.new("RGBA", (size, size))
    for row in reversed(frame):
        sprite = decoded[row[0], row[1]].convert("RGBA")
        a, b, c, d, tx, ty = row[3:9]
        if b or c or a <= 0 or d <= 0:
            raise ValueError("Unexpected inspection affine")
        flat = .38 if ground else 1.
        sprite = sprite.resize((max(1, round(sprite.width*a*.52)),
                                max(1, round(sprite.height*d*.52*flat))), Image.Resampling.LANCZOS)
        sprite.putalpha(sprite.getchannel("A").point([round(i*gain) for i in range(256)]))
        image.alpha_composite(sprite, (round(size/2+tx*.52-sprite.width/2),
                                      round(size/2+ty*.52*flat-sprite.height/2)))
    # Return premultiplied colour once, ready to add to the dark review backing.
    return Image.merge("RGB", image.convert("RGBa").split()[:3])


def contact_sheet(manifest, clips, decoded):
    width, cell, columns = 1440, 72, 20
    height = 64+sum(130+((item["frames"]+columns-1)//columns)*cell
                    for item in manifest["clips"].values())
    sheet = Image.new("RGB", (width, height), (30, 36, 34))
    pen = ImageDraw.Draw(sheet)
    pen.text((16, 12), "PC CAMP AMBIENT | native DXT5 decode | 40 FPS | every encoded frame", fill=(228, 218, 190))
    pen.text((16, 32), "KEY: runtime alpha ceiling / source opacity. GRID: all numbered frames. Ground uses approximate flat projection; no in-game bloom.", fill=(174, 186, 171))
    y, sections = 64, {}
    for name, item in manifest["clips"].items():
        frames = clips[name][2]
        start = y
        pen.text((16, y+4), f"{name} | {len(frames)}/{FPS} = {len(frames)/FPS:.2f}s | alpha <= {item['alpha_ceiling']:.2f}", fill=(226, 213, 178))
        pen.text((16, y+20), item["motion"], fill=(150, 171, 159))
        for j in range(8):
            i = round((len(frames)-1)*j/7)
            native = render_frame(frames[i], decoded, size=88, gain=item["alpha_ceiling"], ground=item.get("ground", False))
            detail = render_frame(frames[i], decoded, size=88, ground=item.get("ground", False))
            for offset, image in ((0, native), (704, detail)):
                back = Image.new("RGBA", image.size, (30, 36, 34, 255))
                # Use premultiplied channels directly in the review composite.
                rgb = ImageChops.add(back.convert("RGB"), image.convert("RGB"))
                sheet.paste(rgb, (offset+j*88, y+38))
        y += 130
        for i, frame in enumerate(frames):
            preview = render_frame(frame, decoded, ground=item.get("ground", False))
            back = Image.new("RGB", preview.size, (30, 36, 34))
            thumb = ImageChops.add(back, preview.convert("RGB"))
            x, dy = i % columns*cell, i // columns*cell
            sheet.paste(thumb, (x, y+dy))
            pen.text((x+2, y+dy+2), str(i), fill=(115, 133, 121))
        y += ((len(frames)+columns-1)//columns)*cell
        sections[name] = [0, start, width, y]
    sheet.save(SHEET, "WEBP", lossless=True, method=6)
    return sections


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--twice", action="store_true", help="independently build twice and compare every byte")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    if (manifest["schema"] != 1 or manifest["bank"] != BANK or manifest["fps"] != FPS
            or manifest["alpha_steps"] != STEPS or manifest["max_atlas_side"] != 1024
            or len(manifest["clips"]) != 12):
        raise ValueError("Changed camp native contract")
    images, clips = sources(manifest), tracks(manifest)
    raw, slots, shape, cells = build(images, clips)
    if args.twice:
        second = build(sources(manifest), tracks(manifest))[0]
        if second != raw:
            raise ValueError("Nondeterministic camp archive")
    native, decoded = inspect(raw, manifest, slots, shape, cells)
    inspect_runtime(native)
    sections = contact_sheet(manifest, native, decoded)
    OUTPUT.write_bytes(raw)
    report = dict(bank=BANK, fps=FPS, frames=sum(v["frames"] for v in manifest["clips"].values()),
                  alpha_steps=STEPS, atlas=list(shape), format="KTEX/DXT5", zip_bytes=len(raw),
                  sha256=sha256(raw).hexdigest(), twice_byte_identical=args.twice,
                  sheet=str(SHEET), sheet_bytes=SHEET.stat().st_size, sheet_sections=sections)
    (ART / "inspection.json").write_text(json.dumps(report, indent=2)+"\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
