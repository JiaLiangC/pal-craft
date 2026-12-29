"""Re-capture curated live DST media with continuous silence and final cleanup."""
from __future__ import annotations

import json
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import signal
import subprocess
import threading
import time

from PIL import Image

import game_review_qa as qa
import game_review_motion as motion
from game_review_tour import save_json
from ui_studio import console, wait_log

OUT = Path('/tmp/palcraft-live-refresh')
MEDIA = OUT / 'motion'
REPORT = OUT / 'evidence.json'
CASTS = tuple(f'cast{i}' for i in range(1, len(motion.LINEUPS) + 1))
DAILY = ('garden', 'guard', 'farm', 'gather', 'fish', 'haul', 'sleep', 'spa', 'evolve')
PILOT_DAILY = ('evolve', 'sleep', 'spa', 'guard', 'haul', 'garden')


def shot(name):
    path = OUT / (name + '.png')
    subprocess.run(['scrot', '-o', str(path)], env=qa.ENV, check=True)
    with Image.open(path) as image:
        image.save(MEDIA / (name + '.webp'), 'WEBP', lossless=True, method=6)
    shutil.copyfile(path, motion.RAW / path.name)
    if name in ('wave12-camp-day', 'wave12-camp-night'):
        shutil.copyfile(MEDIA / (name + '.webp'), Path('/tmp') / (name.replace('wave12-', 'wave18d-') + '.webp'))
    elif name.startswith(('wave18d-ui-','wave19-ui-')):
        shutil.copyfile(MEDIA / (name + '.webp'), Path('/tmp') / (name + '.webp'))


def hud_client_code(label):
    return ('local h=assert(ThePlayer.HUD.controls.pc_party_hud);local pets={};'
              'for i,p in ipairs(h.pets) do local slots={};for s=1,3 do '
              'local id,ready,ratio,serial=require("palcraft/combat_replication").ReadSlot(p,s);'
              'slots[s]={id=id,ready=ready,ratio=ratio,serial=serial} end;'
              'local r=h.rows[i];pets[i]={species=p.pal_species.id,slots=slots,hp=r.hp,trail=r.trail,'
              'status=r.status_mask} end;print("SHOWCASE_CLIENT "..json.encode({label="'+label+'",pets=pets}))')


def hud_audit(label):
    qa.server(f'PCShots.CooldownAudit("{label}")')
    qa.client(hud_client_code(label))


def bootstrap():
    wait_log('Master', 'Begin Session:', 140)
    wait_log('client', 'ModIndex: Load sequence finished', 65)
    time.sleep(10)
    client_log = qa.QA / 'client-output.log'
    for attempt in range(3):
        offset = client_log.stat().st_size
        qa.client('c_connect("127.0.0.1",11018)')
        # Do not type console input across the transition into offline mode.
        # Each reconnect can produce a fresh local mod confirmation dialog.
        for _ in range(7):
            time.sleep(3)
            if 'Client authenticated:' in (qa.QA/'Master-output.log').read_text(errors='replace'):
                break
            with client_log.open('rb') as log:
                log.seek(offset)
                recent = log.read()
            if b'Got join server cancel from lua' in recent:
                break
            if b'Joining server from ping response' in recent and b'Got join server response from lua' not in recent:
                console('for _,s in ipairs(TheFrontEnd.screenstack) do if s.dialog and s.dialog.actions then '
                        'for _,b in ipairs(s.dialog.actions.items) do if b.text and b.text:GetString()=="Continue" '
                        'then b.onclick() return end end end end')
        if 'Client authenticated:' in (qa.QA/'Master-output.log').read_text(errors='replace'):
            break
        print(f"Local join not yet confirmed (attempt {attempt+1})",flush=True)
    wait_log('Master', '[Join Announcement]', 65)
    time.sleep(10)
    for attempt in range(5):
        console('for _,s in ipairs(TheFrontEnd.screenstack) do if s.name=="LobbyScreen" then '
                's.cb("wilson","wilson_none","","","","");return end end')
        try:
            wait_log('Master', 'Spawning player at:', 6)
            break
        except RuntimeError:
            if attempt == 4:
                raise
    wait_log('client', 'Deserializing tile data')
    time.sleep(6)
    qa.server(f'dofile("{qa.REPO}/tools/game_review_scenes.lua")')
    console(f'dofile("{qa.REPO}/tools/game_review_client.lua");PCShotsClient.Poll()')
    wait_log('client', 'SHOT_POLL_READY')
    qa.release_bootstrap_keys()
    qa.server(f'dofile("{qa.REPO}/tools/game_review_motion.lua");dofile("{qa.REPO}/tools/game_review_showcase.lua")')
    qa.server(f'dofile("{qa.REPO}/tools/game_review_tour.lua")')
    qa.server(f'dofile("{qa.REPO}/tools/game_review_garden.lua");dofile("{qa.REPO}/tools/game_review_defense.lua")')


