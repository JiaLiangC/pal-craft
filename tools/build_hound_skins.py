#!/usr/bin/env python3
"""Seven native four-facing hound skins: original round eyes and stout legs."""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw
from vanilla_skin import (ROOT, DEFAULT_DST, INK, TEAL, GOLD, braid, moon, palette,
                          master_palette, compile_skin, write_skin, load_build, clip, sheet, composite)

SKINS={
    "pc_hound_skin":("hound","hound_base.png","base"),
    "pc_firehound_skin":("hound_red","firehound_base.png","fire"),
    "pc_icehound_skin":("hound_ice","icehound_base.png","ice"),
    "pc_frostfirehound_skin":("hound","frostfire_hound_base.png","split"),
    "pc_hound_alpha_skin":("hound","hound_alpha.png","alpha"),
    "pc_firehound_chef_skin":("hound_red","firehound_chef.png","chef"),
    "pc_icehound_warden_skin":("hound_ice","icehound_warden.png","warden"),
}


def paint(style,symbol,index,sprite):
    if symbol=="hound_eye":
        if index in (1,2): return None
        w,h=sprite.size
        eye=Image.new("RGBA",sprite.size)
        d=ImageDraw.Draw(eye)
        d.ellipse((w*.20,h*.26,w*.88,h*.91),fill="#f7efda",outline=INK,width=4)
        d.ellipse((w*.53,h*.45,w*.76,h*.78),fill=INK)
        d.ellipse((w*.58,h*.47,w*.64,h*.55),fill="#ffffff")
        d.arc((w*.12,h*.12,w*.94,h*.66),190,340,fill=INK,width=4)
        return eye
    if symbol in ("hound_tongue","hound_maw","hound_nose"):
        return None
    coat={"base":("#3f3028","#76513b","#b3aaa0"),
          "alpha":("#302a25","#5d5144","#b4aba0"),
          "fire":("#56271f","#a44a2d","#e0a454"),
          "chef":("#4a2620","#9c492f","#dda15a"),
          "ice":("#354351","#7899af","#e1e7df"),
          "warden":("#2d3f50","#7194ac","#e1e7e3"),
          "split":("#54281f","#a44a2d","#e0a454")}[style]
    master=next(master for _,master,current in SKINS.values() if current==style)
    coat=master_palette(master,coat)
    original=sprite
    sprite=palette(sprite,*coat)
    w,h=sprite.size
    if style in ("base","alpha") and symbol=="hound_body" and index not in (1,8):
        greys=master_palette(master,("#555c60","#a6adae","#e2e2d5"))
        highlight=palette(original,*greys)
        mask=Image.new("L",sprite.size)
        ImageDraw.Draw(mask).polygon([(w*.05,h*.22),(w*.46,h*.15),(w*.37,h*.26),
            (w*.57,h*.28),(w*.33,h*.35),(w*.53,h*.40),(w*.26,h*.46),
            (w*.40,h*.52),(w*.06,h*.60)],fill=255)
        sprite=Image.composite(highlight,sprite,mask)
    if style=="split":
        icy=palette(original,"#354351","#7899af","#e1e7df")
        if symbol in ("hound_body","hound_tail"):
            if symbol=="hound_tail": sprite=icy
            else:
                mask=Image.new("L",sprite.size)
                ImageDraw.Draw(mask).polygon([(0,0),(w*.52,0),(w*.40,h*.4),(w*.58,h*.6),(w*.45,h),(0,h)],fill=255)
                sprite=Image.composite(icy,sprite,mask)
    draw=ImageDraw.Draw(sprite)
    if symbol=="hound_upperjaw":
        braid(draw,(w*.12,h*.10,w*.84,h*.22),ornate=style in ("alpha","chef"),iron=style=="warden")
    elif symbol=="hound_body":
        # The forehead extends into the body cel on this native rig; bridge
        # the jaw's brow band here so the eye cannot occlude its central arc.
        front=index in (1,8)
        braid(draw,(w*(.16 if front else .43),h*.065,w*.90,h*.125),
              ornate=style in ("alpha","chef"),iron=style=="warden")
        moon(draw,(w*.48,h*.43),min(w,h)*.13,TEAL,style in ("alpha","warden"))
        if style=="chef":
            draw.line((w*.70,h*.18,w*.82,h*.63),fill=INK,width=10)
            draw.line((w*.70,h*.18,w*.82,h*.63),fill=GOLD,width=6)
            x,y=w*.78,h*.5
            draw.ellipse((x-6,y-6,x+6,y+6),fill=GOLD,outline=INK,width=2)
    return sprite


def preview(dst,output):
    rows=[]
    for name,(_,master,style) in SKINS.items():
        build,textures=load_build(ROOT/"anim"/(name+".zip"))
        row=[(master,Image.open(ROOT/"art_raw/pets"/master).convert("RGBA"))]
        for action,mask,frame in (("idle",8,0),("idle",1,0),("run_loop",1,5),
                                  ("atk",1,6),("jump",1,5),("howl",1,12)):
            row.append((f"{style} {action} face={mask}",composite(build,textures,
                clip(dst/"data/anim/hound_basic.zip",action,mask,frame),scale=.44)))
        rows.append(row)
    sheet(rows,output)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst",type=Path,default=DEFAULT_DST)
    parser.add_argument("--twice",action="store_true")
    parser.add_argument("--preview",type=Path)
    args=parser.parse_args()
    for name,(source,master,style) in SKINS.items():
        if not (ROOT/"art_raw/pets"/master).is_file():
            raise ValueError(f"Missing canonical master {master}")
        painter=lambda s,i,im:paint(style,s,i,im)
        encoded=compile_skin(args.dst,source,name,painter)
        if args.twice and encoded != compile_skin(args.dst,source,name,painter):
            raise ValueError(f"{name}: independent builds differ")
        write_skin(name,encoded,args.twice)
    if args.preview: preview(args.dst,args.preview)


if __name__=="__main__":
    main()
