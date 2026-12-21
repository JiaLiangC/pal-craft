#!/usr/bin/env python3
"""Three unified native Beefalo skins, retaining the complete vanilla BILD."""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw
from vanilla_skin import (ROOT, DEFAULT_DST, INK, TEAL, GOLD, braid, moon, leaf,
                          palette, master_palette, compile_skin, write_skin, load_build, clip, sheet, composite,
                          cargo_bytes, ident)

SKINS = {
    "pc_beefalo_skin": ("base", "beefalo_base.png"),
    "pc_beefalo_caravan_skin": ("caravan", "beefalo_caravan.png"),
    "pc_beefalo_iron_skin": ("iron", "evo_beefalo_iron_horn_guard.png"),
}
SYMBOLS = ("beefalo_headbase", "beefalo_body", "beefalo_antler", "beefalo_facebase",
           "beefalo_beard", "beefalo_tail", "beefalo_hoof")


def paint(style, symbol, index, sprite):
    if symbol not in (*SYMBOLS,"beefalo_jowls","beefalo_nose","beffalo_lips","beefalo_mouthmouth","beefalo_lip_crease"):
        return None
    fur = {"base":("#65442b","#9b724d","#dfc298"),
           "caravan":("#685037","#ab8a60","#e4cda2"),
           "iron":("#493023","#875c3e","#c89b68")}[style]
    if symbol in ("beefalo_facebase","beefalo_beard","beefalo_nose","beffalo_lips","beefalo_mouthmouth","beefalo_lip_crease"):
        fur=("#30241c","#624736","#9a7957")
    elif symbol == "beefalo_antler":
        fur=("#897755","#c9bb9d","#e6dbc4")
    master=next(master for current,master in SKINS.values() if current==style)
    fur=master_palette(master,fur)
    original=sprite
    sprite=palette(sprite,*fur)
    w,h=sprite.size
    draw=ImageDraw.Draw(sprite)
    if symbol == "beefalo_headbase":
        cream=palette(original,"#70513a","#c5a57b","#efdbb7")
        mask=Image.new("L",sprite.size)
        md=ImageDraw.Draw(mask)
        md.rectangle((0,h*.34,w,h),fill=255)
        md.ellipse((w*.16,h*.28,w*.84,h*1.05),fill=0)
        sprite=Image.composite(cream,sprite,mask)
        draw=ImageDraw.Draw(sprite)
        # Above facebase occlusion: forehead arc, never the lower muzzle.
        braid(draw,(w*.15,h*.18,w*.85,h*.28),ornate=style=="caravan",iron=style=="iron")
    elif symbol == "beefalo_body":
        if index==7:
            # Frames 0/7 share UVs. At this height the front head hides the
            # continuation, while the rear-facing torso exposes its full arc.
            braid(draw,(w*.15,h*.34,w*.85,h*.40),ornate=style=="caravan",iron=style=="iron")
        if index in (1,2,5,6,8):
            x,y=w*.20,h*.52
            r=min(w,h)*.14
            if style == "caravan":
                box=(w*.04,h*.32,w*.42,h*.73)
                draw.rounded_rectangle(box,radius=14,fill="#244e4d",outline=INK,width=6)
                draw.rounded_rectangle((box[0]+4,box[1]+4,box[2]-4,box[3]-4),radius=12,outline=GOLD,width=3)
                moon(draw,(x,y),r,"#dfb963",True)
            else:
                moon(draw,(x,y),r,TEAL,style=="iron")
                if style == "iron":
                    for flip in (-1,1):
                        leaf(draw,x+flip*r*.85,y+r*.85,r*.60,flip)
                        leaf(draw,x+flip*r*.95,y+r*.40,r*.5,flip,color=GOLD)
        elif index in (0,7) and style == "caravan":
            braid(draw,(w*.13,h*.72,w*.87,h*.77))
            x,y=w*.5,h*.87
            draw.line((x,h*.77,x,y),fill=INK,width=6)
            draw.ellipse((x-13,y-18,x+13,y+16),fill=GOLD,outline=INK,width=3)
            draw.arc((x-10,y-14,x+10,y+12),0,180,fill="#edcf85",width=3)
            draw.line((x-9,y+8,x+9,y+8),fill=INK,width=3)
    elif symbol == "beefalo_antler" and style != "base":
        for off in ((0,) if style=="caravan" else (-.10,.07)):
            points=[(.47,.65+off),(.56,.55+off),(.83,.74+off),(.77,.84+off)]
            points=[(w*(1-x if index==1 else x),h*y) for x,y in points]
            draw.polygon(points,fill=GOLD if style=="caravan" else "#454441",outline=INK,width=3)
            draw.line(points+[points[0]],fill="#bd8b43",width=2)
            for t in (.15,.45,.75):
                xx=points[0][0]*(1-t)+points[2][0]*t
                yy=points[0][1]*(1-t)+points[2][1]*t
                draw.ellipse((xx-2,yy-2,xx+2,yy+2),fill="#ebc374",outline=INK)
    if symbol=="beefalo_mouthmouth":
        # Preserve ivory teeth inside the dark-umber animated mouth.
        mask=original.convert("RGB").convert("L").point(lambda v:255 if v>190 else 0)
        sprite=Image.composite(original,sprite,mask)
    return sprite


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
    for name,(style,master) in SKINS.items():
        painter=lambda s,i,im:paint(style,s,i,im)
        encoded=compile_skin(args.dst,"beefalo_build",name,painter)
        if args.twice and encoded != compile_skin(args.dst,"beefalo_build",name,painter):
            raise ValueError(f"{name}: independent builds differ")
        write_skin(name,encoded,args.twice)
    if args.preview: preview(args.dst,args.preview)


if __name__ == "__main__":
    main()