def growth_reel():
    """Record real management controls and the server's resulting snapshot."""
    qa.client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')
    qa.server('PCShots.GrowthDesk()')
    time.sleep(1.2)
    # Record the clue before the all-species lineup populates this save.
    qa.client('PCShotsClient.Page("encyclopedia"); local s=TheFrontEnd:GetActiveScreen(); '
              'for _,id in ipairs(require("palcraft/strings").SpeciesOrder) do '
              'if not s.snapshot.encyclopedia[id] then s.dex_selected=id; s:Render(); break end end')
    time.sleep(.55)
    shot('collection-clue')
    qa.client('PCShotsClient.ProfileDesk("pigman",2,"evolution")')
    time.sleep(.65)
    shot('growth-branches')
    clip = MEDIA/'growth_ui.pending.mp4'
    seconds = 15
    recorder = subprocess.Popen([motion.encoder(),'-loglevel','error','-y','-f','x11grab','-draw_mouse','0',
        '-framerate','30','-video_size','1280x800','-i',':93.0','-t',str(seconds),'-an','-c:v','libx264',
        '-threads','2','-pix_fmt','yuv420p','-preset','veryfast','-crf','18','-movflags','+faststart',str(clip)],env=qa.ENV)
    try:
        time.sleep(2)
        qa.client('PCShotsClient.PressProfile("确认变身")')
        time.sleep(3.6)
        qa.client('local p=TheFrontEnd:GetActiveScreen().controls.profile;'
                  'assert(p.pal.stage=="evolved" and p.pal.form=="forest_foreman","No growth receipt")')
        shot('growth-learned')
        qa.client('PCShotsClient.ProfileDesk("pigman",1,"skills",3)')
        time.sleep(2.4)
        qa.client('PCShotsClient.ProfileDesk("icehound",1,"skills","cold_breath")')
        time.sleep(.7)
        qa.client('PCShotsClient.PressProfile("演示当前招式")')
        time.sleep(.93)
        shot('skill-rehearsal')
        if recorder.wait(timeout=seconds+4) != 0:
            raise RuntimeError("Could not record the profile reel")
    finally:
        if recorder.poll() is None:
            recorder.terminate()
            recorder.wait(timeout=10)
    digest = hashlib.sha256(clip.read_bytes()).hexdigest()[:12]
    video = clip.with_name(f'growth_ui-{digest}.mp4')
    clip.replace(video)
    shutil.copyfile(video, motion.RAW / video.name)
    qa.client('PCShotsClient.Close()')
    subprocess.run(['xdotool','mousemove','715','383'],env=qa.ENV,check=True)
    time.sleep(.25)
    qa.client('ThePlayer.HUD.controls.pc_combat_wheel:Begin()')
    try:
        time.sleep(.4)
        subprocess.run(['xdotool','mousemove','624','383'],env=qa.ENV,check=True)
        time.sleep(.55)
        shot('combat-wheel')
    finally:
        qa.client('ThePlayer.HUD.controls.pc_combat_wheel:Cancel()')
        subprocess.run(['xdotool','mousemove','16','24'],env=qa.ENV,check=True)
    row = dict(id='growth_ui', video=video.name, poster='growth-branches.webp', duration=seconds,
               title='进化与学招 · 查看分支、确认换形、演示技能', tag='伙伴详情 · 实机操作', fps=30,
               renderer=qa.renderer())
    save_json(motion.RAW / 'growth_ui.json', row)
    return row


def stage_origin():
    origins = re.findall(r'SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)',
                         (qa.QA/'Master-output.log').read_text(errors='replace'))
    return tuple(map(float, origins[-1]))


def real_combat(origin):
    _, title, distance, duration = motion.LIVE['combat']
    qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
    motion.record('combat',title,distance,duration,'PCShots.ActionCombat(true,true)',[],origin)


def stage_record(entry):
    for field in ('video', 'poster'):
        shutil.copyfile(motion.RAW / entry[field], MEDIA / entry[field])


def capture_cast(key, origin):
    names, title = motion.LINEUPS[CASTS.index(key)]
    qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
    species = names.split()
    listing = ','.join(json.dumps(sid) for sid in species)
    scene = 'PCShots.Lineup({' + listing + '},' + str(motion.LENS.get(key, 1)) + ')'
    entry = motion.record(key, title, 14, motion.LINEUP_SECONDS, scene, species, origin)
    stage_record(entry)
    return entry


