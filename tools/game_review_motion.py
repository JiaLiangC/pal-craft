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
import game_review_tour as tour

RAW = qa.RAW / "motion"
LIVE = {
    "pigman_fx": ("PigmanFX", "猪人和林场领班 · 原生施法姿势与昼夜特效样片", 14, 31),
    "logger": ("LoggerStage", "基础猪人 · 原生走跑、空手伐木与收货", 14, 11),
    "garden": ("ActionGarden", "蝴蝶环蜂箱混种", 14, 19),
    "guard": ("DefenseTest", "守卫截击与蝴蝶避险", 16, 8),
    "chop": ("ActionChop", "林场领班 · 空手伐木与采收原木", 14, 8),
    "haul": ("ActionHaul", "负重运送原木", 18, 8),
    "farm": ("ActionFarm", "农田照料", 16, 7),
    "gather": ("ActionGather", "矿区采集", 17, 5),
    "fish": ("ActionFish", "水獭垂钓与活鱼入仓", 15, 12),
    "combat": ("ActionCombat", "三犬实战 · 群猎扑击、炽焰连袭、寒流吐息", 16, 12),
    "sleep": ("ActionSleep", "营火夜宿", 16, 5),
    "spa": ("ActionSpa", "温泉休息", 14, 5),
    "evolve": ("ActionEvolve", "猪人进化 · 蓄光、换形与余辉", 14, 6),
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
LINEUP_SECONDS = 22
CLIPS = "idle walk run primary secondary work attack cast guard hit frozen sleep_pre sleep_loop sleep_pst death".split()
LENS = {"cast2":1.13,"cast3":2.02,"cast4":1.22,"cast5":1.16,
        "cast6":1.17,"cast7":.88,"cast8":1.43,"cast9":1.5}
JOBS = {"chop", "haul", "farm", "gather", "combat", "fish"}


def verify_live(key, proof):
    contacts = proof.get("contacts", {})
    if key == "cast1":
        routing=proof.get('beefalo',{})
        expected=dict(zip(CLIPS, ('idle_loop','walk_loop','run_loop','walk_loop','idle_loop','graze_loop',
            'atk','bellow','alert_idle','hit','frozen','sleep_pre','sleep_loop','sleep_pst','death')))
        if proof.get('roles', {}).get('beefalo') and proof['roles']['beefalo'] != ['haul']:
            raise ValueError(f'Unexpected native beefalo roles: {proof["roles"]["beefalo"]}')
        if set(routing)!=set(expected) or proof.get('beefalo_facings')!=[0,90,180,270]:
            raise ValueError(f'Beefalo: incomplete native playback/facing evidence: {proof}')
        for action,clip in expected.items():
            row=routing[action]
            if (row['clip'] != clip or row['bank'] != 'beefalo' or row['length'] <= 0
                    or row.get('facings') != 6 or row.get('build') != 'beefalo_build'
                    or row.get('skin') != 'pc_leaf'):
                raise ValueError(f'Beefalo: incorrect native routing: {action}: {row}')
        recovery = proof.get('beefalo_recovery', {})
        if (not recovery.get('idle') or recovery.get('skin') != 'pc_leaf'
                or recovery.get('build') != 'beefalo_build'
                or recovery.get('bank') != 'beefalo' or recovery.get('facings') != 6
                or abs(recovery.get('elapsed', -1) - routing['cast']['length']) > 1/30 + .001):
            raise ValueError(f'Beefalo did not recover on the bellow clock: {recovery}')
    if key in ('cast1','cast2'):
        species = ['hound'] if key=='cast1' else ['firehound','icehound','frostfirehound']
        expected=dict(zip(CLIPS, ('idle','run_loop','run_loop','eat_loop','idle','eat_loop',
            'atk','howl','taunt','hit','frozen','sleep_pre','sleep_loop','sleep_pst','death')))
        for id in species:
            roles = proof.get('roles', {}).get(id, ['pick'])
            if not roles or any(role not in ('pick', 'tend', 'haul', 'work') for role in roles):
                raise ValueError(f'{id}: unexpected native role(s): {roles}')
            expected['secondary'] = 'eat_loop' if len(roles) > 1 else 'idle'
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
        from publish_game_review import validate_chop
        strikes = proof.get("strikes", [])
        if (len(strikes) < 2 or any(i != 13 for i in strikes)
                or contacts.get("chop") != len(strikes) or not proof.get("timber") or not proof.get("chop")):
            raise ValueError(f"Chop: expected real damage and collected timber: {proof}")
        validate_chop(proof, foreman=key == "chop")
    if key == "logger":
        path = proof["route"]
        if (not path.get("done") or path.get("rehearsal") or proof.get("desync")
                or path["walk"]<4 or path["run"]<3 or path["advance"]<7
                or not path["felled"] or path["logs"]<1 or path["strikes"]!=proof["strikes"]
                or path.get("responses")!=len(path["strikes"])-1 or path.get("restores")!=path["responses"]):
            raise ValueError(f"Logger: missing actual travel or harvesting: {proof}")
    if key == "haul" and not (proof.get("loaded") == 12 and proof.get("layer") == "slot_cargo"
                               and proof.get("native_cargo") == "pc_full"
                               and proof.get("empty_saddle") == "pc_empty"
                               and proof.get("skin") == "pc_gilt"
                               and proof.get("unloaded") and proof.get("empty")):
        raise ValueError(f"Haul: incomplete cargo round trip: {proof}")
    if key == "combat" and not (proof.get("hits") and (contacts.get("cast") or contacts.get("jump")) and
                                {"pack_pounce","flame_combo","cold_breath"} <= proof.get("skills",{}).keys()):
        raise ValueError(f"Combat: no actual skill impact: {proof}")
    if key == "pigman_fx" and not (proof.get("phases", {}).get("day") and proof.get("phases", {}).get("night")
            and all(proof.get("playback", {}).get(skin) == "cast"
                    and abs(proof.get("phase_builds", {}).get(phase+":"+skin, 0)-1.6) < .001
                    for phase in ("day", "night") for skin in ("pc_pigman_skin", "pc_pigman_forest_foreman_skin"))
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


def wait_for_cast(*, cubs=False):
    # A server-side spawn does not imply that the previous scene has left
    # the renderer. Compare the replicated species multiset before recording.
    qa.server('local ids={};for _,p in ipairs(PCShots.pets) do ids[#ids+1]=p.pal_species.id end;'
              'table.sort(ids);print("SHOT_REEL",table.concat(ids,","))')
    lines = (qa.QA / 'Master-output.log').read_text(errors='replace').splitlines()
    expected = next(line.split('SHOT_REEL\t')[1].strip() for line in reversed(lines) if ']: SHOT_REEL\t' in line)
    assert re.fullmatch('[a-z_,]+',expected)
    # The two halves of a tour feature exactly the same three species.
    # Do not accept the previous lineup while its replacements replicate.
    condition = ' and p._pal_stage:value()=="cub"' if cubs else ''
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        qa.client('local ids={};for _,p in pairs(Ents) do if p.pal_species and p:HasTag("pal_companion")' + condition + ' then '
                  'ids[#ids+1]=p.pal_species.id end end;table.sort(ids);print("SHOT_FRAME",table.concat(ids,","))')
        lines = (qa.QA / 'client-output.log').read_text(errors='replace').splitlines()
        actual = next(line.split('SHOT_FRAME\t')[1].strip() for line in reversed(lines) if ']: SHOT_FRAME\t' in line)
        if actual == expected:
            return
    raise RuntimeError(f'Cast did not reach the client: {expected} vs {actual}')


def verify_basic(key, proof):
    members = LINEUPS[int(key[4:])-1][0].split()
    if proof.get("clips") != CLIPS or "butterfly" in members and not proof.get("butterfly_no_attack"):
        raise RuntimeError(f"{key}: incomplete playback {proof}")
    verify_live(key, proof)
    tour.verify_rigs(proof, members, CLIPS)


def finish_record(key, title, duration, species, video, proof, *, chapters=None):
    poster = video.with_suffix(".webp")
    poster_time = {"garden":"9", "evolve":"2.65", "pigman_fx":"3.45", "logger":"6"}.get(key,"1.5" if chapters else "1")
    subprocess.run([encoder(), "-loglevel","error","-y","-ss",poster_time,"-i",str(video),
                    "-frames:v","1","-vf","scale=512:-2","-quality","78",str(poster)],check=True)
    digest = hashlib.sha256(video.read_bytes()).hexdigest()[:12]
    result = dict(id=key, title=title, duration=duration, species=species, evidence=proof, renderer=qa.renderer(),
                  fps=40 if key == "pigman_fx" else tour.FPS,
                  video=f"{key}-{digest}.mp4", poster=f"{key}-{digest}.webp")
    if chapters:
        result['chapters'] = chapters
    video.replace(RAW / result["video"])
    poster.replace(RAW / result["poster"])
    tour.save_json(RAW / (key+".json"), result)
    if chapters:
        tour.save_json(video.parent / "record.json", result)
    print(key, title, result['video'], f"{duration:g}s", flush=True)
    return result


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
    if species:
        folder = RAW / 'tour-sources' / key / str(time.time_ns())
        video = folder / 'joined.mp4'
        total, chapters, proof = tour.capture(encoder(), key, species, LENS.get(key, 1), duration,
                                              folder, video, wait_for_cast, verify_basic)
        return finish_record(key, title, total, species, video, proof, chapters=chapters)
    if key == "pigman_fx":
        qa.client('local seen={};local task;task=ThePlayer:DoPeriodicTask(.1,function() '
                  'local phase=TheWorld.state.phase;'
                  'for _,p in pairs(Ents) do if p.pal_species and p.pal_species.id=="pigman" '
                  'and p.AnimState:IsCurrentAnimation("idle_angry") then '
                  'local build=p.AnimState:GetBuild();local key=phase..":"..p.GUID;'
                  'if not seen[key] then seen[key]=true;'
                  'print("SHOT_MYTH_CLIENT "..json.encode({phase=phase,build=build,actor=p.GUID,clip="idle_angry",'
                  'frame=p.AnimState:GetCurrentAnimationFrame(),length=p.AnimState:GetCurrentAnimationLength()}));'
                  f'end end end end);ThePlayer:DoTaskInTime({duration+1},function() task:Cancel() end)')
    if key == "logger":
        qa.server("PCShots.player:DoTaskInTime(.5,PCShots.LoggerGo)")
    elif key == "pigman_fx":
        qa.server("PCShots.player:DoTaskInTime(.5,PCShots.PigmanFXGo)")
    elif key in JOBS:
        qa.server("PCShots.player:DoTaskInTime(.35, PCShots.Release)")
    elif key == "evolve":
        qa.server("PCShots.player:DoTaskInTime(1.1,PCShots.TriggerEvolution)")
    video = RAW / (key + ".pending.mp4")
    framing = "scale=1024:640"
    if key in ("chop","sleep","spa") or key == "combat" and "ShowcaseCombat" in scene:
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
    audit = tour.read_reply(f'PCShots.Audit("motion_{key}")', 'SHOT_SERVER_AUDIT ')
    if audit.get('name') != "motion_" + key:
        raise RuntimeError(f"{key}: unexpected scene audit {audit.get('name')}")
    proof = audit["evidence"]
    verify_live(key, proof)
    if key == "pigman_fx":
        client_log = (qa.QA / "client-output.log").read_text(errors="replace").splitlines()
        proof["client_signature"] = [json.loads(line.split("SHOT_MYTH_CLIENT ", 1)[1])
                                     for line in client_log if "SHOT_MYTH_CLIENT " in line]
        participants = [{row["actor"] for row in proof["client_signature"] if row["phase"] == phase
                         and row.get("build") == "pig_build" and abs(row.get("length", 0)-1.6) < .001}
                        for phase in ("day", "night")]
        if len(participants[0]) != 2 or participants[0] != participants[1]:
            raise RuntimeError("Both native poses must reach the day/night client renderer")
    checks = {"logger":"chop", "chop":"chop", "haul":"loaded", "fish":"fish_stored", "combat":"hits", "spa":"recovered",
              "sleep":"fed", "gather":"mine", "farm":"plant", "evolve":"evolved"}
    if key == "garden":
        if proof.get("garden_plants") != 8 or proof.get("garden_seeds") != 8 or proof.get("garden_petals") != 8:
            raise RuntimeError("Garden: incorrect material audit")
    elif key == "guard":
        if proof.get("defense_silk") != 1 or proof.get("defense_engaged") != 2 or not proof.get("defense_restored"):
            raise RuntimeError("Guard duty or silk charge was not restored correctly")
    elif key != "pigman_fx" and not proof.get(checks[key]):
        raise RuntimeError(f"{key}: missing action evidence {proof}")
    return finish_record(key, title, duration, species, video, proof)


@qa.exclusive
def main():
    scenes = {k:(title,dist,secs,f"PCShots.{name}()",[]) for k,(name,title,dist,secs) in LIVE.items()}
    title, dist, secs, _, ids = scenes["combat"]
    scenes["combat"] = title, dist, secs, "PCShots.ActionCombat(true,true)", ids
    for i,(names,title) in enumerate(LINEUPS,1):
        ids=names.split()
        listing=",".join(json.dumps(name) for name in ids)
        key=f"cast{i}"
        scenes[key]=(title,14,LINEUP_SECONDS,"PCShots.Lineup({"+listing+"},"+str(LENS.get(key,1))+")",ids)
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scenes",nargs="*")
    args=parser.parse_args()
    if set(args.scenes)-scenes.keys():
        parser.error("choose from "+", ".join(scenes))
    RAW.mkdir(exist_ok=True)
    qa.audio()
    subprocess.run(['xdotool','mousemove','16','24'],env=qa.ENV,check=True)
    qa.server(f'dofile("{qa.REPO}/tools/game_review_motion.lua")')
    qa.server(f'dofile("{qa.REPO}/tools/game_review_tour.lua")')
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
