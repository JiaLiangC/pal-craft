#!/usr/bin/env python3
"""Compile only Beefalo's two approved 16-cel, 40 FPS charge performances."""
import argparse
from pathlib import Path
from struct import pack, unpack
from types import SimpleNamespace

from PIL import Image

from build_handdrawn_batch2 import archive_bytes, world_build
from build_handdrawn_flagship import crop, held, resize
from build_world import ROOT
from dxt5 import encode_ktex
from petanim.encoder import _animation, _build

PACKS = {
    "pc_buddy_beefalo": "beefalo_charge.png",
    "pc_buddy_beefalo_caravan_leader": "evo_beefalo_caravan_leader_sig_charge.png",
}
SLOTS = ("slot_gear", "slot_pack", "slot_head", "slot_charge", "slot_impact",
         "slot_cargo", "slot_cargo_half")
LIDS = ("lid", "lids", "eyelids")
HOLDS = (2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 3, 3, 3, 3, 2, 2)


def native_float(value):
    return unpack("<f", pack("<f", value))[0]


def source_tracks(name):
    caravan = name.endswith("_caravan_leader")
    with Image.open(ROOT / "art_raw/pets_hd" / PACKS[name]) as source:
        if source.mode != "RGBA" or source.size != (1024, 1024):
            raise ValueError(f"{name}: expected approved 4x4 RGBA sheet")
        cells = [crop(source.crop((i%4*256, i//4*256, (i%4+1)*256, (i//4+1)*256)))[0]
                 for i in range(16)]
    # Retain the old registration constants without loading retired walk/states.
    # Base: 300 / approved walk's 146px median; caravan: 224 / charge entry 116px.
    reference, height = (224, 489.375) if caravan else (300, 516.125)
    ratio = reference / (116 if caravan else 146)
    cels = [resize(cell, ratio) for cell in cells]
    tiny = Image.new("RGBA", (1, 1), (0, 0, 0, 1))
    images = {"body": cels, **{slot: [tiny] for slot in (*SLOTS, *LIDS)}}
    world_ratio = height / reference
    geometry = {key: [SimpleNamespace(size=(native_float(c.width*world_ratio),
                    native_float(c.height*world_ratio))) for c in sprites]
                if key == "body" and caravan else sprites for key, sprites in images.items()}
    positions = ((0, -.55), (-.1, -.5), (.1, -.85 if caravan else -.88),
                 (.2 if caravan else .25, -.5 if caravan else -.55),
                 (.3 if caravan else .35, -.15 if caravan else -.13),
                 (-.1, -.5 if caravan else -.52), (-.1, -.5 if caravan else -.52))
    baseline = .75 if caravan else 0
    frames = []
    for index in held(list(range(16)), HOLDS):
        rows = [(slot, 0, slot, (1 if caravan else .65, 0, 0, 1 if caravan else .65,
                                x*height, baseline+y*height))
                for slot, (x, y) in zip(SLOTS, positions)]
        lids = [(lid, 0, lid, (1, 0, 0, 1, 0, baseline-height*.65)) for lid in LIDS]
        body = ("body", index, "body", (1, 0, 0, 1, 0,
                native_float(baseline-geometry["body"][index].size[1]/2))) if caravan else (
                "body", index, "body", (world_ratio, 0, 0, world_ratio, 0, -cels[index].height*world_ratio/2))
        frames.append(rows + lids + [body] if caravan else rows + [body] + lids)
    return images, [("sig_charge", 5, 40, frames)], geometry, world_ratio if caravan else 1


def build(output=ROOT / "anim"):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    for name in PACKS:
        images, tracks, geometry, ratio = source_tracks(name)
        build_data, sheet, _ = _build(name, images, .75, 1024**2)
        if ratio != 1:
            # Scale only world geometry; the smaller atlas keeps its own UVs.
            build_data = world_build(build_data, images, ratio, (2048, 2048))
        animation, *_ = _animation(name, geometry, tracks, snap_bounds=True)
        encoded = archive_bytes((("anim.bin", animation), ("build.bin", build_data),
                                 ("atlas-0.tex", encode_ktex(sheet))))
        target = output / (name + ".zip")
        target.write_bytes(encoded)
        # Compatibility ANIM must use the same compact body[0..15] indices.
        if name == "pc_buddy_beefalo":
            (output / "pc_sig_beefalo.zip").write_bytes(archive_bytes((("anim.bin", animation),)))
        print(f"{name}: {len(encoded)} bytes, {sheet.width}x{sheet.height}, sig_charge 32 ticks / 16 cels @ 40 FPS")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    build(parser.parse_args().output)


if __name__ == "__main__":
    main()
