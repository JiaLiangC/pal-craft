"""Capture both real-time parts of a cast reel and add a separate caption strip."""
from __future__ import annotations

from functools import lru_cache
import json
import math
import os
from pathlib import Path
import re
import select
import subprocess
import time

from PIL import Image, ImageDraw, ImageFont

import game_review_qa as qa
from game_review_portal import species_catalog


FPS = 30  # Camera sampling rate; native and hand-drawn clip rates are independent.
HOUNDS = {'hound', 'firehound', 'icehound', 'frostfirehound'}
SKIN_ALIAS = dict(pack_leader='alpha', hearth_chef='chef', frost_inspector='warden',
                  caravan_leader='caravan', iron_horn_guard='iron')
BASIC = {
    'idle': '待机', 'walk': '步行', 'run': '疾跑', 'work': '工作姿态', 'attack': '攻击',
    'cast': '施法姿态', 'guard': '防备', 'hit': '受击', 'frozen': '冰冻',
    'sleep_pre': '入睡', 'sleep_loop': '熟睡', 'sleep_pst': '醒来', 'death': '倒下',
    'chop': '伐木', 'mine': '采矿', 'pick': '采集', 'dig': '挖掘', 'tend': '照料',
    'haul': '搬运', 'fish': '垂钓', 'sig_charge': '冲锋', 'eat': '进食',
}
GROUPS = dict(idle='待机与行进', primary='工作姿态', attack='攻击与防备',
              hit='受击与冰冻', sleep_pre='睡眠、醒来与倒下')


def save_json(path, data):
    pending = path.with_suffix('.json.pending')
    pending.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    pending.replace(path)


def read_reply(command, marker):
    """Consume only the reply to this request, never another group's last audit."""
    with (qa.QA / 'Master-output.log').open('rb') as log:
        log.seek(0, os.SEEK_END)
        qa.server(command)
        for line in log.read().decode(errors='replace').splitlines():
            if marker in line:
                return json.loads(line.split(marker, 1)[1])
    raise RuntimeError(f'Missing server reply: {marker}')


def capture_part(encoder, output, duration, trigger):
    # The command acknowledgement is polled every .2s. Arm x11grab before
    # dispatching the action so the acknowledgement never eats the first pose.
    command = [encoder, '-hide_banner', '-loglevel', 'error', '-nostdin',
               '-progress', 'pipe:1', '-stats_period', '0.05', '-f', 'x11grab',
               '-draw_mouse', '0', '-framerate', str(FPS), '-video_size', '1280x800',
               '-probesize', '32', '-i', ':93.0', '-t', str(duration + .7), '-an',
               '-c:v', 'libx264', '-threads', '2', '-pix_fmt', 'yuv420p', '-preset', 'ultrafast',
               '-crf', '16', '-tune', 'zerolatency', str(output)]
    with subprocess.Popen(command, env=qa.ENV, stdout=subprocess.PIPE) as proc:
        try:
            if not select.select([proc.stdout], [], [], 12)[0]:
                raise RuntimeError(f'No first frame from recorder for {output}')
            first = proc.stdout.readline().strip()
            if not re.fullmatch(rb'frame=\s*[0-9]+', first):
                raise RuntimeError(f'Unexpected first frame for {output}: {first}')
            offset = int(first.partition(b'=')[2])
            qa.server(trigger)
            progress, _ = proc.communicate(timeout=duration + 25)
            if proc.returncode:
                raise subprocess.CalledProcessError(proc.returncode, command)
        finally:
            if proc.poll() is None:
                proc.kill()
    frames = int(re.findall(rb'(?m)^frame=\s*(\d+)', progress)[-1])
    needed = round(duration * FPS)
    if frames < offset + needed:
        raise RuntimeError(f'Incomplete recording {output}: {frames} frames, need {offset + needed}')
    return dict(file=output.name, first=offset, frames=needed, captured=frames, fps=FPS)


