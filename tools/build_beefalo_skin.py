#!/usr/bin/env python3
"""Three unified native Beefalo skins, retaining the complete vanilla BILD."""
import argparse
from pathlib import Path
from PIL import Image
from coat_art import print_override
from beefalo_plate import paint_plate
from vanilla_skin import (ROOT, DEFAULT_DST, write_skin, load_build, clip, sheet, composite,
                          cargo_bytes, ident)

SKINS = {
    "pc_beefalo_skin": ("base", "beefalo_base.png"),
    "pc_beefalo_caravan_skin": ("caravan", "beefalo_caravan.png"),
    "pc_beefalo_iron_skin": ("iron", "evo_beefalo_iron_horn_guard.png"),
}
def print_skin(name):
    style, master = SKINS[name]
    return print_override(name,name,lambda key,index,size: paint_plate(style,master,key,index,size))

def preview(dst, output):
    rows=[]
    cargo,textures_cargo=load_build(ROOT/"anim/pc_prop_cargo_logs.zip")
    for name,(style,master) in SKINS.items():
        build,textures=load_build(ROOT/"anim"/(name+".zip"))
        row=[(master,Image.open(ROOT/"art_raw/pets"/master).convert("RGBA"))]
        poses=[("idle_loop",64,0),("walk_loop",1,18),("run_loop",1,5)]
        if style=="base": poses.append(("idle_loop",16,0))
        for action,mask,frame in poses:
            overrides = {ident("swap_saddle"):(cargo,textures_cargo,"native_cargo_full")} if style=="caravan" and action=="walk_loop" else None
            row.append((f"{style} {action} face={mask}",composite(build,textures,
                clip(dst/"data/anim"/("beefalo_actions.zip" if action=="run_loop" else "beefalo_basic.zip"),
                     action,mask,frame),size=(480,380),scale=.40,overrides=overrides)))
        if style in ("base","caravan"):
            signature="pc_buddy_beefalo"+ ("_caravan_leader" if style=="caravan" else "")
            sb,st=load_build(ROOT/"anim"/(signature+".zip"))
            row.append(("sig_charge mid / matched scale",composite(sb,st,
                clip(ROOT/"anim"/(signature+".zip"),"sig_charge",1,16),size=(480,380),
                scale=.40*611/(489 if style=="caravan" else 455))))
        else:
            sb,st=load_build(ROOT/"anim/pc_beefalo_skin.zip")
            row.append(("Base special mutation",composite(sb,st,
                clip(dst/"data/anim/beefalo_basic.zip","idle_loop",64),size=(480,380),scale=.40,tint=(.78,.85,1))))
        rows.append(row)
    sheet(rows,output,width=480,height=405)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst",type=Path,default=DEFAULT_DST)
    parser.add_argument("--twice",action="store_true")
    parser.add_argument("--preview",type=Path)
    args=parser.parse_args()
    cargo_path=ROOT/"anim/pc_prop_cargo_logs.zip"
    original=cargo_path.read_bytes()
    cargo=cargo_bytes(original)
    if args.twice and (cargo!=cargo_bytes(original) or cargo!=cargo_bytes(cargo)):
        raise ValueError("Native cargo alias compilation is not deterministic/idempotent")
    cargo_path.write_bytes(cargo)
    for name in SKINS:
        encoded=print_skin(name)
        if args.twice and encoded != print_skin(name):
            raise ValueError(f"{name}: independent builds differ")
        write_skin(name,encoded,args.twice)
    if args.preview: preview(args.dst,args.preview)


if __name__ == "__main__":
    main()
