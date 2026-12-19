"""Alternate native and companion locomotion in the isolated screenshot world."""
import argparse
import json
import os
from pathlib import Path
import re
import statistics
import time

import game_review_qa as qa


STAGE = """
local q=PCShots
assert(TheNet:GetServerName()=="PalCraftScreenshotQA" and #AllPlayers==1)
q.Clear()
local mod=USE_MOD
local kinds={"pigman","beefalo","hound"}
for i=1,COUNT do
    local x,z=((i-1)%6-2.5)*3.45,(math.floor((i-1)/6)-1)*3.6
    local id=kinds[(i-1)%3+1]
    local pet=mod and q.Pet(id,1,false,x,z) or q.Spawn(id,x,z)
    pet:StopBrain()
    pet.components.locomotor:Stop()
    pet.sg:Stop()
    pet.Transform:SetRotation(0)
    pet:AddTag("pc_qa_bench")
    local clip=id=="hound" and "run" or "walk"
    pet.AnimState:PlayAnimation(mod and clip or clip.."_loop",true)
    assert(pet.AnimState:GetCurrentAnimationLength()>0)
end
q.player.Physics:Teleport(q.x+9,0,q.z+6)
"""


def ticks(pid):
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")",1)[1].split()
    return (int(fields[11])+int(fields[12])) / os.sysconf("SC_CLK_TCK")


def measure(companions, count, client_pid, server_pid, seconds):
    qa.server(STAGE.replace("COUNT",str(count)).replace("USE_MOD",str(companions).lower()).replace("\n"," "))
    time.sleep(2.5)
    tag = "MOTION_FPS_" + str(time.time_ns())
    log = qa.QA / "client-output.log"
    offset = log.stat().st_size
    samples = seconds*4
    qa.client(f"""
        local n=0
        for _,pet in pairs(Ents) do
            if pet:HasTag("pc_qa_bench") then
                local pos=pet:GetPosition()
                local x,y=TheSim:GetScreenPos(pos.x,1,pos.z)
                if x>0 and x<1280 and y>0 and y<800 and pet.AnimState:GetCurrentAnimationLength()>0 then n=n+1 end
            end
        end
        assert(n=={count},"visible cast="..n)
        for i=1,{samples} do
            ThePlayer:DoTaskInTime(i*.25,function() print("{tag}",TheSim:GetFPS()) end)
        end
    """.replace("\n"," "))
    pids = client_pid, server_pid
    before = list(map(ticks,pids))
    start = time.monotonic()
    time.sleep(seconds+.4)
    elapsed = time.monotonic()-start
    cpu = [round((ticks(pid)-v)/elapsed*100,1) for pid,v in zip(pids,before)]
    with log.open("rb") as stream:
        stream.seek(offset)
        lines = stream.read().decode(errors="replace")
    values = [float(n) for n in re.findall(r"\]: "+tag+r"\s+([0-9.]+)",lines)]
    if len(values) != samples:
        raise RuntimeError(f"Only {len(values)} of {samples} client samples arrived")
    return dict(actor="companion" if companions else "native",count=count,
                fps=round(statistics.median(values),2),min_fps=round(min(values),2),
                client_cpu_percent=cpu[0],server_cpu_percent=cpu[1])


@qa.exclusive
def run(seconds):
    qa.audio()
    client = json.loads((qa.RAW / "audio-route.json").read_text())["pid"]
    server = json.loads((qa.QA / "pids.json").read_text())["Master"]
    log = (qa.QA / "Master-output.log").read_text(errors="replace")
    coords = re.findall(r"SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)",log)
    x,z = map(float,coords[-1])
    qa.client(f"PCShotsClient.Close();PCShotsClient.Camera(24,{x},{z});ThePlayer:Hide();ThePlayer.HUD:Hide()")
    try:
        for mod in (False,True,True,False):
            print(json.dumps(measure(mod,18,client,server,seconds)),flush=True)
    finally:
        qa.server("PCShots.Clear()")
        qa.client("ThePlayer:Show();ThePlayer.HUD:Show()")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, choices=range(3,31), default=5)
    run(parser.parse_args().seconds)