@lru_cache(maxsize=1)
def native_rigs():
    """Read the generated rig table without reconstructing the game's assets."""
    text = (qa.REPO / 'scripts/palcraft/native_catalog.lua').read_text(encoding='utf-8')
    rigs = {}
    for key, body in re.findall(r'^    (\w+) = \{\n(.*?)^    \},', text, re.M | re.S):
        bank = re.search(r'bank = "([^"]+)"', body).group(1)
        clips = dict(re.findall(r'^            (\w+) = \{name="([^"]+)"', body, re.M))
        facings = int(re.search(r'facings = (\d+)', body).group(1))
        inserts = {}
        for build, name in re.findall(r'(\w+)=\{chop=\{name="([^"]+)"', body):
            inserts[build] = name
        rigs[key] = bank, clips, facings, inserts
    return rigs


def appearance_build(sid, form):
    if sid not in native_rigs() and sid != 'beefalo' and sid not in HOUNDS:
        return f'pc_buddy_{sid}_{form}'
    return f'pc_{sid}_{SKIN_ALIAS.get(form, form)}_skin'


def verify_insert(stages, build, name):
    idle = native_rigs()['pigman'][1]['idle']
    if len(stages) != 3:
        raise ValueError(f'{build}: missing axe transition {stages}')
    for stage, (phase, clip, directions) in zip(stages, (
            ('prepare', idle, 4), ('core', name, 2), ('recover', idle, 4))):
        if ((stage.get('phase'), stage.get('clip'), stage.get('facings')) != (phase, clip, directions)
                or stage.get('painted') is not False or stage.get('level') != 'L2' or stage.get('source') != 'insert'
                or (stage.get('bank'), stage.get('build'), stage.get('skin')) != ('pigman', build, build)
                or phase == 'core' and stage.get('frame') != 15):
            raise ValueError(f'{build}: incorrect axe phase {stage}')


def logical_clip(proof, sid, action):
    if action in ('primary', 'secondary'):
        jobs = proof['roles'][sid]
        index = int(action == 'secondary')
        return jobs[index] if len(jobs) > index else 'idle'
    if sid == 'butterfly' and action in ('attack', 'cast', 'guard'):
        return 'tend' if action == 'cast' else 'work'
    if sid == 'beefalo' and action == 'cast':
        return 'sig_charge'
    return action


def verify_rigs(proof, species, actions):
    for sid in species:
        if sid == 'beefalo' or sid in HOUNDS:
            continue  # Specialised signature and override checks live in verify_live.
        rig_bank, native, directions, inserts = native_rigs().get(sid, (None, {}, 2, {}))
        sample = proof.get('rigs', {}).get(sid, {})
        rows = sample.get('clips', {})
        if set(rows) != set(actions):
            raise ValueError(f'{sid}: missing basic actions: {set(actions) - set(rows)}')
        for action, row in rows.items():
            logical = logical_clip(proof, sid, action)
            core = inserts.get('pc_pigman_skin') if sid == 'pigman' and logical == 'chop' else None
            painted = not core and (logical not in native or logical in ('cast', 'guard'))
            bank = 'pc_buddy_' + sid if painted else rig_bank
            build = bank if painted else 'pc_' + sid + '_skin'
            clip = logical if painted else core or native[logical]
            level = 'L2' if sid == 'pigman' and logical == 'chop' else 'L1' if logical in ('cast','guard') else 'L0'
            if (row.get('expected') != logical or row.get('custom') is not painted
                    or (row.get('bank'), row.get('build'), row.get('clip')) != (bank, build, clip)
                    or row.get('skin') != (None if painted else build)
                    or row.get('facings') != (2 if core or painted else directions)
                    or row.get('level') != level
                    or row.get('source') != ('insert' if core else 'painted' if painted else 'native')
                    or row.get('fallback') != ('painted' if painted else None)
                    or not row.get('length', 0) > 0):
                raise ValueError(f'{sid}.{action} expected {logical}/{bank}/{build}/{clip}, saw {row}')
            if core:
                if core != 'pc_pigman_chop' or abs(row['length'] - 1) > .001:
                    raise ValueError(f'Unexpected base axe insert: {row}')
                verify_insert(sample.get('insert', []), build, core)


