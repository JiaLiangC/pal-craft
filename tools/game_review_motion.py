"""Record native DST motion from the existing private game_review_qa session."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

import game_review_qa as qa

RAW = qa.RAW / "motion"
LIVE = {
    "garden": ("ActionGarden", "蝴蝶环蜂箱混种", 14, 13),
    "guard": ("DefenseTest", "守卫截击与蝴蝶避险", 16, 8),
    "chop": ("ActionChop", "林场伐木", 15, 5),
    "haul": ("ActionHaul", "负重运送原木", 18, 8),
    "farm": ("ActionFarm", "农田照料", 16, 5),
    "gather": ("ActionGather", "矿区采集", 17, 5),
    "combat": ("ActionCombat", "三犬协同迎战", 15, 6),
    "sleep": ("ActionSleep", "营火夜宿", 16, 5),
    "spa": ("ActionSpa", "温泉休息", 14, 5),
    "evolve": ("ActionEvolve", "猪人进化", 14, 5),
}
LINEUPS = [
    ("pigman beefalo hound", "猪人 · 皮弗娄牛 · 猎犬"),
    ("firehound icehound frostfirehound", "火猎犬 · 冰猎犬 · 冰火变种猎犬"),
    ("bee rabbit grassgekko", "蜜蜂 · 兔子 · 草蜥蜴"),
    ("otter penguin rocky", "水獭 · 冰企鹅 · 石虾"),
    ("rook spider_warrior tallbird", "发条战车 · 蜘蛛战士 · 高脚鸟"),
    ("leif lavae bunnyman", "迷你树精 · 小火龙蝇 · 兔人"),
    ("mole crow butterfly", "鼹鼠 · 乌鸦 · 蝴蝶"),
    ("lightninggoat catcoon moonmoth", "伏特羊 · 浣猫 · 月蛾"),
    ("saladmander shadow_monkey cave_bat", "沙拉蝾螈 · 暗影猴 · 洞穴蝙蝠"),
]
CLIPS = "idle walk run work attack hit frozen sleep_pre sleep_loop sleep_pst death".split()


def encoder():
    path = shutil.which("ffmpeg")
    if path:
        return path
    from imageio_ffmpeg import get_ffmpeg_exe
    return get_ffmpeg_exe()


def wait_for_cast():
    # A server-side spawn does not imply that the previous scene has left
    # the renderer. Compare the replicated species multiset before recording.
    qa.server('local ids={};for _,p in ipairs(PCShots.pets) do ids[#ids+1]=p.pal_species.id end;'
              'table.sort(ids);print("SHOT_REEL",table.concat(ids,","))')
    lines = (qa.QA / 'Master-output.log').read_text(errors='replace').splitlines()
    expected = next(line.split('SHOT_REEL\t')[1].strip() for line in reversed(lines) if ']: SHOT_REEL\t' in line)
    assert re.fullmatch('[a-z_,]+',expected)
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        qa.client('local ids={};for _,p in pairs(Ents) do if p.pal_species and p:HasTag("pal_companion") then '
                  'ids[#ids+1]=p.pal_species.id end end;table.sort(ids);print("SHOT_FRAME",table.concat(ids,","))')
        lines = (qa.QA / 'client-output.log').read_text(errors='replace').splitlines()
        actual = next(line.split('SHOT_FRAME\t')[1].strip() for line in reversed(lines) if ']: SHOT_FRAME\t' in line)
        if actual == expected:
            return
    raise RuntimeError(f'Cast did not reach the client: {expected} vs {actual}')


def record(key, title, distance, duration, scene, species, origin):
    qa.client(f'PCShotsClient.Close();PCShotsClient.Camera({distance},{origin[0]},{origin[1]})')
    if key == "garden":
        qa.server(scene)
        qa.garden_camera()
    elif key == "guard":
        qa.server("PCShots.DefenseTest(true);PCShots.Park()")
    else:
        qa.server(scene+'; PCShots.Park()')
    wait_for_cast()
    time.sleep(3.5 if key == "spa" else .3)
    if species:
        qa.server("PCShots.Demonstrate()")
    elif key == "evolve":
        qa.server("PCShots.player:DoTaskInTime(1.7,PCShots.TriggerEvolution)")
    video = RAW / (key + ".pending.mp4")
    command = [encoder(), "-loglevel", "error", "-y", "-f", "x11grab", "-draw_mouse", "0",
               "-framerate", "20", "-video_size", "1280x800", "-i", ":93.0",
               "-t", str(duration), "-an", "-vf", "crop=960:540:160:130" if species else "scale=1024:640",
               "-c:v", "libx264", "-threads", "2", "-pix_fmt", "yuv420p", "-preset", "veryfast",
               "-crf", "20", "-movflags", "+faststart", str(video)]
    subprocess.run(command, env=qa.ENV, check=True, timeout=duration+20)
    qa.client('assert(TheFrontEnd:GetActiveScreen()==ThePlayer.HUD,"Unexpected overlay")')
    if key == "garden":
        qa.server("assert(PCShots.GardenAudit(8)==8)")
    elif key == "guard":
        qa.server("PCShots.DefenseFinish()")
    qa.server(f'PCShots.Audit("motion_{key}")')
    lines = (qa.QA / "Master-output.log").read_text(errors="replace").splitlines()
    audit = next(json.loads(x.split("SHOT_SERVER_AUDIT ",1)[1]) for x in reversed(lines)
                 if "SHOT_SERVER_AUDIT " in x and f'"motion_{key}"' in x)
    proof = audit["evidence"]
    checks = {"chop":"chop", "haul":"loaded", "combat":"hits", "spa":"recovered",
              "sleep":"fed", "gather":"mine", "farm":"plant", "evolve":"evolved"}
    if species:
        if proof.get("clips") != CLIPS or "butterfly" in species and not proof.get("butterfly_no_attack"):
            raise RuntimeError(f"{key}: incomplete playback {proof}")
    elif key == "garden":
        if proof.get("garden_plants") != 8 or proof.get("garden_seeds") != 8 or proof.get("garden_petals") != 8:
            raise RuntimeError("Garden: incorrect material audit")
    elif key == "guard":
        if proof.get("defense_silk") != 1 or proof.get("defense_engaged") != 2 or not proof.get("defense_restored"):
            raise RuntimeError("Guard duty or silk charge was not restored correctly")
    elif not proof.get(checks[key]):
        raise RuntimeError(f"{key}: missing action evidence {proof}")
    poster = RAW / (key + ".pending.webp")
    subprocess.run([encoder(), "-loglevel","error","-y","-ss","9" if key=="garden" else "1","-i",str(video),
                    "-frames:v","1","-vf","scale=512:-2","-quality","78",str(poster)],check=True)
    digest = hashlib.sha256(video.read_bytes()).hexdigest()[:12]
    result = dict(id=key, title=title, duration=duration, species=species, evidence=proof,
                  video=f"{key}-{digest}.mp4", poster=f"{key}-{digest}.webp")
    video.replace(RAW / result["video"])
    poster.replace(RAW / result["poster"])
    (RAW / (key+".json")).write_text(json.dumps(result,ensure_ascii=False))
    print(key, title, proof, flush=True)


@qa.exclusive
def main():
    scenes = {k:(title,dist,secs,f"PCShots.{name}()",[]) for k,(name,title,dist,secs) in LIVE.items()}
    for i,(names,title) in enumerate(LINEUPS,1):
        ids=names.split()
        listing=",".join(json.dumps(name) for name in ids)
        scenes[f"cast{i}"]=(title,14,10,"PCShots.Lineup({"+listing+"})",ids)
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scenes",nargs="*")
    args=parser.parse_args()
    if set(args.scenes)-scenes.keys():
        parser.error("choose from "+", ".join(scenes))
    RAW.mkdir(exist_ok=True)
    qa.audio()
    subprocess.run(['xdotool','mousemove','16','24'],env=qa.ENV,check=True)
    qa.server(f'dofile("{qa.REPO}/tools/game_review_motion.lua")')
    qa.server(f'dofile("{qa.REPO}/tools/game_review_garden.lua");dofile("{qa.REPO}/tools/game_review_defense.lua")')
    log=(qa.QA / "Master-output.log").read_text(errors="replace")
    origins=re.findall(r'SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)',log)
    origin=tuple(map(float,origins[-1]))
    try:
        for key in args.scenes or scenes:
            if key.startswith("cast") or key in ("garden","guard"):
                qa.client("ThePlayer:Hide();ThePlayer.HUD:Hide()")
            else:
                qa.client("ThePlayer:Show();ThePlayer.HUD:Show()")
            record(key,*scenes[key],origin)
    finally:
        qa.client("ThePlayer:Show();ThePlayer.HUD:Show()")


if __name__=="__main__":
    main()
