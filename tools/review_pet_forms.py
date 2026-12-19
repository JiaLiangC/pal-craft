"""Capture registered appearance variants in the same isolated native client.

Run after game_review_qa bootstrap, not alongside video or UI capture.
Only native pixels are cropped. No rig or Pillow-based pose renderer is used.
"""
import argparse
import hashlib
import json
from math import ceil
from pathlib import Path
import re
import subprocess
import tempfile
import time
from PIL import Image

import game_review_qa as qa
from build_pets import KINDS, WIDTH
from check_pet_banks import expected_banks
from petanim.catalog import EXTRAS, timing


RAW = qa.RAW / "forms"
ACTIONS = {"chop":"伐木","mine":"采矿","pick":"采集","dig":"播种","tend":"照料",
           "haul":"装卸","work":"劳作","fish":"垂钓","attack":"攻击","idle":"待机","run":"奔跑"}


def read_events(name, start, tag):
    with (qa.QA/(name+"-output.log")).open("rb") as log:
        log.seek(start)
        return [json.loads(row.split(tag,1)[1]) for row in log.read().decode(errors="replace").splitlines()
                if "]: "+tag in row]


def client_boxes(info, action, frame):
    command = """
    local seen={}
    for _,p in pairs(Ents)do
        if not p.pal_species and p:HasTag("bird") and p:IsValid() then
            p:Hide()
        elseif p.pal_species and p.pal_species.id=="SPECIES" and p._pc_appearance then
            local x,y,z=p.Transform:GetWorldPosition()
            local u,v=TheSim:GetScreenPos(x,y,z)
            local a=p.AnimState
            if a:IsCurrentAnimation("CLIP") and a:GetCurrentAnimationFrame()==FRAME and u>0 and u<1280 then
                seen[p._pc_appearance.build]={u,800-v}
            end
        end
    end
    print("FORM_CLIENT "..json.encode(seen))
    """.replace("SPECIES",info["id"]).replace("CLIP",action).replace("FRAME",str(frame))
    deadline = time.monotonic()+6
    while time.monotonic()<deadline:
        offset = (qa.QA/"client-output.log").stat().st_size
        qa.client(command.replace("\n"," "))
        rows = read_events("client",offset,"FORM_CLIENT ")
        if rows and set(rows[-1])==set(info["builds"]):
            return [rows[-1][k] for k in info["builds"]]
    raise RuntimeError(f"{info['id']} did not replicate {action}[{frame}] to each client build")


def capture(kind, image, origin, banks):
    builds = {k for k,v in banks.items() if v==kind}
    width = 435 if kind=="butterfly" else WIDTH[kind]
    pitch = max(2.15,width/150*1.23+.65)
    if kind in {"shadow_monkey","otter","catcoon","hound","spider_warrior"}:
        pitch *= 1.12
    distance = max(14,min(24,ceil(1.08*pitch*len(builds))))
    qa.client(f"PCShotsClient.Camera({distance},{origin[0]},{origin[1]})")
    offset = (qa.QA/"Master-output.log").stat().st_size
    qa.server(f'PCShots.FormStage("{kind}",{pitch})')
    info, = read_events("Master",offset,"FORM_STAGE ")
    if set(info["builds"])!=builds or len(info["labels"])!=len(builds):
        raise RuntimeError(f"{kind}: wrong appearance set {info}")
    schedule = timing(kind)
    roles = [role for role in EXTRAS if role in schedule]
    action = "fish" if "fish" in roles else (roles or ["work"])[0]
    actions = ["idle","run",action,"tend" if kind=="butterfly" else "attack"]
    info["captions"] = [ACTIONS[a] for a in actions]
    info["poses"] = []
    info["renderer"] = qa.renderer()
    w,h = 224,230
    sheet = Image.new("RGB",(w*len(actions),h*len(builds)))
    for col,clip in enumerate(actions):
        count = schedule[clip][0]
        frame = 0 if clip=="idle" else count//4 if clip=="run" else count//2
        qa.server(f'PCShots.FormPose("{clip}",{frame})')
        boxes = client_boxes(info,clip,frame)
        info["poses"].append([clip,frame])
        time.sleep(.12)
        subprocess.run(["scrot","-o",str(image)],check=True,env=qa.ENV)
        side = round(min(v[0]-u[0] for u,v in zip(boxes,boxes[1:]))*.97)
        if side < 80:
            raise RuntimeError("Too little space around "+kind)
        with Image.open(image) as raw:
            for row,(cx,cy) in enumerate(boxes):
                foot = .92 if kind in {"butterfly","moonmoth","cave_bat","bee"} else .815
                x,y = round(cx-side*.5),round(cy-side*foot)
                box = x,y,x+side,y+round(side*h/w)
                if x<0 or y<0 or box[2]>1280 or box[3]>800:
                    raise RuntimeError(f"{kind} outside camera at {box}")
                sheet.paste(raw.crop(box).resize((w,h),Image.Resampling.LANCZOS),(col*w,row*h))
    dest = RAW / (kind+".webp")
    sheet.save(dest,"WEBP",quality=86,method=5)
    info["file"] = f"{kind}-{hashlib.sha256(dest.read_bytes()).hexdigest()[:12]}.webp"
    (RAW/(kind+".json")).write_text(json.dumps(info,ensure_ascii=False))
    print(kind,len(builds),*actions,flush=True)


@qa.exclusive
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kinds",nargs="*")
    args=parser.parse_args()
    if set(args.kinds)-set(KINDS):
        parser.error("choose species from "+", ".join(KINDS))
    qa.audio()
    qa.server(f'dofile("{qa.REPO}/tools/game_review_motion.lua")')
    log=(qa.QA/"Master-output.log").read_text(errors="replace")
    origin = tuple(map(float,re.findall(r"SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)",log)[-1]))
    RAW.mkdir(parents=True,exist_ok=True)
    banks=expected_banks()
    with tempfile.TemporaryDirectory(dir=qa.QA) as tmp:
        qa.client("PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()")
        try:
            for kind in args.kinds or KINDS:
                capture(kind,Path(tmp)/"frame.png",origin,banks)
        finally:
            qa.server("PCShots.Clear()")
            qa.client("ThePlayer:Show();ThePlayer.HUD:Show()")


if __name__=="__main__":
    main()
