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
    "pigman_fx": ("PigmanFX", "手绘逐帧猪人 + 森林领班 · 昼夜 40 FPS 重劈与三层特效", 14, 23),
    "logger": ("LoggerStage", "手绘逐帧基础猪人 · 走跑与五次第 15 帧伐木接触", 14, 11),
    "garden": ("ActionGarden", "蝴蝶环蜂箱混种", 14, 19),
    "guard": ("DefenseTest", "守卫截击与蝴蝶避险", 16, 8),
    "chop": ("ActionChop", "手绘逐帧森林领班 · 林场伐木", 14, 8),
    "haul": ("ActionHaul", "负重运送原木", 18, 8),
    "farm": ("ActionFarm", "农田照料", 16, 7),
    "gather": ("ActionGather", "矿区采集", 17, 5),
    "fish": ("ActionFish", "水獭垂钓与活鱼入仓", 15, 12),
    "combat": ("ActionCombat", "三犬协同迎战", 15, 9),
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
CLIPS = "idle walk run primary secondary work attack cast guard hit frozen sleep_pre sleep_loop sleep_pst death".split()
LENS = {"cast2":1.13,"cast3":2.02,"cast4":1.22,"cast5":1.16,
        "cast6":1.17,"cast8":1.43,"cast9":1.5}
JOBS = {"chop", "haul", "farm", "gather", "combat", "fish"}


