#!/usr/bin/env python3
"""Original Beefalo base and symbol patches, driven by the native six-way bank."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile
from PIL import Image
from beefalo_plate import BASE_RATIO, CHARGE_RATIO, BaseCoat, dress
from build_native_skins import arrange, build_bytes
from vanilla_skin import (ROOT, DEFAULT_DST, Build, validate, load_build, clip, sheet, composite,
                          cargo_bytes, ident, archive_bytes, encode_ktex)

SKINS = {
    "pc_beefalo_skin": ("base", "beefalo_base.png"),
    "pc_beefalo_caravan_skin": ("caravan", "beefalo_caravan.png"),
    "pc_beefalo_iron_skin": ("iron", "evo_beefalo_iron_horn_guard.png"),
}
BASE = "pc_beefalo_skin"
PATCHES = {
    "pc_beefalo_caravan_skin": {"beefalo_headbase", "beefalo_body", "beefalo_antler"},
    "pc_beefalo_iron_skin": {"beefalo_headbase", "beefalo_body", "beefalo_antler"},
}


def approved_coat():
    brief = json.loads((ROOT / "tools/art/beefalo-base-coat.json").read_text())
    approved = brief["approved"]
    path = (ROOT / "art_raw" / approved["out"]).resolve()
    if (approved["build"] != "pc_beefalo_skin" or not path.is_relative_to((ROOT / "art_raw").resolve())
            or sha256(path.read_bytes()).hexdigest() != approved["sha256"]):
        raise ValueError("Expected the approved base Beefalo coat, not a candidate sheet")
    return path


def print_skin(name, coat=None, dst=DEFAULT_DST, *, layered=False):
    # Read socket registrations only. Neither the game's atlas nor yesterday's
    # compiled project skin is an input to the printed pixels.
    with ZipFile(dst / "data/anim/beefalo_build.zip") as archive:
        reference = Build(archive.read("build.bin"))
    style, source = SKINS[name]
    if layered:
        from beefalo_layers import LayerCoat
        painter = LayerCoat(coat or approved_coat())
    else:
        painter = BaseCoat(coat or approved_coat())
    keys = PATCHES.get(name, reference.frames.keys())
    bind, images = {}, {}
    for key in sorted(keys):
        entries = bind[key] = []
        for index, hold, x, y, w, h, *_ in reference.frames[key]:
            size = round(w), round(h)
            if layered:
                piece, pad_x, pad_y = painter.mount(key, index, size, (x-w/2, y-h/2))
            else:
                piece = painter(key, index, size)
                pad_x = pad_y = 0
            if name != BASE:
                piece, extra_x, extra_y = dress(piece, key, index, style, source)
                pad_x += extra_x
                pad_y += extra_y
            box = piece.getchannel("A").getbbox()
            if not box:
                raise ValueError(f"{name}: empty {key}[{index}]")
            left, top, right, bottom = box
            # Trimming must not move the pivot in the animation's local space.
            x += (left + right - size[0] - 2*pad_x) * w / (2 * size[0])
            y += (top + bottom - size[1] - 2*pad_y) * h / (2 * size[1])
            piece = piece.crop(box)
            token = (piece.size, sha256(piece.tobytes()).digest())
            images.setdefault(token, piece)
            entries.append((index, hold, x, y, w*piece.width/size[0], h*piece.height/size[1], token))
    atlas = arrange(images, 2048 if name == BASE else 1024)
    bild = build_bytes(name, bind, [atlas])
    return archive_bytes([("build.bin", bild), ("atlas-0.tex", encode_ktex(atlas[0]))])

def preview(dst, output):
    rows=[]
    build, textures = load_build(ROOT / "anim" / (BASE + ".zip"))
    cargo,textures_cargo=load_build(ROOT/"anim/pc_prop_cargo_logs.zip")
    for name,(style,master) in SKINS.items():
        patch = {}
        if name in PATCHES:
            branch, atlas = load_build(ROOT / "anim" / (name + ".zip"))
            patch = {ident(key): (branch, atlas, key) for key in branch.frames}
        row=[(master,Image.open(ROOT/"art_raw/pets"/master).convert("RGBA"))]
        poses=[("idle_loop",64,0),("walk_loop",1,18),("run_loop",1,5)]
        if style=="base": poses.append(("idle_loop",16,0))
        for action,mask,frame in poses:
            overrides = patch.copy()
            if style == "caravan" and action == "walk_loop":
                overrides[ident("swap_saddle")] = (cargo, textures_cargo, "native_cargo_full")
            row.append((f"{style} {action} face={mask}",composite(build,textures,
                clip(dst/"data/anim"/("beefalo_actions.zip" if action=="run_loop" else "beefalo_basic.zip"),
                     action,mask,frame),size=(480,380),scale=.40*BASE_RATIO,overrides=overrides)))
        if style in ("base","caravan"):
            signature="pc_buddy_beefalo"+ ("_caravan_leader" if style=="caravan" else "")
            sb,st=load_build(ROOT/"anim"/(signature+".zip"))
            row.append(("sig_charge mid / matched scale",composite(sb,st,
                clip(ROOT/"anim"/(signature+".zip"),"sig_charge",1,16),size=(480,380),
                scale=.40*(611/489 if style=="caravan" else CHARGE_RATIO))))
        else:
            sb,st=load_build(ROOT/"anim/pc_beefalo_skin.zip")
            row.append(("Base special mutation",composite(sb,st,
                clip(dst/"data/anim/beefalo_basic.zip","idle_loop",64),size=(480,380),scale=.40*BASE_RATIO,tint=(.78,.85,1))))
        rows.append(row)
    sheet(rows,output,width=480,height=405)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst",type=Path,default=DEFAULT_DST)
    parser.add_argument("--twice",action="store_true")
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--skin", action="append", choices=SKINS)
    parser.add_argument("--output", type=Path, default=ROOT/"anim", help="destination anim directory")
    parser.add_argument("--coat", type=Path, help="review a registered base coat in isolation")
    parser.add_argument("--layered", action="store_true", help="stage experimental portrait cuts; never install over the approved skin")
    args=parser.parse_args()
    output = args.output.resolve()
    live = output == (ROOT/"anim").resolve()
    if args.layered and (live or (output.is_relative_to(ROOT) and not output.is_relative_to(ROOT/".tmp"))):
        parser.error("--layered requires a separate --output outside the project or under .tmp/")
    if args.coat and (live or args.skin != ["pc_beefalo_skin"]):
        parser.error("--coat requires --skin pc_beefalo_skin and an isolated --output")
    if args.preview and not live:
        parser.error("Use pilot_preview.py --anim-dir for staged preview")
    output.mkdir(parents=True, exist_ok=True)
    if not args.skin:
        original=(ROOT/"anim/pc_prop_cargo_logs.zip").read_bytes()
        cargo=cargo_bytes(original)
        if args.twice and (cargo!=cargo_bytes(original) or cargo!=cargo_bytes(cargo)):
            raise ValueError("Native cargo alias compilation is not deterministic/idempotent")
        (output/"pc_prop_cargo_logs.zip").write_bytes(cargo)
    staged = {}
    for name in args.skin or SKINS:
        encoded=print_skin(name, args.coat, args.dst, layered=args.layered)
        if args.twice and encoded != print_skin(name, args.coat, args.dst, layered=args.layered):
            raise ValueError(f"Non-deterministic {name}")
        frames, vertices = validate(encoded, name)
        staged[name] = encoded
        print(f"{name}: build_only {frames} frames, {vertices} vertices, {len(encoded)} bytes")
    for name, encoded in staged.items():
        (output/(name+".zip")).write_bytes(encoded)
    if args.preview: preview(args.dst,args.preview)


if __name__ == "__main__":
    main()
