#!/usr/bin/env python3
"""Build only a warm antler override, preserving every vanilla BILD vertex."""
import argparse
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from struct import pack, unpack_from
import tempfile
from zipfile import ZipFile

from PIL import Image

from build_handdrawn_batch2 import archive_bytes
from build_world import ident, string, symbols
from dxt5 import decode_ktex, encode_ktex

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DST = Path("/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together")
NAME, SYMBOL = "pc_beefalo_skin", "beefalo_antler"


def antlers(data):
    if data[:8] != b"BILD\x06\x00\x00\x00":
        raise ValueError("Expected vanilla BILD v6")
    position = 20 + unpack_from("<I", data, 16)[0]
    count = unpack_from("<I", data, position)[0]
    position += 4
    atlases = []
    for _ in range(count):
        length = unpack_from("<I", data, position)[0]
        position += 4
        atlases.append(data[position:position+length].decode())
        position += length
    frames = None
    for _ in range(unpack_from("<I", data, 8)[0]):
        symbol, count = unpack_from("<II", data, position)
        position += 8
        if symbol == ident(SYMBOL):
            frames = [unpack_from("<II4fII", data, position+i*32) for i in range(count)]
        position += count*32
    count = unpack_from("<I", data, position)[0]
    position += 4
    vertices = [unpack_from("<6f", data, position+i*24) for i in range(count)]
    if not frames or any(f[6]+f[7] > count for f in frames):
        raise ValueError("Missing or invalid vanilla antler symbol")
    return atlases, frames, vertices


def compile_skin(dst):
    with ZipFile(dst / "data/anim/beefalo_build.zip") as source:
        atlases, frames, vertices = antlers(source.read("build.bin"))
        selected = [v for f in frames for v in vertices[f[6]:f[6]+f[7]]]
        used = sorted({int(v[5]) for v in selected})
        if any(v[5] != int(v[5]) or not 0 <= int(v[5]) < len(atlases) for v in selected):
            raise ValueError("Invalid vanilla atlas reference")
        textures = [source.read(atlases[i]) for i in used]
    build = bytearray(pack("<4sIII", b"BILD", 6, 1, len(frames)))
    build += string(NAME) + pack("<I", len(used))
    for i in range(len(used)):
        build += string(f"atlas-{i}.tex")
    build += pack("<II", ident(SYMBOL), len(frames))
    offset = 0
    for f in frames:
        build += pack("<II4fII", *f[:6], offset, f[7])
        offset += f[7]
    build += pack("<I", len(selected))
    for vertex in selected:
        build += pack("<6f", *vertex[:5], used.index(int(vertex[5])))
    build += symbols([SYMBOL])
    # Match the approved master's honey-gold accent without replacing its portrait.
    with Image.open(ROOT / "art_raw/pets/beefalo_base.png") as original:
        image = original.convert("RGBA")
        gold = [p for p in image.getdata() if p[3] >= 240 and p[0] > p[1]*1.2 and p[1] > p[2]*1.4]
    if not gold:
        raise ValueError("Canonical master has no gold accent")
    mean = [sum(p[i] for p in gold)/len(gold) for i in range(3)]
    palette = [1-.12*(1-c/mean[0]) for c in mean]
    payload = [("build.bin", bytes(build))]
    for i, texture in enumerate(textures):
        image = decode_ktex(texture).convert("RGBA")
        channels = list(image.split())
        for channel, multiplier in enumerate(palette):
            channels[channel] = channels[channel].point([round(v*multiplier) for v in range(256)])
        payload.append((f"atlas-{i}.tex", encode_ktex(Image.merge("RGBA", channels))))
    encoded = archive_bytes(payload)
    # No ANIM bank: all standard animations remain the unmodified DST assets.
    with ZipFile(BytesIO(encoded)) as archive:
        names, output_frames, output_vertices = antlers(archive.read("build.bin"))
        if output_frames != [(*f[:6], sum(x[7] for x in frames[:j]), f[7]) for j, f in enumerate(frames)]:
            raise ValueError("Vanilla antler frame geometry changed")
        if any(a[:5] != b[:5] for a, b in zip(selected, output_vertices)) or len(selected) != len(output_vertices):
            raise ValueError("Vanilla antler vertices/UV changed")
        if "anim.bin" in archive.namelist() or any(name not in archive.namelist() for name in names):
            raise ValueError("Expected complete build-only archive")
    return encoded


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst", type=Path, default=DEFAULT_DST)
    parser.add_argument("--twice", action="store_true")
    args = parser.parse_args()
    encoded = compile_skin(args.dst)
    if args.twice and encoded != compile_skin(args.dst):
        raise ValueError("Independent compilations differ")
    output = ROOT / f"anim/{NAME}.zip"
    with tempfile.TemporaryDirectory(prefix="pc-beefalo-build-", dir=output.parent) as folder:
        staged = Path(folder) / output.name
        staged.write_bytes(encoded)
        staged.replace(output)
    print(NAME, "build_only", "sha256="+sha256(encoded).hexdigest(), "byte_identical="+str(args.twice))


if __name__ == "__main__":
    main()