def verify_live(key, proof):
    contacts = proof.get("contacts", {})
    if key == "cast1":
        routing=proof.get('beefalo',{})
        expected=dict(zip(CLIPS, ('idle_loop','walk_loop','run_loop','walk_loop','idle_loop','graze_loop',
            'atk','sig_charge','alert_idle','hit','frozen','sleep_pre','sleep_loop','sleep_pst','death')))
        if set(routing)!=set(expected) or proof.get('beefalo_facings')!=[0,90,180,270]:
            raise ValueError(f'Beefalo: incomplete native playback/facing evidence: {proof}')
        for action,clip in expected.items():
            row=routing[action]
            signature=action=='cast'
            if (row['clip']!=clip or row['bank']!=('pc_buddy_beefalo' if signature else 'beefalo')
                    or row['signature']!=signature or row['length']<=0
                    or not signature and row.get('skin')!='pc_beefalo_skin'):
                raise ValueError(f'Beefalo: incorrect signature/restore routing: {action}: {row}')
    if key in ('cast1','cast2'):
        species = ['hound'] if key=='cast1' else ['firehound','icehound','frostfirehound']
        expected=dict(zip(CLIPS, ('idle','run_loop','run_loop','eat_loop','idle','eat_loop',
            'atk','howl','taunt','hit','frozen','sleep_pre','sleep_loop','sleep_pst','death')))
        for id in species:
            routing=proof.get('hounds',{}).get(id,{})
            clips=routing.get('clips',{})
            if set(clips)!=set(expected): raise ValueError(f'{id}: incomplete native clips: {routing}')
            build={'firehound':'hound_red','icehound':'hound_ice'}.get(id,'hound')
            if routing['build']!=build or routing['skin']!='pc_'+id+'_skin' or routing['consistent'] is not True:
                raise ValueError(f'{id}: native skin/build changed during playback: {routing}')
            for action,clip in expected.items():
                row=clips[action]
                if row['clip']!=clip or row['length']<=0:
                    raise ValueError(f'{id}: incorrect native skin/clip: {row}')
    if key in JOBS and (not contacts or proof.get("desync")):
        raise ValueError(f"{key}: missing or mistimed contact: {proof}")
    if key in ("chop","logger"):
        strikes = proof.get("strikes", [])
        if (len(strikes) < 2 or any(i != 15 for i in strikes)
                or contacts.get("chop") != len(strikes) or not proof.get("timber") or not proof.get("chop")):
            raise ValueError(f"Chop: expected real damage and collected timber: {proof}")
    if key == "logger":
        path = proof["route"]
        if (not path.get("done") or path.get("rehearsal") or proof.get("desync")
                or path["walk"]<4 or path["run"]<3 or path["advance"]<7
                or not path["felled"] or path["logs"]<1 or path["strikes"]!=proof["strikes"]
                or path.get("responses")!=len(path["strikes"])-1 or path.get("restores")!=path["responses"]):
            raise ValueError(f"Logger: missing actual travel or harvesting: {proof}")
    if key == "haul" and not (proof.get("loaded") == 12 and proof.get("layer") == "slot_cargo"
                               and proof.get("native_cargo") == "native_cargo_full"
                               and proof.get("skin") == "pc_beefalo_caravan_skin"
                               and proof.get("unloaded") and proof.get("empty")):
        raise ValueError(f"Haul: incomplete cargo round trip: {proof}")
    if key == "combat" and not (proof.get("hits") and (contacts.get("cast") or contacts.get("jump")) and
                                {"pack_pounce","flame_combo","cold_breath"} <= proof.get("skills",{}).keys()):
        raise ValueError(f"Combat: no actual skill impact: {proof}")
    if key == "pigman_fx" and not (proof.get("phases", {}).get("day") and proof.get("phases", {}).get("night")
            and proof.get("playback", {}).get("pc_buddy_pigman") == "sig_cleave"
            and proof.get("playback", {}).get("pc_buddy_pigman_forest_foreman") == "sig_cleave"
            and proof.get("handdrawn")
            and all(abs(proof.get("phase_builds", {}).get(phase+":"+bank, 0)-.8) < .001
                    for phase in ("day", "night") for bank in ("pc_buddy_pigman", "pc_buddy_pigman_forest_foreman"))
            and {"attack", "fire", "lightning", "shadow", "lunar"} <= proof.get("elements", {}).keys()):
        raise ValueError(f"Pigman FX: missing native signature or day/night cues: {proof}")
    if key == "gather" and not (contacts.get("mine") and contacts.get("pick") and proof.get("gather")):
        raise ValueError(f"Mine and gather: incomplete contacts: {proof}")
    if key == "farm" and not (proof.get("plant") and proof.get("harvest") and contacts.get("tend")):
        raise ValueError(f"Farm: incomplete work cycle: {proof}")
    if key == "garden" and (contacts.get("dig") != 8 or proof.get("desync")):
        raise ValueError(f"Garden: expected eight distinct planting contacts: {proof}")
    if key == "fish" and not (contacts.get("fish")==1 and proof.get("rod_used")==1
            and proof.get("catch")=="pondfish" and proof.get("fish_stored")):
        raise ValueError(f"Fish: expected exactly one live catch, rod use and deposit: {proof}")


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
    if key == "logger":
        qa.server(f'dofile("{qa.REPO}/tools/game_review_field.lua")')
        origin = origin[0]-1.0,origin[1]
    qa.client(f'PCShotsClient.Close();PCShotsClient.Camera({distance},{origin[0]},{origin[1]})')
    if key in LENS:
        # Magnify with the native camera, not the pet's gameplay Transform.
        qa.client(f'local z={LENS[key]};TheCamera:SetFOV(math.deg(2*math.atan(math.tan(math.rad(20))/z)));'
                  f'TheCamera:SetOffset(Vector3({origin[0]},1.5/z,{origin[1]}));TheCamera:Snap()')
    if key == "garden":
        qa.server(scene)
        qa.garden_camera()
    elif key == "guard":
        qa.server("PCShots.DefenseTest(true);PCShots.Park()")
    elif key in JOBS:
        qa.server("PCShots.starts={};"+scene+";PCShots.Park()")
    else:
        qa.server(scene+'; PCShots.Park()')
    wait_for_cast()
    time.sleep(3.5 if key == "spa" else .3)
    if key == "pigman_fx":
        qa.client('local seen={};local task;task=ThePlayer:DoPeriodicTask(.1,function() '
                  'local phase=TheWorld.state.phase;'
                  'for _,p in pairs(Ents) do if p.pal_species and p.pal_species.id=="pigman" '
                  'and p.AnimState:IsCurrentAnimation("sig_cleave") then '
                  'local build=p.AnimState:GetBuild();local key=phase..":"..build;'
                  'if not seen[key] then seen[key]=true;'
                  'print("SHOT_MYTH_CLIENT "..json.encode({phase=phase,build=build,clip="sig_cleave",'
                  'frame=p.AnimState:GetCurrentAnimationFrame(),length=p.AnimState:GetCurrentAnimationLength()}));'
                  f'end end end end);ThePlayer:DoTaskInTime({duration+1},function() task:Cancel() end)')
    if species:
        qa.server("PCShots.Demonstrate()")
    elif key == "logger":
        qa.server("PCShots.player:DoTaskInTime(.5,PCShots.LoggerGo)")
    elif key == "pigman_fx":
        qa.server("PCShots.player:DoTaskInTime(.5,PCShots.PigmanFXGo)")
    elif key in JOBS:
        qa.server("PCShots.player:DoTaskInTime(.35, PCShots.Release)")
    elif key == "evolve":
        qa.server("PCShots.player:DoTaskInTime(1.7,PCShots.TriggerEvolution)")
    video = RAW / (key + ".pending.mp4")
    framing = "crop=960:540:160:130" if species else "scale=1024:640"
    if key in ("chop","combat","sleep","spa"):
        framing = "crop=832:520:224:140"
    if key == "logger":
        framing = "crop=1088:680:96:60"
    command = [encoder(), "-loglevel", "error", "-y", "-f", "x11grab", "-draw_mouse", "0",
               "-framerate", "40" if key == "pigman_fx" else "30", "-video_size", "1280x800", "-i", ":93.0",
               "-t", str(duration), "-an", "-vf", framing,
               "-c:v", "libx264", "-threads", "2", "-pix_fmt", "yuv420p", "-preset", "veryfast",
               "-crf", "20", "-movflags", "+faststart", str(video)]
    subprocess.run(command, env=qa.ENV, check=True, timeout=duration+20)
    qa.client('assert(TheFrontEnd:GetActiveScreen()==ThePlayer.HUD,"Unexpected overlay")')
    if key == "garden":
        qa.server("assert(PCShots.GardenAudit(8)==8)")
    elif key == "guard":
        qa.server("PCShots.DefenseFinish()")
    elif key == "logger":
        qa.server("PCShots.FieldReport();PCShots.evidence.route=PCShots.field.proof")
    qa.server(f'PCShots.Audit("motion_{key}")')
    lines = (qa.QA / "Master-output.log").read_text(errors="replace").splitlines()
    audit = next(json.loads(x.split("SHOT_SERVER_AUDIT ",1)[1]) for x in reversed(lines)
                 if "SHOT_SERVER_AUDIT " in x and f'"motion_{key}"' in x)
    proof = audit["evidence"]
    verify_live(key, proof)
    if key == "pigman_fx":
        client_log = (qa.QA / "client-output.log").read_text(errors="replace").splitlines()
        proof["client_signature"] = [json.loads(line.split("SHOT_MYTH_CLIENT ", 1)[1])
                                     for line in client_log if "SHOT_MYTH_CLIENT " in line]
        expected = {(phase, bank) for phase in ("day", "night")
                    for bank in ("pc_buddy_pigman", "pc_buddy_pigman_forest_foreman")}
        actual = {(row["phase"], row.get("build")) for row in proof["client_signature"]
                  if abs(row.get("length", 0)-.8) < .001}
        if not expected <= actual:
            raise RuntimeError("Both hand-drawn signatures must reach the day/night client renderer")
    checks = {"logger":"chop", "chop":"chop", "haul":"loaded", "fish":"fish_stored", "combat":"hits", "spa":"recovered",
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
    elif key != "pigman_fx" and not proof.get(checks[key]):
        raise RuntimeError(f"{key}: missing action evidence {proof}")
    poster = RAW / (key + ".pending.webp")
    subprocess.run([encoder(), "-loglevel","error","-y","-ss","9" if key=="garden" else "1","-i",str(video),
                    "-frames:v","1","-vf","scale=512:-2","-quality","78",str(poster)],check=True)
    digest = hashlib.sha256(video.read_bytes()).hexdigest()[:12]
    result = dict(id=key, title=title, duration=duration, species=species, evidence=proof, renderer=qa.renderer(),
                  fps=40 if key == "pigman_fx" else 30,
                  video=f"{key}-{digest}.mp4", poster=f"{key}-{digest}.webp")
    video.replace(RAW / result["video"])
    poster.replace(RAW / result["poster"])
    (RAW / (key+".json")).write_text(json.dumps(result,ensure_ascii=False))
    print(key, title, proof, flush=True)


@qa.exclusive
def main():
    scenes = {k:(title,dist,secs,f"PCShots.{name}()",[]) for k,(name,title,dist,secs) in LIVE.items()}
    title, dist, secs, _, ids = scenes["combat"]
    scenes["combat"] = title, dist, secs, "PCShots.ActionCombat(true)", ids
    for i,(names,title) in enumerate(LINEUPS,1):
        ids=names.split()
        listing=",".join(json.dumps(name) for name in ids)
        key=f"cast{i}"
        scenes[key]=(title,14,15,"PCShots.Lineup({"+listing+"},"+str(LENS.get(key,1))+")",ids)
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
            qa.client("ThePlayer:Hide();ThePlayer.HUD:Hide()")
            record(key,*scenes[key],origin)
    finally:
        qa.client("ThePlayer:Show();ThePlayer.HUD:Show()")


if __name__=="__main__":
    main()