def capture(groups=CASTS, resume=None):
    origin = stage_origin()
    daily = PILOT_DAILY if groups != CASTS else DAILY
    if resume:
        # Reuse only finished non-tour reels. Interrupted tour parts are
        # never concatenated with new sessions or marked as full reels.
        raw, = (resume/'captures').iterdir()
        profile = json.loads((raw/'growth_ui.json').read_text())
        shutil.copyfile(raw/profile['video'], MEDIA/profile['video'])
        if not (MEDIA/profile['poster']).is_file():
            raise FileNotFoundError(profile['poster'])
        for key in ('logger','chop','combat','pigman_fx'):
            row = json.loads((raw/(key+'.json')).read_text())
            motion.verify_live(key, row['evidence'])
        capture_daily(origin, daily)
        return capture_groups(origin,groups,profile,raw,daily)
    profile = growth_reel()
    qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
    qa.server('PCShots.ShowcaseCamp()')
    qa.client(f'PCShotsClient.Close();PCShotsClient.Camera(18,{origin[0]},{origin[1]})')
    time.sleep(3)
    shot('wave12-camp-day')
    qa.server('PCShots.tasks[#PCShots.tasks+1]=PCShots.player:DoTaskInTime(6.5,function() PCShots.Climate("night") end)')
    movie = MEDIA/'wave12-camp-live.mp4'
    record = subprocess.Popen([motion.encoder(),'-loglevel','error','-y','-f','x11grab','-draw_mouse','0',
        '-framerate','30','-video_size','1280x800','-i',':93.0','-t','14','-an','-c:v','libx264',
        '-threads','2','-pix_fmt','yuv420p','-preset','veryfast','-crf','20','-movflags','+faststart',str(movie)],env=qa.ENV)
    try:
        time.sleep(10)
        shot('wave12-camp-night')
        assert record.wait(timeout=20) == 0
    finally:
        if record.poll() is None:
            record.terminate()
            record.wait(timeout=10)
    shutil.copyfile(movie, motion.RAW / movie.name)
    qa.server('assert(PCShots.furnace.components.pal_furnace:HasOutput(),"Missing smelted stone")')
    print('Camp day/night captured',flush=True)
    for key in ('combat','logger','chop'):
        qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
        name,title,distance,duration=motion.LIVE[key]
        scene='PCShots.'+name+'('+('true' if key=='combat' else '')+')'
        if key=='combat': scene+=';PCShots.ShowcaseCombat()'
        motion.record(key,title,distance,14 if key=='combat' else duration,scene,[],origin)
    latest=json.loads((motion.RAW/'combat.json').read_text())
    save_json(motion.RAW / 'wave12-combat-live.json', latest)
    shutil.copyfile(motion.RAW/latest['video'],MEDIA/'wave12-combat-live.mp4')
    real_combat(origin)
    qa.client('ThePlayer:Show();ThePlayer.HUD:Show()')
    qa.server('PCShots.ActionCombat(true);PCShots.ShowcaseCombat();PCShots.Park()')
    time.sleep(1)
    hud_audit('early')
    time.sleep(1.4)
    hud_audit('later')
    # A real health delta feeds the ordinary dirty path. Capture its live tail.
    offset=(qa.QA/'client-output.log').stat().st_size
    qa.client('local task;task=ThePlayer:DoPeriodicTask(FRAMES,function() '
              'local h=ThePlayer.HUD.controls.pc_party_hud;for _,r in ipairs(h.rows) do '
              'if r.hp and r.trail>r.hp+1 and (r.status_mask or 0)>0 then '+hud_client_code('damage_frame')+';task:Cancel();return end end end);'
              'ThePlayer:DoTaskInTime(4,function() task:Cancel() end)')
    qa.server('PCShots.player:DoTaskInTime(.4,PCShots.DamageHUD)')
    deadline=time.monotonic()+4
    while time.monotonic()<deadline:
        with (qa.QA/'client-output.log').open('rb') as log:
            log.seek(offset)
            if b'damage_frame' in log.read(): break
        time.sleep(.01)
    else:
        raise RuntimeError('No native delayed damage bar/status frame')
    shot('wave12-hud-cooldowns')
    shot('wave7d-ui-hud')
    hud_audit('damage')
    qa.client('ThePlayer:Hide();ThePlayer.HUD:Hide()')
    name,title,distance,duration=motion.LIVE['pigman_fx']
    motion.record('pigman_fx',title,distance,duration,'PCShots.'+name+'()',[],origin)
    capture_daily(origin, daily)
    return capture_groups(origin,groups,profile,motion.RAW,daily)


def capture_daily(origin, daily):
    for key in daily:
        qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
        name,title,distance,duration=motion.LIVE[key]
        motion.record(key,title,distance,8 if key=='spa' else 6.5 if key=='evolve' else duration,'PCShots.'+name+'()',[],origin)