def verify_tour(plan, evidence, species):
    tour = evidence.get('tour', {})
    members = tour.get('members', [])
    skills = [ch for ch in plan['chapters'] if ch['kind'] == 'skill']
    if (tour.get('done') is not True or tour.get('errors') or evidence.get('desync')
            or tour.get('count') != len(plan['chapters']) or len(skills) != 2
            or [row['id'] for row in members] != species):
        raise ValueError(f'Incomplete growth/skill reel: {tour}')
    catalog = species_catalog()
    actors = {row.get('guid') for row in members}
    if len(actors) != len(members) or None in actors:
        raise ValueError('Tour specimens must have distinct IDs')
    for i, row in enumerate(members):
        sid = row['id']
        forms = row['branches']
        if (row['stages'] != dict(cub=1, stage1=1, morphed=5, evolved=12)
                or sorted(forms) != sorted(catalog[sid]['forms']) or len(row['skins']) != len(forms)
                or row.get('variant') is not True or len(row['skills']) != 2
                or row.get('reveal') != forms[0] or row.get('finished') != forms[0]
                or not 0 < row['reveal_time'] < row['finish_time']):
            raise ValueError(f'{sid}: incomplete progression: {row}')
        for form, skin in zip(forms, row['skins']):
            expected = appearance_build(sid, form)
            if skin != expected:
                raise ValueError(f'{sid}.{form}: expected {expected}, got {skin}')
        if row.get('variant_skin') != row['skins'][0]:
            raise ValueError(f'{sid}: variant dropped its branch skin')
        for actual, chapter in zip(row['skills'], skills):
            target = chapter['lanes'][i]
            move = target.get('skill') or target.get('role')
            healing = move in ('honey_aid', 'life_bloom', 'lunar_shelter')
            if (target['id'] != sid or actual['id'] != move or actual['mode'] != target['mode']
                    or actual.get('actor') != row['guid'] or not actual.get('physical')
                    or actual['form'] != target['form'] or actual.get('prop') != target.get('prop')
                    or not actual.get('clip') or actual.get('frame', -1) < 0
                    or actual['mode'] == 'work' and (not actual.get('prop') or actual['clip'] != target['clip'])
                    or actual['mode'] == 'cast' and (sid == 'butterfly' or not evidence.get('skills', {}).get(move))):
                raise ValueError(f'{sid}: unexpected action {actual}, wanted {target}')
            if healing:
                receipt = actual.get('receipt') or {}
                if (receipt.get('source') != row['guid'] or receipt.get('target') not in actors - {row['guid']}
                        or not receipt.get('actual', 0) > 0
                        or abs(receipt['after']-receipt['before']-receipt['actual']) > .001
                        or not any(hit.get('skill') == move and hit.get('source') == row['guid']
                                   and hit.get('target') == receipt['target'] and hit.get('actual') == receipt['actual']
                                   for hit in evidence.get('recipients', []))):
                    raise ValueError(f'{sid}: missing actual ally healing {actual}')
            if sid not in native_rigs() and sid not in HOUNDS and sid != 'beefalo':
                bank = appearance_build(sid,actual['form']) if actual['form'] != 'base' else 'pc_buddy_' + sid
                performance = actual['clip'].startswith('sig_')
                if (actual.get('build') != bank or actual.get('bank') != bank or actual.get('skin')
                        or actual.get('source') != ('performance' if performance else 'painted')
                        or actual.get('fallback') != (None if performance else 'painted')):
                    raise ValueError(f'{sid}: unexpected painted identity {actual}')
            if sid == 'pigman' and target.get('role') == 'chop':
                build, name = 'pc_pigman_forest_foreman_skin', 'pc_pigman_foreman_chop'
                if (native_rigs()[sid][3].get(build) != name or actual['physical'] != name
                        or actual.get('frame') != 15 or actual.get('level') != 'L2' or actual.get('source') != 'insert'
                        or (actual.get('bank'), actual.get('build'), actual.get('skin')) != ('pigman', build, build)):
                    raise ValueError(f'Incorrect foreman insert: {actual}')
                verify_insert(actual.get('transitions', []), build, name)
            if sid == 'bee':
                build = appearance_build(sid, actual['form'])
                motion = 'idle' if healing else 'work'
                if ((actual.get('bank'), actual.get('build'), actual.get('skin')) != ('bee', build, build)
                        or actual['physical'] != native_rigs()[sid][1][motion]
                        or actual.get('source') != 'native'
                        or actual.get('level') != ('L1' if healing else 'L0')):
                    raise ValueError(f'Incorrect bee role or recipient pose: {actual}')


