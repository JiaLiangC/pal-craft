"""Re-capture curated live DST media with continuous silence and final cleanup."""
from __future__ import annotations

import json
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import threading
import time

from PIL import Image

import game_review_qa as qa
import game_review_motion as motion
from ui_studio import console, wait_log

OUT = Path('/tmp/palcraft-live-refresh')
MEDIA = OUT / 'motion'
REPORT = OUT / 'evidence.json'


def shot(name):
    path = OUT / (name + '.png')
    subprocess.run(['scrot', '-o', str(path)], env=qa.ENV, check=True)
    with Image.open(path) as image:
        image.save(MEDIA / (name + '.webp'), 'WEBP', lossless=True, method=6)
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
    qa.client('c_connect("127.0.0.1",11018)')
    for _ in range(8):
        if 'Client authenticated:' in (qa.QA/'Master-output.log').read_text(errors='replace'):
            break
        console('for _,s in ipairs(TheFrontEnd.screenstack) do if s.dialog and s.dialog.actions then '
                'for _,b in ipairs(s.dialog.actions.items) do if b.text and b.text:GetString()=="Continue" '
                'then b.onclick() return end end end end')
        time.sleep(2)
    try:
        wait_log('Master', '[Join Announcement]', 65)
    except RuntimeError:
        # A cold offline/mod-warning transition can cancel the first connect.
        # Retry after the accepted prompts, without typing through its loading UI.
        qa.client('c_connect("127.0.0.1",11018)')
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


def capture():
    origins = re.findall(r'SHOT_SCENES_READY\s+\S+\s+([-\d.]+)\s+([-\d.]+)',
                         (qa.QA/'Master-output.log').read_text(errors='replace'))
    origin = tuple(map(float, origins[-1]))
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
    print('Camp day/night captured',flush=True)
    for key in ('chop','combat'):
        qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
        name,title,distance,duration=motion.LIVE[key]
        scene='PCShots.'+name+'('+('true' if key=='combat' else '')+')'
        if key=='combat': scene+=';PCShots.ShowcaseCombat()'
        motion.record(key,title,distance,14 if key=='combat' else duration,scene,[],origin)
    latest=json.loads((motion.RAW/'combat.json').read_text())
    shutil.copyfile(motion.RAW/latest['video'],MEDIA/'wave12-combat-live.mp4')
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
    for key in ('cast1','cast2','cast3','haul','sleep','spa','evolve'):
        qa.client('PCShotsClient.Close();ThePlayer:Hide();ThePlayer.HUD:Hide()')
        if key.startswith('cast'):
            ids,title=motion.LINEUPS[int(key[4:])-1]
            species=ids.split()
            listing=','.join(json.dumps(name) for name in species)
            motion.record(key,title,14,15,'PCShots.Lineup({'+listing+'},'+str(motion.LENS.get(key,1))+')',species,origin)
        else:
            name,title,distance,duration=motion.LIVE[key]
            motion.record(key,title,distance,8 if key=='spa' else 6.5 if key=='evolve' else duration,'PCShots.'+name+'()',[],origin)
    for species,level,name,skin in (
            ('beefalo',1,'wave19-ui-beefalo-base','pc_beefalo_skin'),
            ('beefalo',12,'wave19-ui-beefalo-caravan','pc_beefalo_caravan_skin'),
            ('hound',1,'wave19-ui-hound','pc_hound_skin'),
            ('rabbit',1,'wave18d-ui-rabbit',None)):
        qa.server('PCShots.Clear();PCShots.base=PCShots.Spawn("pc_dark_terminal",0,0,true);'
                  f'PCShots.Pet("{species}",{level},false,0,0,nil,true);'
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
                              f'assert(p.skin_override=="{skin}",tostring(p.skin_override));assert(p.bank=="{bank}")')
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
    qa.client('PCShotsClient.Close();ThePlayer:Show();ThePlayer.HUD:Show()')
    keys=('chop','combat','pigman_fx','cast1','cast2','cast3','haul','sleep','spa','evolve')
    for key in keys:
        entry=json.loads((motion.RAW/(key+'.json')).read_text())
        for field in ('video','poster'):
            shutil.copyfile(motion.RAW/entry[field],MEDIA/entry[field])
    records=json.loads((MEDIA/'index.json').read_text())
    replacements={key:json.loads((motion.RAW/(key+'.json')).read_text()) for key in keys}
    records=[replacements.get(record['id'],record) for record in records]
    (MEDIA/'index.json').write_text(json.dumps(records,ensure_ascii=False,indent=2)+'\n')


def main():
    global OUT, MEDIA, REPORT
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,default=OUT)
    args=parser.parse_args()
    OUT=args.output.resolve()
    MEDIA,REPORT=OUT/'motion',OUT/'evidence.json'
    subprocess.run([motion.encoder(),'-version'],check=True,capture_output=True)
    if qa.QA.exists() or qa.QA.is_symlink() or Path('/tmp/.X93-lock').exists():
        raise SystemExit('Another QA session/display exists; refusing to take ownership')
    OUT.mkdir(parents=True,exist_ok=True)
    MEDIA.mkdir(exist_ok=True)
    motion.RAW.mkdir(exist_ok=True)
    for path in Path('/srv/pal-craft-preview/game-review/motion').iterdir():
        if path.is_file(): shutil.copyfile(path,MEDIA/path.name)
    evidence=dict(pause_override_used=False,audio=[],logs={})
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

    monitor=threading.Thread(target=watch_audio,daemon=True)
    monitor.start()
    try:
        qa.start()
        bootstrap()
        assert 'QA_NULL_AUDIO: FMOD device-free mixer active' in (qa.QA/'client-output.log').read_text(errors='replace')
        evidence['audio_backend']='FMOD_OUTPUTTYPE_NOSOUND'
        qa.audio()
        capture()
        qa.audio()
        assert not failures,failures
    finally:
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
                evidence['logs'][name]=dict(missing_anim=len(re.findall('Could not find anim|FROMNUM',log)),
                    lua_errors=len(re.findall(r'LUA ERROR|Lua Error|Error in.*\.lua',log)),
                    tracebacks=len(re.findall(r'stack traceback:',log)),
                    fmod_errors=len(re.findall(r'FMOD Error|QA_NULL_AUDIO_ERROR',log)))
                evidence[name+'_cooldowns']=[json.loads(line.split('SHOWCASE_'+('SERVER' if name=='Master' else 'CLIENT')+' ',1)[1])
                    for line in log.splitlines() if 'SHOWCASE_'+('SERVER' if name=='Master' else 'CLIENT')+' ' in line]
            REPORT.write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+'\n')
    assert evidence['audio'] and not evidence['audio_failures'],evidence
    assert not evidence['residual_processes'],evidence['residual_processes']
    assert all(not any(counts.values()) for counts in evidence['logs'].values()),evidence['logs']
    server={row['label']:row for row in evidence['Master_cooldowns']}
    client={row['label']:row for row in evidence['client_cooldowns']}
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
    evidence['cooldown_verified']=True
    evidence['damage_trail_verified']=True
    REPORT.write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+'\n')
    shutil.copyfile(REPORT,MEDIA/'capture-evidence.json')
    print(json.dumps(dict(logs=evidence['logs'],audio_samples=len(evidence['audio']),residual=0)),flush=True)


if __name__=='__main__':
    main()