def capture_groups(origin,groups,profile,source,daily):
    tour = dict(started_at=time.time(), reels={})
    for key in groups:
        entry = capture_cast(key, origin)
        tour['reels'][key] = entry['video']
        save_json(motion.RAW / 'tour-progress.json', tour)
    tour['finished_at'] = time.time()
    save_json(motion.RAW / 'tour-progress.json', tour)
    capture_profiles()
    keys=('logger','chop','combat','pigman_fx', *daily, *groups)
    records=json.loads((MEDIA/'index.json').read_text())
    replacements={key:json.loads(((motion.RAW if key in groups or key in daily else source)/(key+'.json')).read_text()) for key in keys}
    for key, entry in replacements.items():
        if key not in CASTS:
            folder = motion.RAW if key in daily else source
            for field in ('video','poster'):
                shutil.copyfile(folder/entry[field],MEDIA/entry[field])
    records=[record for record in records if record['id'] not in replacements and record['id'] != profile['id']]
    records.extend(replacements.values())
    records.append(profile)
    save_json(MEDIA/'index.json', records)
    return tour


def capture_planning():
    """Exercise D01/D02 via native controls in the disposable world."""
    qa.client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')
    qa.server('local q=PCShots;q.Clear();q.base=q.Spawn("pc_dark_terminal",0,0,true);'
              'local b=q.base.components.pal_base_terminal;b.level=5;b:Sync();'
              'local box=q.Box(2,2,"all","出征补给仓");q.Fill(box,"meatballs",3);'
              'q.Fill(box,"pc_pal_ration",4);q.Fill(box,"healingsalve",1);'
              'q.Fill(box,"wall_wood_item",2);q.supplies=box;'
              'local pig=q.Pet("pigman",5,false,-1,2,nil,true);'
              'local bull=q.Pet("beefalo",12,false,1,1);assert(bull.components.pal_worker:SetFollowOnly(true));'
              'b:Scan();q.Open()')
    time.sleep(1.4)
    screen = 'local s=TheFrontEnd:GetActiveScreen();assert(s.name=="PalCraftManagement");'
    qa.client(screen+'for _,p in ipairs(s.snapshot.pals) do if p.species_id=="pigman" then '
              's:Navigate("jobs",p);return end end;error("missing worker")')
    time.sleep(.7)
    shot('jobs-priority')
    qa.client(screen+'s:Navigate("warehouse");s.controls.bproduction.pc_action()')
    time.sleep(1.2)
    qa.client(screen+'assert(s.production_report and s.page=="production",s.notice)')
    shot('production-gap')
    qa.client(screen+'s.controls.borders.pc_action();s.controls.borderAdjust3.pc_action();'
              's.controls.borderSet.pc_action();s.controls.bconfirmYes.pc_action()')
    time.sleep(1.2)
    qa.client(screen+'assert(s.production_report.ledger.orders[1].target==11,s.notice)')
    shot('production-orders')
    qa.client(screen+'s:Back();s:Back();s.controls.bexpedition.pc_action()')
    time.sleep(1)
    qa.client(screen+'s.controls.btripMode2.pc_action()')
    time.sleep(1)
    qa.client(screen+'s.controls.btripCount2.pc_action()')
    time.sleep(1)
    qa.client(screen+'assert(s.trip_quote and s.trip_quote.kind=="hunt" and s.trip_quote.trips==2,s.notice)')
    shot('expedition-preview')
    qa.client(screen+'s.controls.btrippack.pc_action();s.controls.bconfirmYes.pc_action()')
    time.sleep(1.1)
    qa.client(screen+'s.controls.btripRefresh.pc_action()')
    time.sleep(1.1)
    qa.client(screen+'assert(s.trip_quote and s.trip_quote.unpack>0,s.notice)')
    shot('expedition-loaded')
    qa.client(screen+'s.controls.btripunpack.pc_action();s.controls.bconfirmYes.pc_action()')
    time.sleep(1)
    qa.server('local q=PCShots;local stock=q.supplies.components.container;local count=require("palcraft/items").Count;'
              'assert(count(stock,"meatballs")==3 and count(stock,"pc_pal_ration")==4 and count(stock,"healingsalve")==1);'
              'local item=q.Fill(q.player,"wall_wood_item",1);local p=Vector3(q.x+4.5,0,q.z+.5);'
              'item.components.deployable:Deploy(p,q.player);'
              'local wall=assert(TheSim:FindEntities(p.x,0,p.z,.2,{"wall"})[1],"wall deployment");'
              'assert(wall.components.pal_wall_care,"unowned wall");q.repairwall=wall;'
              'wall.components.health:DoDelta(-25,nil,"qa_wall_damage");q.wounded=wall.components.health.currenthealth')
    qa.client(screen+'s:Back();s.controls.bwallCare.pc_action()')
    time.sleep(1.1)
    qa.client(screen+'assert(s.wall_quote and s.wall_quote.token,s.wall_quote and s.wall_quote.summary or s.notice)')
    shot('wall-care')
    qa.client(screen+'s.controls.bwallCommit.pc_action();s.controls.bconfirmYes.pc_action()')
    time.sleep(1.1)
    qa.server('local q=PCShots;assert(q.repairwall.components.health.currenthealth>q.wounded);'
              'assert(require("palcraft/items").Count(q.supplies.components.container,"wall_wood_item")==1)')
    qa.client('PCShotsClient.Close()')
    return {key:hashlib.sha256((MEDIA/(key+'.webp')).read_bytes()).hexdigest()
            for key in ('jobs-priority','production-gap','production-orders','expedition-preview','expedition-loaded','wall-care')}