def action_label(proof, sid, action):
    logical = logical_clip(proof, sid, action)
    if sid in HOUNDS and logical in ('pick', 'haul', 'tend', 'work'):
        return '进食姿态'
    if sid == 'beefalo' and logical == 'work':
        return '低头吃草'
    if sid in ('butterfly', 'moonmoth', 'bee', 'cave_bat') and action in ('walk', 'run'):
        return '飞行' if action == 'walk' else '疾飞'
    return BASIC[logical]


def timeline(species, base, plan, seconds):
    catalog = species_catalog()
    names = [catalog[sid]['name'] for sid in species]
    times = base['clip_times']
    chapters, captions = [], []
    for action in base['clips']:
        start = 0 if action == 'idle' else times[action]
        lanes = [action_label(base, sid, action) for sid in species]
        if action in GROUPS:
            chapters.append(dict(start=start, kind='basic', title=GROUPS[action],
                                 labels=[[] for _ in names]))
        group = chapters[-1]
        for recorded, label in zip(group['labels'], lanes):
            if label not in recorded:
                recorded.append(label)
        captions.append(dict(start=start, kind='basic', title=group['title'],
                             labels=[f'{n} · {label}' for n, label in zip(names, lanes)]))
    for part in chapters:
        part['labels'] = [name + ' · ' + '、'.join(actions) for name, actions in zip(names, part['labels'])]
    for part in plan['chapters']:
        labels = part['labels']
        if len(labels) != 3 or not all(label.startswith(name + ' · ') for name, label in zip(names, labels)):
            raise ValueError(f'Unexpected tour lane order for {species}: {labels}')
        row = dict(start=round(seconds + part['start'], 4), kind=part['kind'], title=part['title'], labels=labels)
        if part['kind'] == 'skill':
            row['labels'] = [label + (' · 生活' if lane['mode'] == 'work' else ' · 战技')
                             for label, lane in zip(labels, part['lanes'])]
        captions.append(row)
        chapters.append(row)
    return chapters, captions


@lru_cache(maxsize=24)
def font(size, bold=False):
    name = 'NotoSansCJK-' + ('Bold' if bold else 'Regular') + '.ttc'
    return ImageFont.truetype(str(Path('/usr/share/fonts/opentype/noto') / name), size, index=2)


def caption_image(key, part):
    image = Image.new('RGB', (1280, 96), '#161d1f')
    pen = ImageDraw.Draw(image)
    gold = '#e8c383'
    pen.line((0, 0, 1279, 0), fill='#9a7945', width=2)
    pen.text((22, 21), f'{int(key[4:]):02} / 09    {part["title"]}', font=font(21, True), fill=gold, anchor='lm')
    note = {'branch': '同物种不同样本 · 非连续换职', 'skill': '技能演示 · 不结算伤害或产出',
            'basic': '基础动作演示 · 非实战结算', 'growth': '实机成长 · 独立存档',
            'variant': '独立样本 · 非连续进化'}
    pen.text((1258, 21), note[part['kind']], font=font(19), fill='#d7cdb6', anchor='rm')
    pen.line((20, 40, 1260, 40), fill='#544936')
    for i, text in enumerate(part['labels']):
        if i:
            x = round(i * 1280 / 3)
            pen.line((x, 48, x, 87), fill='#655337')
        size = 26
        while size > 17 and pen.textlength(text, font=font(size, True)) > 404:
            size -= 1
        pen.text((round((i + .5) * 1280 / 3), 66), text, font=font(size, True),
                 fill='#f7eddb', anchor='mm')
    return image