def capture_profiles(only=None):
    for species,level,name,skin in (
            ('beefalo',1,'wave19-ui-beefalo-base','pc_leaf'),
            ('beefalo',12,'wave19-ui-beefalo-caravan','pc_gilt'),
            ('beefalo',12,'wave19-ui-beefalo-guard','pc_iron'),
            ('hound',1,'wave19-ui-hound','pc_hound_skin'),
            ('rabbit',1,'wave18d-ui-rabbit',None)):
        if only and species != only:
            continue
        branch = '{branch=2}' if skin == 'pc_iron' else 'nil'
        qa.server('PCShots.Clear();PCShots.base=PCShots.Spawn("pc_dark_terminal",0,0,true);'
                  f'PCShots.Pet("{species}",{level},false,0,0,nil,true,{branch});'
                  'PCShots.base.components.pal_base_terminal:Scan();PCShots.Open()')
        deadline=time.monotonic()+10
        while True:
            try:
                qa.client('local s=TheFrontEnd:GetActiveScreen();assert(s.name=="PalCraftManagement",s.name);'
                          'local found;for _,p in ipairs(s.snapshot.pals) do if p.species_id=="'+species+'" then '
                          's.selected_pal=p.id;found=true;break end end;assert(found,"Missing profile");s:Navigate("pals");'
                          'assert(s.controls.profile.pal.species_id=="'+species+'");'
                          'local p=s.controls.profile;assert(p.live_preview and p.live_preview.anim,"Missing live UIAnim")')
                if skin:
                    bank='hound' if species=='hound' else 'beefalo'
                    qa.client('local p=TheFrontEnd:GetActiveScreen().controls.profile.live_preview;'
                              f'assert(p.skin_override=="{skin}",tostring(p.skin_override));assert(p.bank=="{bank}");'
                              'if p.bank=="beefalo" then assert(p.anim:GetBuild()=="beefalo_build") end')
                break
            except AssertionError:
                if time.monotonic()>=deadline: raise
                time.sleep(.3)
        time.sleep(1)
        shot(name)
    qa.client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')
    qa.server('PCShots.Camp();PCShots.Enrich();PCShots.Incubate();PCShots.Open()')
    time.sleep(1)
    qa.client('PCShotsClient.FrameCamp();PCShotsClient.Page("base")')
    time.sleep(.7)
    shot('wave7d-ui-base')
    qa.client('PCShotsClient.Page("pals")')
    time.sleep(.7)
    shot('wave7d-ui-profile')
    qa.client('PCShotsClient.Page("encyclopedia")')
    time.sleep(.7)
    shot('wave12-ui-variants')
    qa.client('PCShotsClient.Page("jobs")')
    time.sleep(.55)
    shot('work-planning')
    qa.client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')


def main():
    global OUT, MEDIA, REPORT
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,default=OUT)
    parser.add_argument('--pilots-only',action='store_true',
                        help='Refresh the camp, actions and first three groups, retaining independent tour evidence')
    parser.add_argument('--resume-pilots',type=Path,help='Completed non-tour pilot recording directory')
    parser.add_argument('--include-planning',action='store_true',help='Also capture planning UI with a tour retake')
    retake = parser.add_mutually_exclusive_group()
    retake.add_argument('--retake-foreman',type=Path,metavar='MOTION_DIR',
                        help='Replace cast1, growth, real logging and day/night clips after a foreman-only change')
    retake.add_argument('--retake-planning',type=Path,metavar='MOTION_DIR',
                        help='Refresh D01/D02 controls without recapturing unrelated reels')
    retake.add_argument('--retake-featured',type=Path,metavar="MOTION_DIR",
                       help='In a separate copy, replace profile, world evolution and the three-skill reel')
    retake.add_argument('--retake-cast', nargs=2, metavar=('GROUP', 'MOTION_DIR'),
                       help='Replace one complete tour group, e.g. cast1, keeping separate capture evidence')
    retake.add_argument('--retake-beefalo', type=Path, metavar='MOTION_DIR',
                        help='Replace the first group, live hauling and affected profile/camp captures')
    retake.add_argument('--retake-butterfly', type=Path, metavar='MOTION_DIR',
                        help='Replace the seventh group and the live garden, farming and defense reels')
    args=parser.parse_args()
    group, previous = args.retake_cast or (None, args.retake_featured)
    if args.retake_planning:
        previous = args.retake_planning
    if args.retake_beefalo:
        group, previous = 'cast1', args.retake_beefalo
    if args.retake_foreman:
        group, previous = 'cast1', args.retake_foreman
    if args.retake_butterfly:
        group, previous = 'cast7', args.retake_butterfly
    if group is not None and group not in CASTS:
        parser.error(f'Expected a tour group from {CASTS}')
    if args.include_planning and not group:
        parser.error('--include-planning requires a tour group')
    OUT=args.output.resolve()
    MEDIA,REPORT=OUT/'motion',OUT/'evidence.json'
    subprocess.run([motion.encoder(),'-version'],check=True,capture_output=True)
    if qa.QA.exists() or qa.QA.is_symlink() or Path('/tmp/.X93-lock').exists():
        raise SystemExit('Another QA session/display exists; refusing to take ownership')
    source = Path(previous or '/srv/pal-craft-preview/game-review/motion').resolve()
    groups = CASTS[:3] if args.pilots_only else CASTS
    if args.resume_pilots:
        if not args.pilots_only:
            parser.error('--resume-pilots requires --pilots-only')
        from game_review_portal import clean_capture
        prior = json.loads((args.resume_pilots/'evidence.json').read_text())
        if not clean_capture(prior) or prior.get('ox_contract') != hashlib.sha256((qa.REPO/'anim/pc_ox_contract.zip').read_bytes()).hexdigest():
            parser.error('Missing clean previous session or mismatched ox outfit')
        for name in ('pc_swine_contract', 'pc_honey_contract', 'pc_canine_contract', 'pc_hound_leaders'):
            if prior.get('outfits',{}).get(name) != hashlib.sha256((qa.REPO/'anim'/(name+'.zip')).read_bytes()).hexdigest():
                parser.error('Outfit changed since previous recording: '+name)
    if args.pilots_only:
        if previous:
            parser.error('Use --pilots-only without other retake options')
        original = json.loads((source/'capture-evidence.json').read_text())
        if set(original['tour_capture']['reels']) != set(CASTS):
            parser.error('Need the original nine-group capture before refreshing pilots')
    if source == OUT or source in OUT.parents or OUT in source.parents:
        raise SystemExit('Capture to a new directory, not over the source')
    OUT.mkdir(parents=True,exist_ok=True)
    MEDIA.mkdir(exist_ok=True)
    if previous:
        proof = json.loads((source/'capture-evidence.json').read_text())
        if proof.get('capture_pending') or not proof.get('cooldown_verified'):
            raise SystemExit('Retake needs the original completed capture, not an unfinished run')
        if group and group not in proof.get('tour_capture', {}).get('reels', {}):
            raise SystemExit(f'No original session evidence for {group}')
        if args.retake_foreman:
            prior_cast = proof['tour_retakes']['cast1']
            if prior_cast.get('ox_contract') != hashlib.sha256((qa.REPO/'anim/pc_ox_contract.zip').read_bytes()).hexdigest():
                parser.error('Refresh Beefalo first: the old hauling footage no longer matches')
    # Every attempt keeps its own source media, plan, audit and final logs,
    # including successful groups from a run that fails before publication.
    motion.RAW = OUT / 'captures' / str(time.time_ns())
    motion.RAW.mkdir(parents=True)
    print('Raw capture and evidence:', motion.RAW, flush=True)
    # If this staging directory was used before, don't accidentally attest a
    # partial replacement with an older session's proof.
    proof_path = MEDIA / 'capture-evidence.json'
    if proof_path.is_file():
        proof_path.replace(motion.RAW / 'previous-evidence.json')
    save_json(proof_path, {'capture_pending': True})
    for path in source.iterdir():
        if path.is_file() and path.name != 'capture-evidence.json':
            shutil.copyfile(path,MEDIA/path.name)
    if args.resume_pilots:
        for path in (args.resume_pilots/'motion').iterdir():
            if path.is_file() and (path.name in ('wave12-camp-live.mp4','wave12-combat-live.mp4')
                                  or path.suffix == '.webp'):
                shutil.copyfile(path, MEDIA/path.name)
    evidence=dict(pause_override_used=False,audio=[],logs={})
    if args.retake_beefalo or not previous:
        # Only a session capturing both the actors and the profile can claim the new look.
        evidence['ox_contract'] = hashlib.sha256((qa.REPO/'anim/pc_ox_contract.zip').read_bytes()).hexdigest()
    if not previous:
        evidence['outfits'] = {name: hashlib.sha256((qa.REPO/'anim'/(name+'.zip')).read_bytes()).hexdigest()
                               for name in ('pc_swine_contract', 'pc_honey_contract', 'pc_canine_contract', 'pc_hound_leaders')}
    done=threading.Event()
    failures=[]

    def watch_audio():
        while not done.wait(.5):
            try:
                state=qa.QA/'pids.json'
                if not state.exists() or 'client' not in json.loads(state.read_text()): continue
                report=qa.audio(quiet=True)
                evidence['audio'].append(dict(timestamp=time.time(),**report))
            except Exception as exc:
                failures.append(repr(exc))
                if qa.QA.exists(): qa.stop()
                return

    def cancelled(signum, frame):
        # The client, Master and display run in separate process groups.
        # Unwind through the owned-session cleanup on terminal termination.
        raise SystemExit(128 + signum)

    monitor=threading.Thread(target=watch_audio,daemon=True)
    monitor.start()
    original_term = signal.signal(signal.SIGTERM, cancelled)
    try:
        qa.start()
        bootstrap()
        assert 'QA_NULL_AUDIO: FMOD device-free mixer active' in (qa.QA/'client-output.log').read_text(errors='replace')
        evidence['audio_backend']='FMOD_OUTPUTTYPE_NOSOUND'
        qa.audio()
        if group:
            origin = stage_origin()
            if args.retake_foreman:
                profile = growth_reel()
                qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
                capture_daily(origin, ('chop','evolve','pigman_fx'))
                evidence['swine_contract'] = hashlib.sha256((qa.REPO/'anim/pc_swine_contract.zip').read_bytes()).hexdigest()
                evidence['ox_contract'] = prior_cast['ox_contract']
            if args.retake_butterfly:
                capture_daily(origin, ('farm','guard','garden'))
            replacements = {group: capture_cast(group, origin)}
            if args.retake_foreman:
                replacements['growth_ui'] = profile
                for key in ('chop','evolve','pigman_fx'):
                    replacements[key] = json.loads((motion.RAW/(key+'.json')).read_text())
                    stage_record(replacements[key])
            if args.retake_butterfly:
                for key in ('farm','guard','garden'):
                    replacements[key] = json.loads((motion.RAW/(key+'.json')).read_text())
                    stage_record(replacements[key])
            if args.retake_beefalo:
                scene, title, distance, duration = motion.LIVE['haul']
                replacements['haul'] = motion.record('haul', title, distance, duration, 'PCShots.'+scene+'()', [], origin)
                stage_record(replacements['haul'])
                capture_profiles('beefalo')
                evidence['screens'] = {path.stem: hashlib.sha256((MEDIA/(path.stem+'.webp')).read_bytes()).hexdigest()
                                       for path in motion.RAW.glob('*.png')}
        elif args.retake_planning:
            evidence['screens'] = capture_planning()
            replacements = {}
        elif args.retake_featured:
            replacement = growth_reel()
            origin = stage_origin()
            qa.client('ThePlayer:Hide();ThePlayer.HUD:Hide()')
            motion.record('evolve',motion.LIVE['evolve'][1],14,6.5,'PCShots.ActionEvolve()',[],origin)
            real_combat(origin)
            replacements = {'growth_ui': replacement}
            for key in ('combat', 'evolve'):
                row = json.loads((motion.RAW/(key+'.json')).read_text())
                replacements[key] = row
                stage_record(row)
        if args.include_planning:
            evidence['planning_screens'] = capture_planning()
        if previous:
            index = MEDIA/'index.json'
            records = [row for row in json.loads(index.read_text()) if row['id'] not in replacements]
            records.extend(replacements.values())
            save_json(index, records)
            evidence['reels'] = {key: row['video'] for key,row in replacements.items()}
            if args.retake_foreman:
                evidence['foreman'] = {k:evidence['reels'].pop(k) for k in ('growth_ui','chop','evolve','pigman_fx')}
            if args.retake_beefalo:
                evidence['haul'] = evidence['reels'].pop('haul')
            if args.retake_butterfly:
                evidence['butterfly_scenes'] = {key:evidence['reels'].pop(key) for key in ('farm','guard','garden')}
        else:
            tour = capture(groups, args.resume_pilots)
        qa.audio()
        assert not failures,failures
    finally:
        signal.signal(signal.SIGTERM, original_term)
        done.set()
        monitor.join(timeout=10)
        try:
            if qa.QA.exists(): qa.stop()
        finally:
            residual=subprocess.run(['pgrep','-af',r'dontstarve|Xvfb'],capture_output=True,text=True)
            evidence['residual_processes']=residual.stdout.splitlines()
            evidence['audio_failures']=failures
            for name in ('Master','client'):
                log=(qa.RAW/(name+'-output.log')).read_text(errors='replace')
                shutil.copyfile(qa.RAW/(name+'-output.log'),OUT/(name+'-output.log'))
                shutil.copyfile(qa.RAW/(name+'-output.log'),motion.RAW/(name+'-output.log'))
                evidence['logs'][name]=dict(missing_anim=len(re.findall('Could not find anim|FROMNUM',log)),
                    lua_errors=len(re.findall(r'LUA ERROR|Lua Error|Error in.*\.lua',log)),
                    tracebacks=len(re.findall(r'stack traceback:',log)),
                    fmod_errors=len(re.findall(r'FMOD Error|QA_NULL_AUDIO_ERROR',log)))
                evidence[name+'_cooldowns']=[json.loads(line.split('SHOWCASE_'+('SERVER' if name=='Master' else 'CLIENT')+' ',1)[1])
                    for line in log.splitlines() if 'SHOWCASE_'+('SERVER' if name=='Master' else 'CLIENT')+' ' in line]
            save_json(motion.RAW / 'evidence.json', evidence)
            save_json(REPORT, evidence)
    assert evidence['audio'] and not evidence['audio_failures'],evidence
    assert not evidence['residual_processes'],evidence['residual_processes']
    assert all(not any(counts.values()) for counts in evidence['logs'].values()),evidence['logs']
    if previous:
        # Do not claim a HUD capture or reuse its measurements for this session.
        if group:
            if args.retake_foreman:
                proof['foreman_capture'] = dict(evidence)
                if 'haul' in prior_cast:
                    proof['haul_capture'] = prior_cast
            proof.setdefault('tour_retakes', {})[group] = evidence
            if args.include_planning:
                proof['planning_capture'] = dict(evidence, screens=evidence['planning_screens'])
        elif args.retake_planning:
            proof['planning_capture'] = evidence
        else:
            proof['featured_capture'] = evidence
        save_json(MEDIA/'capture-evidence.json', proof)
        print('Retake captured:',evidence['reels'],len(evidence['audio']),'audio samples',flush=True)
        return
    hud = prior if args.resume_pilots else evidence
    server={row['label']:row for row in hud['Master_cooldowns']}
    client={row['label']:row for row in hud['client_cooldowns']}
    for row in server.values():
        assert row['frontend_paused'] and not row['server_paused'] and not row['replication_paused'],row
    for species in ('hound','firehound','icehound'):
        later=next(p for p in client['later']['pets'] if p['species']==species)['slots'][0]
        damage=next(p for p in client['damage']['pets'] if p['species']==species)['slots'][0]
        authoritative=next(p for p in server['later']['pets'] if p['species']==species)['slots'][0]
        assert later['serial']==damage['serial']==authoritative['serial']==1
        assert 0<damage['ratio']<later['ratio']<=1 and not later['ready']
        assert later['id']==authoritative['id'] and abs(later['ratio']-authoritative['ratio'])<=.101
    assert any(p['trail']>p['hp']+1 and p['status'] for p in client['damage_frame']['pets'])
    hud['cooldown_verified']=True
    hud['damage_trail_verified']=True
    # Silence samples are scoped to this tour, while process cleanup and the
    # zero-error logs are session-wide evidence, not invented per-reel audits.
    samples = [s for s in evidence['audio'] if tour['started_at'] <= s['timestamp'] <= tour['finished_at']]
    if not samples or set(tour['reels']) != set(groups):
        raise RuntimeError('The completed tour lacks its own capture evidence')
    tour.update(audio=samples, **{key: evidence[key] for key in (
        'pause_override_used', 'audio_backend', 'audio_failures', 'residual_processes', 'logs')})
    if args.pilots_only:
        if args.resume_pilots:
            prior['profile_and_pilot_session'] = evidence
            evidence = prior
        evidence['tour_capture'] = original['tour_capture']
        retakes = evidence['tour_retakes'] = original.get('tour_retakes', {})
        for key,video in tour['reels'].items():
            retakes[key] = dict(tour, reels={key:video}, ox_contract=evidence['ox_contract'])
    else:
        evidence['tour_capture'] = tour
    save_json(motion.RAW / 'evidence.json', evidence)
    save_json(REPORT, evidence)
    save_json(MEDIA/'capture-evidence.json', evidence)
    print(json.dumps(dict(logs=evidence['logs'],audio_samples=len(evidence['audio']),residual=0)),flush=True)


if __name__=='__main__':
    main()