def compose(encoder, key, folder, parts, captions, output):
    # The centre crop includes the entire original 960x540 camera cut plus
    # extra scenery. 1120x546 * 8/7 = 1280x624, leaving the actors untouched.
    frame = 0
    ticks = ['0']
    for i, caption in enumerate(captions):
        target = math.floor(caption['start'] * FPS + .5)
        if i:
            if target <= frame:
                raise ValueError(f'Out-of-order caption {caption}')
            ticks.append(f'{target-frame}*gte(N,{i})')
        frame = target
        caption_image(key, caption).save(folder / f'caption-{i:03d}.png')
    # One still per change. Its PTS is determined by the Lua clock, rather
    # than by ffconcat's image demuxer rounding every duration to 1/25s.
    graph = ''.join(f'[{i}:v]trim=start_frame={part["first"]}:end_frame={part["first"]+part["frames"]},'
                    f'setpts=PTS-STARTPTS[v{i}];' for i, part in enumerate(parts))
    graph += ('[v0][v1]concat=n=2:v=1:a=0,crop=1120:546:80:126,scale=1280:624:flags=lanczos,'
              'setsar=1,pad=1280:720:0:0[scene];'
              f"[2:v]setpts='{'+'.join(ticks)}'[captions];"
              '[scene][captions]overlay=0:624:repeatlast=1[out]')
    frames = sum(part['frames'] for part in parts)
    command = [encoder, '-loglevel', 'error', '-nostdin', '-y', '-filter_complex_threads', '2']
    for part in parts:
        command.extend(['-i', str(folder / part['file'])])
    command.extend(['-framerate', str(FPS), '-start_number', '0', '-i', str(folder / 'caption-%03d.png'),
                    '-filter_complex', graph, '-map', '[out]', '-an', '-frames:v', str(frames),
                    '-r', str(FPS), '-c:v', 'libx264', '-threads', '3', '-pix_fmt', 'yuv420p',
                    '-preset', 'veryfast', '-crf', '18', '-movflags', '+faststart', str(output)])
    subprocess.run(command, check=True, timeout=frames / FPS * 3 + 60)
    return frames / FPS


def capture(encoder, key, species, zoom, seconds, folder, output, wait_for_cast, verify_base):
    folder.mkdir(parents=True)
    parts = []
    for suffix, duration, trigger in [('basic', seconds, 'PCShots.Demonstrate()'),
                                      ('growth', None, 'PCShots.TourGo()')]:
        if suffix == 'growth':
            ids = ','.join(json.dumps(sid) for sid in species)
            plan = read_reply('PCShots.TourSetup({' + ids + '},' + str(zoom) + ')', 'SHOT_TOUR_PLAN ')
            save_json(folder / 'plan.json', plan)
            duration = plan['duration']
            wait_for_cast(cubs=True)
            time.sleep(.35)
        print(f'{key} {suffix}: {duration:g}s → {folder}', flush=True)
        part = capture_part(encoder, folder / (suffix + '.mp4'), duration, trigger)
        parts.append(part)
        save_json(folder / 'parts.json', parts)
        qa.client('assert(TheFrontEnd:GetActiveScreen()==ThePlayer.HUD,"Unexpected overlay")')
        scene = f'motion_{key}_{suffix}'
        audit = read_reply(f'PCShots.Audit("{scene}")', 'SHOT_SERVER_AUDIT ')
        save_json(folder / (suffix + '.json'), audit)
        if audit.get('name') != scene:
            raise RuntimeError(f'Unexpected tour audit {audit.get("name")}')
        if suffix == 'basic':
            base = audit['evidence']
            verify_base(key, base)
        else:
            evidence = audit['evidence']
            verify_tour(plan, evidence, species)
    chapters, captions = timeline(species, base, plan, seconds)
    save_json(folder / 'chapters.json', chapters)
    total = compose(encoder, key, folder, parts, captions, output)
    base['tour'] = evidence['tour']
    base['tour']['contacts'] = evidence.get('contacts', {})
    base['tour']['skill_cues'] = evidence.get('skills', {})
    base['tour']['recipients'] = evidence.get('recipients', [])
    base['tour']['capture'] = parts
    return total, chapters, base
