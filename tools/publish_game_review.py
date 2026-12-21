#!/usr/bin/env python3
"""Publish the curated game-review portal; capture auditing remains importable."""
from __future__ import annotations

import argparse
import hashlib
import html
import json
import os
import re
import shutil
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from preview_portal import navigation, thumbnail

SHOTS = [
    ('01_pets_tier1_evo_shiny', 'WORLD', '主力六宠：一阶、进化与特殊变异', 0),
    ('02_pets_rift_and_ecology', 'WORLD', '四裂隙宠与生态全明星', 0),
    ('03_buildings_camp_panoramic', 'WORLD', '营地木刻建筑全景', 0),
    ('04_district_lines_and_bubbles', 'B02 / A03', '相性连线与伙伴冒泡', 0),
    ('05_gear_paperdolls_and_spheres', 'WORLD', '装备纸娃娃、六类球与贡箱', 0),
    ('06_crafting_menu_recipes', 'CRAFT', '原版制作栏与配方进度锁', 0),
    ('07_ui_A01_capture_field', 'A01', '野外捕捉与特殊变异偶遇', 1),
    ('08_ui_A02_bag_and_radial', 'A02', '九格球袋与四象限菜单', 1),
    ('09_ui_A03_combat_wheel_and_log', 'A03', 'V 键战斗轮盘、日志与铃铛', 1),
    ('10_ui_B01_camp_home', 'B01', '暖木羊皮纸营地首页', 1),
    ('11_ui_B02_camp_upgrade_districts', 'B02', '营地科技、相性建造与升级', 1),
    ('12_ui_C01_pet_profile_card', 'C01', '伙伴详情卡一页全览', 1),
    ('13_ui_D01_work_plan', 'D01', '四步派工与中转路线', 1),
    ('14_ui_D02_warehouse_stock', 'D02', '原版仓库、保留底线与换季备货', 1),
    ('15_ui_E02_archive_squads_nursery', 'E02', '收藏箱与三套预设小队', 1),
    ('16_ui_F01_boss_ledger_stray_tribute', 'F01', '四阶 Boss 讨伐录', 1),
    ('17_fastforward_winter_camp', 'WINTER', '推进十天后的冬季营地', 2),
]
EXTRAS = [
    ('14b_container_buttons', 'D02', '原版箱子：改名与授权双钮', 1),
    ('15b_nursery_vein', 'E02', '孵化巢与亲代遗传', 1),
    ('15c_ancient_vein', 'E02', '远古再生矿脉', 1),
    ('16b_stray_visitors', 'F01', '循香流浪宠与和平收留', 1),
    ('16c_pigking_tribute', 'F01', '猪王贡箱与本周计数', 1),
    ('16d_species_encyclopedia', 'F01', '物种图鉴', 1),
    ('12b_pet_evolution', 'C01', '进化链、特性与不变之石', 1),
    ('12c_ui_C01_talent', 'C01', '物种天赋与三项能力分配', 1),
    ('13b_ui_D01_flower_book', 'D01', '蝴蝶花谱与围蜂箱混种', 1),
    ('13c_ui_D01_watch', 'D01', '营地遇袭：两位守卫截击、蝴蝶避险', 1),
    ('14c_ui_D02_battle_stock', 'D02', '战备授权与本战用量', 1),
]
ACTIONS = [
    ('18_action_chop_forestry', 'ACTION', '林区砍伐与斧刃接触', 3),
    ('19_action_haul_relay', 'ACTION', '田间中转箱到主仓的负重运输', 3),
    ('20_action_plant_farm', 'ACTION', '播种、浇水与照料农田', 3),
    ('21_action_gather_mine', 'ACTION', '古矿脉挖掘与浆果采集', 3),
    ('22_action_combat_skills', 'ACTION', '三宠围攻与战斗轮盘', 3),
    ('23_action_sleep_rest', 'NIGHT', '夜间火光、真实睡眠与食槽进食', 3),
    ('24_action_hotspring_soak', 'ACTION', '三位伙伴在温泉中恢复', 3),
    ('25_action_evolution_flash', 'ACTION', 'Lv.12 正式进化与播报', 3),
    ('26_state_equipped_gear_compare', 'STATE', '裸装、贴身装备、进化、闪光与不变石幼崽', 3),
    ('27_butterfly_scale', 'STATE', '蝴蝶体型对照：野生、收服、进化', 3),
    ('28_butterfly_garden', 'ACTION', '蝴蝶花艺：蜂箱旁的八株双色花圃', 3),
]
GROUPS = ['契约伙伴与装备', '建筑与营地', '伙伴图鉴与营地管理', '伙伴的日常与战斗']
SHOTS = [(n, t, title, 1 if n[:2] in ('03', '04', '17') else 2 if n[:2] not in ('01', '02', '05', '06') else 0)
         for n, t, title, _ in SHOTS]
EXTRAS = [(n, t, title, 2) for n, t, title, _ in EXTRAS]
PAGES = {
    '10_ui_B01_camp_home': 'base', '11_ui_B02_camp_upgrade_districts': 'upgrade',
    '12_ui_C01_pet_profile_card': 'pals', '12b_pet_evolution': 'pals',
    '12c_ui_C01_talent': 'pals', '13c_ui_D01_watch': 'defense', '14c_ui_D02_battle_stock': 'battle_stock',
    '13_ui_D01_work_plan': 'jobs', '14_ui_D02_warehouse_stock': 'warehouse',
    '15b_nursery_vein': 'facilities', '15c_ancient_vein': 'facilities',
    '16_ui_F01_boss_ledger_stray_tribute': 'bosses', '16b_stray_visitors': 'wanderers',
    '16c_pigking_tribute': 'tribute', '16d_species_encyclopedia': 'encyclopedia',
}


def validate_capture(name, audit):
    if 9 <= int(name[:2]) <= 16:
        assert not audit.get('bag_open'), f"Sphere bag obscures {name}"
    assert 14 <= audit['distance'] <= 24 and abs(audit['pitch'] - 32) < .1, name
    if name[:2] not in ('03', '04', '17'):
        assert audit['distance'] <= 22, name
    if name[:2] in ('01', '02', '05', '18', '19', '20', '21', '22', '23', '24', '25', '26'):
        assert audit['distance'] <= 18, name
    assert not audit['rain'] and not audit['snow'], name
    assert audit['phase'] == ('night' if name.startswith('23_') else 'day'), name
    assert all(p['animation_length'] > 0 for p in audit['pets']), name
    assert audit['screen'] in ('HUD', 'PalCraftManagement', 'PalCraftArchive', 'PalCraftQuickOrders', 'PalCraftGarden'), (name, audit['screen'])
    if name in PAGES:
        assert audit['screen'] == 'PalCraftManagement' and audit['page'] == PAGES[name], name
        assert audit['buttons'] >= 5 and audit['widgets'] > 30, name
    if name.startswith('01_'):
        assert audit['visible_pets'] == audit['pet_count'] == 18 and audit['shiny_pets'] == 6
    elif name.startswith('02_'):
        assert audit['visible_pets'] == audit['pet_count'] == 15 and audit['shiny_pets'] >= 4
    elif name.startswith('04_'):
        assert audit['screen'] == 'HUD' and audit['bubbles'] > 0 and audit['line_dots'] > 0
        assert all(audit['district_links'].get(k, 0) > 0 for k in ('bonus', 'hidden', 'conflict'))
    elif name.startswith('05_'):
        assert audit['visible_pets'] == audit['equipped_pets'] == 7
    elif name.startswith('06_'):
        assert audit['crafting'] and audit.get('recipe', '').startswith('pc_')
    elif name.startswith('07_'):
        assert audit['capture_hint']
    elif name.startswith('08_'):
        assert audit['screen'] == 'PalCraftQuickOrders' and audit['radial'] and audit['bag_open']
    elif name.startswith('09_'):
        assert audit['wheel'] and audit['event_entries'] >= 3
    elif name.startswith('14b_'):
        assert audit['native_buttons']
    elif name.startswith('15_ui'):
        assert audit['screen'] == 'PalCraftArchive'
    elif name.startswith('17_'):
        assert audit['season'] == 'winter' and audit['pet_count'] >= 8
    elif name.startswith('12b_'):
        assert audit['profile']['level'] == 20 and audit['profile']['can_evolve'] and audit['profile']['tab'] == 2
    elif name.startswith('15b_'):
        assert audit['nursery']['locked'] and audit['vein']['durability'] == 70
    evidence = audit['server']['evidence']
    pets = audit['server']['pets']
    if name.startswith('12c_'):
        assert audit['profile'].get('drawer') == 'talent'
    elif name.startswith(('13b_', '28_')):
        assert evidence['garden_expected'] == evidence['garden_plants'] == 8
        assert evidence['garden_seeds'] == evidence['garden_petals'] == 8
        if name.startswith('13b_'):
            assert audit['screen'] == 'PalCraftGarden'
            assert audit['garden'] == dict(planted=8, total=8, remaining=4, kind='hive')
        else:
            assert audit['screen'] == 'HUD' and audit['visible_pets'] == 1
    elif name.startswith(('13c_', '14c_')):
        assert evidence['defense_silk'] == 1 and evidence['defense_engaged'] == 2
        assert audit['watch']['active'] and audit['watch']['engaged'] == 2
    elif name.startswith('27_'):
        assert audit['screen'] == 'HUD' and audit['visible_pets'] == 2
        assert evidence['wild'] == 'butterfly' and evidence['garden_base'] == 'pc_buddy_butterfly'
        assert evidence['garden_evolved'] == 'pc_buddy_butterfly_flower_rambler'
    if name.startswith('18_'):
        assert evidence['initial_work'] > 1 and evidence['strikes'] and set(evidence['strikes']) == {15}
        assert not evidence.get("desync") and evidence['contacts']['chop'] == len(evidence['strikes'])
        assert any(p['animation'] == 'chop' and p.get('job') == 'chop' for p in pets)
    elif name.startswith('19_'):
        assert evidence.get('loaded') == 12 and any(p.get('cargo') == 'log' and p['state'] in ('walk','run')
            and p['cargo_count'] == 12 and p['cargo_layer'] == 'slot_cargo' for p in pets)
    elif name.startswith('20_'):
        assert evidence.get('plant', 0) > 0 and evidence.get('harvest', 0) > 0 and any(p.get('job') in ('tend','water') for p in pets)
    elif name.startswith('21_'):
        assert evidence.get('mine', 0) > 0 and evidence.get('gather', 0) > 0
    elif name.startswith('22_'):
        assert evidence.get('hits', 0) > 0 and len(pets) == 3 and audit['wheel']
        assert set(evidence.get('attackers', {})) == {'hound', 'firehound', 'icehound'}
    elif name.startswith('23_'):
        assert evidence.get('fed') and sum(p['animation'] == 'sleep_loop' for p in pets) >= 2
    elif name.startswith('24_'):
        assert evidence.get('recovered') and sum(p['sleeping'] for p in pets) == 3
    elif name.startswith('25_'):
        assert evidence.get('evolved') and any(p['build'] == 'pc_buddy_pigman_forest_foreman' for p in pets)
    elif name.startswith('26_'):
        assert len(pets) == 5 and any(p['gear_attached'] for p in audit['pets'])
        assert any(p['shiny'] for p in audit['pets']) and any(p['everstone'] and p['scale'] == .72 for p in audit['pets'])


def statistics(path):
    with Image.open(path) as source:
        assert source.size == (1280, 800), (path.name, source.size)
        return dict(size=[1280, 800], raw_bytes=path.stat().st_size)


def overview(files, target):
    assert 1 <= len(files) <= 11
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 11)
    for width in range(320, 135, -16):
        height = width * 5 // 8
        sheet = Image.new('RGB', (3 * width, ((len(files)+2)//3) * (height + 32)), '#171b1b')
        draw = ImageDraw.Draw(sheet)
        for i, (name, path) in enumerate(files):
            x, y = i % 3 * width, i // 3 * (height + 32)
            with Image.open(path) as image:
                image.thumbnail((width, height), Image.Resampling.LANCZOS)
                sheet.paste(image.convert('RGB'), (x, y))
            label = name + '.webp'
            if draw.textlength(label, font=font) > width - 8:
                split = min((j+1 for j, char in enumerate(label) if char == '_'),
                            key=lambda j: abs(j - len(label)/2))
                label = label[:split] + '\n' + label[split:]
            draw.multiline_text((x + 4, y + height + 2), label, fill='#efe1c4', font=font, spacing=2)
        sheet.save(target, 'WEBP', quality=60, method=6)
        if target.stat().st_size < 110000:
            print('Overview saved (not displayed):', target, target.stat().st_size, 'bytes')
            return
    raise RuntimeError('Overview exceeds 110 KB')


def showcase(dest):
    media = Path(__file__).resolve().parents[1] / 'art_raw/workshop'
    cards = []
    for filename, name, title, width, height in (
        ('pet_together_cover.png', '00_workshop_cover', '工坊封面', 1024, 1024),
        ('workshop_banner_4grid.png', '00_workshop_banner_4grid', '首图海报', 1920, 1080),
    ):
        with Image.open(media / filename) as image:
            if image.size != (width, height):
                raise ValueError((filename, image.size))
            image.save(dest / (name + '.webp'), quality=92, method=6)
        shutil.copyfile(media / filename, dest / (name + '.png'))
        thumbnail(media / filename, dest.parent / "thumb", name + ".webp")
        cards.append(f'''<article><a class="shot" href="img/{name}.webp" data-title="{title}">
<img src="thumb/{name}.webp" width="{width}" height="{height}" loading="lazy" fetchpriority="low" alt="宠伴同行 · {title}"></a>
<div class="info"><h3>{title}</h3><a href="img/{name}.png" download>下载 PNG 原图 · {width} × {height}</a></div></article>''')
    return '<section id="workshop"><h2>工坊封面与首图海报</h2><div class="showcase">' + ''.join(cards) + '</div></section>'


def form_gallery(source, dest):
    """Publish only a complete, verified set of native variant sheets."""
    from check_pet_banks import expected_banks
    from build_pets import KINDS
    from petanim.catalog import timing
    folder = source / 'forms'
    if not folder.is_dir():
        return
    proofs = []
    expected = expected_banks()
    for kind in KINDS:
        info = json.loads((folder/(kind+'.json')).read_text())
        image = folder/(kind+'.webp')
        digest = hashlib.sha256(image.read_bytes()).hexdigest()[:12]
        banks = {k for k,v in expected.items() if v==kind}
        if (info['id'] != kind or info['file'] != f'{kind}-{digest}.webp'
                or set(info['builds']) != banks or len(info['builds'])!=len(banks)
                or len(info['labels'])!=len(banks) or not info['renderer']
                or len(info['poses'])!=4 or len(info['captions'])!=4):
            raise ValueError(f'Invalid form sheet for {kind}')
        schedule = timing(kind)
        for clip,frame in info['poses']:
            if clip not in schedule or not 0 <= frame < schedule[clip][0]:
                raise ValueError(f'Invalid pose for {kind}: {clip} {frame}')
        with Image.open(image) as shot:
            if shot.size != (896,230*len(banks)):
                raise ValueError(f'Invalid dimensions for {kind}')
        proofs.append(info)
    out=dest/'forms'
    out.mkdir(parents=True,exist_ok=True)
    for info in proofs:
        shutil.copyfile(folder/(info['id']+'.webp'),out/info['file'])
    (out/'index.json').write_text(json.dumps(proofs,ensure_ascii=False))


def wave2_feature(records):
    cards = []
    for key in ("pigman_fx", "logger", "chop"):
        recording = next((r for r in records if r["id"] == key), None)
        if not recording:
            continue
        video, poster = (html.escape(recording[k], quote=True) for k in ("video", "poster"))
        title = html.escape(recording["title"])
        cards.append(f'<article id="handdrawn-{key}"><h3>{title}</h3><video controls muted loop playsinline preload="metadata" '
                     f'poster="motion/{poster}" src="motion/{video}" '
                     'style="display:block;width:100%;height:auto;aspect-ratio:8/5;object-fit:contain"></video>'
                     f'<p><a href="motion/{video}" download>下载实机 MP4</a></p></article>')
    if not cards:
        return ''
    sheet = Path('/srv/pal-craft-preview/game-review/motion/pigman-handdrawn-sheet.webp')
    token = hashlib.sha256(sheet.read_bytes()).hexdigest()[:12] if sheet.is_file() else ''
    return ('<section id="wave3"><h2>手绘逐帧版猪人 · 基础猪人 + 森林领班</h2>'
            '<p>零旧绑骨算法。原画身份锁定，整身手绘帧直接编译原生动画；'
            '双方均演出 32 帧 / 40 FPS sig_cleave（0.80 秒），第 16 帧接触。'
            '以下均为隔离静音 DST 客户端实录，昼夜火、雷、暗影与月辉属于专用特效演出。</p>'
            '<h3>昼夜 40 FPS 重劈 + 三层神话特效实机视频</h3>' + cards[0] +
            '<h3>手绘逐帧走跑与伐木实机视频</h3>'
            '<p>基础猪人真实走跑、五次第 15 帧命中；森林领班独立伐木，接触格保持两帧。</p>'
            '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,360px),1fr));'
            'gap:18px">' + ''.join(cards[1:]) + '</div>'
            '<h3>手绘逐帧原画帧表总览</h3>'
            '<p>未改动原画 vs 走跑 / 伐木 / 40 FPS 重劈 / 睡眠，分别展示基础猪人与森林领班。</p>'
            f'<a href="motion/pigman-handdrawn-sheet.webp?v={token}"><img loading="lazy" '
            f'src="motion/pigman-handdrawn-sheet.webp?v={token}" '
            'alt="基础猪人与森林领班：原画及整身手绘动作对照" '
            'style="display:block;width:100%;height:auto;border:1px solid #80643f"></a>'
            '<p><a href="motion/pigman-handdrawn-sheet.json">查看原画哈希、动画帧数与包字节</a></p>'
            '<p><a href="motion/flagship-16cel-sheet.webp">三犬与皮弗娄牛 · 16 格手绘帧表</a></p></section>')


def logger_page(dest, recording, records):
    from game_review_motion import encoder
    folder = dest / "motion"
    source = folder / recording["video"]
    start = max(0,recording["evidence"]["route"]["contact_time"]-.34)
    clip = folder / "pigman.pending.mp4"
    # Fixed camera: the tree is on the left of the 1088x680 route shot.
    subprocess.run([encoder(),"-loglevel","error","-y","-ss",f"{start:.3f}","-i",str(source),
                    "-an","-t","5.3","-vf","crop=448:448:0:56","-c:v","libx264",
                    "-pix_fmt","yuv420p","-crf","16","-movflags","+faststart",str(clip)],check=True)
    target = folder / ("pigman-"+hashlib.sha256(clip.read_bytes()).hexdigest()[:12]+".mp4")
    clip.replace(target)
    poster = target.with_suffix(".webp")
    subprocess.run([encoder(),"-loglevel","error","-y","-ss","0.62","-i",str(target),
                    "-frames:v","1","-quality","84",str(poster)],check=True)
    template = Path(__file__).with_name("game_review_logger.html").read_text()
    link = ''
    template = template.replace("@@OVERLAY@@",link)
    template = template.replace("@@WAVE2@@", wave2_feature(records))
    page = (template.replace("@@CUT@@",target.name).replace("@@POSTER@@",poster.name)
            .replace("@@FULL@@",source.name).replace("@@ORIGINAL_POSTER@@",recording["poster"]))
    (dest/"pigman.html").write_text(page,encoding="utf8")


def motion_gallery(source, dest):
    """Publish only validated recordings. A missing batch must not hide an existing one."""
    from game_review_motion import CLIPS, LINEUPS, LIVE, verify_live
    folder = dest / "motion"
    folder.mkdir(parents=True, exist_ok=True)
    raw = source / "motion"
    index = folder / "index.json"
    records = []
    if raw.is_dir():
        keys = [*LIVE, *(f"cast{i+1}" for i in range(len(LINEUPS)))]
        for key in keys:
            path = raw / (key+".json")
            if not path.is_file():
                continue
            data = json.loads(path.read_text())
            verify_live(key, data["evidence"])
            if data["id"] != key or not re.fullmatch(key+r"-[0-9a-f]{12}\.mp4",data["video"]):
                raise ValueError(f"Invalid recording: {key}")
            video = raw / data["video"]
            if hashlib.sha256(video.read_bytes()).hexdigest()[:12] != video.stem.split("-")[-1]:
                raise ValueError(f"Changed recording: {key}")
            if data["poster"] != video.with_suffix(".webp").name:
                raise ValueError(f"Invalid poster: {key}")
            if key.startswith("cast"):
                expected = LINEUPS[int(key[4:])-1][0].split()
                if data["species"] != expected or data["evidence"]["clips"] != CLIPS:
                    raise ValueError(f"Incomplete animation sequence: {key}")
                if "butterfly" in expected and not data["evidence"].get("butterfly_no_attack"):
                    raise ValueError("The ordinary butterfly must not demonstrate combat")
            elif key == "garden":
                for field in ("garden_plants", "garden_seeds", "garden_petals"):
                    if data["evidence"].get(field) != 8:
                        raise ValueError(f"Missing garden evidence: {field}")
            elif key == "guard":
                proof = data["evidence"]
                if proof.get("defense_engaged") != 2 or proof.get("defense_silk") != 1 or not proof.get("defense_restored"):
                    raise ValueError("Invalid guard duty evidence")
            for name in (data["video"],data["poster"]):
                shutil.copyfile(raw / name,folder / name)
            records.append(data)
        if records:
            previous = json.loads(index.read_text()) if index.exists() else []
            merged = {r["id"]: r for r in previous}
            merged.update({r["id"]: r for r in records})
            records = list(merged.values())
            logger = next((r for r in records if r["id"] == "logger"), None)
            if logger:
                logger_page(dest, logger, records)
            index.write_text(json.dumps(records,ensure_ascii=False,indent=2))
    if not index.exists():
        return ""
    link = ""
    if (dest/"overlay.html").is_file() and (folder/"overlay.json").is_file():
        reel = json.loads((folder/"overlay.json").read_text(encoding="utf8"))
        duration = reel["total"] / reel["fps"]
        link = ('<a href="overlay.html" class="logger-direct" style="background:#1b332c;'
                'border-color:#658e75;color:#d5f0d8"><strong>猪人 · 原画与骨架叠加合集</strong>'
                f'<b>播放 {duration:g} 秒视频</b></a>')
    if (dest/"motion-qa.html").is_file():
        link += ('<a href="motion-qa.html#chop" class="logger-direct">'
                 '<strong>双足伙伴 · 动作修前与修后</strong><b>看 A/B 诊断图</b></a>')
    records = json.loads(index.read_text())
    return wave2_feature(records) + Path(__file__).with_name("game_review_motion.html").read_text().replace("@@OVERLAY@@",link)


def wave12_feature(dest):
    folder = dest / 'motion'

    def media_url(name):
        digest = hashlib.sha256((folder / name).read_bytes()).hexdigest()[:12]
        return f'motion/{name}?v={digest}'

    videos = (
        ('wave12-camp-live.mp4', 'wave12-camp-day.webp', '营地昼夜 · 建筑生产与交接'),
        ('wave12-combat-live.mp4', 'wave12-hud-cooldowns.webp', '战斗演示 · 招牌动作与进化伙伴'),
    )
    images = (
        ('wave12-camp-day.webp', '实机 · 白昼营地与工作伙伴'),
        ('wave12-camp-night.webp', '实机 · 夜间建筑与花卉发光'),
        ('wave12-hud-cooldowns.webp', '实机 · 三伙伴冷却、状态与生命条'),
        ('wave12-ui-variants.webp', '实机 · 特殊变异管理界面'),
        ('batch4-16cel-sheet.webp', 'Wave 8 · 第四批伙伴 16 格原画'),
        ('batch5-16cel-sheet.webp', 'Wave 9 · 第五批伙伴 16 格原画'),
        ('batch6-16cel-sheet.webp', 'Wave 10 · 第六批伙伴 16 格原画'),
        ('wave11a-buildings-sheet.webp', 'Wave 11A · 营地建筑动画原画'),
        ('wave11b-signatures-sheet.webp', 'Wave 11B · 40 FPS 招牌动作原画'),
        ('wave11c-evolved-sheet.webp', 'Wave 11C · 进化旗舰 16 格原画'),
    )
    cards = []
    for video, poster, title in videos:
        if not (folder / video).is_file():
            continue
        poster_attr = f' poster="{media_url(poster)}"' if (folder / poster).is_file() else ''
        cards.append(f'<article><video controls muted playsinline preload="metadata"{poster_attr} '
                     f'aria-label="{title}" src="{media_url(video)}">'
                     f'<a href="motion/{video}">播放 {title}</a></video>'
                     f'<div class="info"><h3>{title}</h3><p>真实 DST 客户端与专服 · 30 FPS · 无音轨</p>'
                     f'<a href="motion/{video}" download>下载静音 MP4</a></div></article>')
    pictures = []
    for name, title in images:
        if not (folder / name).is_file():
            continue
        url = media_url(name)
        pictures.append(f'<article><a class="shot" href="{url}" data-title="{title}">'
                        f'<img src="{url}" alt="{title}" loading="lazy"></a>'
                        f'<div class="info"><h3>{title}</h3>'
                        f'<a href="motion/{name}" download>查看 / 下载 WebP 原图</a></div></article>')
    if not cards and not pictures:
        return ''
    return ('<section id="wave12" class="wave-latest"><h2>Wave 8–12 最新实机演示与原画验收</h2>'
            '<p>营地建筑、40 FPS 招牌动画、进化旗舰与实时冷却 HUD。视频以 30 FPS 静音采集；'
            '下方可查看实机截图及六张原画联系表。本轮仍有特效缺动画警告与专服冷却复制限制，资源验收未通过。</p>'
            '<details><summary>采集条件与已知限制</summary>'
            '<p>使用独立 QA 存档；加速孵化完成并触发升级和交接展示。商队头牛以连击重压触发冲锋；'
            '灶火大厨展示群猎扑击，炽焰连袭双段命中由灰烬分支演示，灶火分支当前拒绝装备该招式。</p>'
            '<p>专服默认本地 IsPaused 标志会阻止冷却复制；本次仅在 QA 会话中清除此标志后拍摄 HUD，'
            '不能据此认定默认专服环境已通过。早期旧防守场景曾触发 no valid web effect 断言，'
            '战斗中还出现 pc_fx_bolt/orbit_pst、pc_fx_lunar/burst2、pc_fx_ground 等缺动画警告，'
            '另有静音 FMOD 警告和原版世界生成重试。'
            '<a href="motion/wave12-log-findings.txt">查看完整日志核对</a> · '
            '<a href="motion/wave12-evidence.json">查看本轮实机证据</a></p></details><div class="grid">'
            + ''.join(cards) + '</div><div class="grid wave-pictures">' + ''.join(pictures) + '</div></section>')


def wave6_links(dest):
    links = (
        ('wave6a-fx-sheet.webp', 'Wave 6A · 仪式与投射物'),
        ('wave6b-ui-crests.webp', 'Wave 6B · 手绘元素蜡封'),
        ('batch2-16cel-sheet.webp', 'Wave 6C · 四伙伴 16 格原画'),
        ('batch3-16cel-sheet.webp', 'Wave 7B · 四伙伴 16 格原画'),
        ('wave7d-ui-base.webp', '实机 · 营地管理'),
        ('wave7d-ui-profile.webp', '实机 · 动态伙伴详情'),
        ('wave7d-ui-hud.webp', '实机 · 三伙伴 HUD'),
    )
    items = ''.join(f'<a href="motion/{name}">{title}</a>' for name, title in links
                    if (dest / 'motion' / name).is_file())
    return '<nav aria-label="Wave 6–7 画廊">' + items + '</nav>' if items else ''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=Path('/tmp/palcraft-final-shots-raw'),
                        help='raw capture directory used only with --legacy-shots')
    parser.add_argument('--dest', type=Path, default=Path('/srv/pal-craft-preview/game-review'))
    parser.add_argument('--prune', action='store_true',
                        help='rebuild from a clean staging directory (also the default)')
    parser.add_argument('--motion-source', type=Path, help='validated replacement captures, staged before atomic publication')
    parser.add_argument('--legacy-shots', action='store_true',
                        help='explicitly publish the old audited screenshot gallery instead')
    parser.add_argument('--tuner', action='store_true',
                        help='also include the standalone animation authoring page')
    parser.add_argument('--overlay', action='store_true',
                        help='record the pigman overlay reel (requires Playwright Core and Chrome)')
    parser.add_argument('--qa-boards', type=Path, help='A/B boards folder generated by motion_sheet.py')
    args = parser.parse_args()
    if not args.legacy_shots:
        if args.tuner or args.overlay or args.qa_boards:
            parser.error('authoring/overlay/QA exports require --legacy-shots')
        from game_review_portal import publish
        publish(args.dest, args.motion_source)
        return
    shots = SHOTS + EXTRAS + ACTIONS
    assert len(shots) == len({s[0] for s in shots})
    shots.sort(key=lambda shot: (shot[3], shot[0]))
    audit_path = args.source / 'audits.json'
    audits = json.loads(audit_path.read_text())
    log = args.source / 'client-output.log'
    if not log.exists() and args.source == Path('/tmp/palcraft-final-shots-raw'):
        log = Path('/tmp/palcraft-client-qa/client-output.log')
    version = re.search(r'^\[\d+:\d+:\d+\]: Version: (\d+)', log.read_text(errors='replace'), re.M) if log.exists() else None
    engine_build = int(version[1]) if version else None
    checked = {}
    for name, _, _, _ in shots:
        checked[name] = statistics(args.source / (name + '.png'))
        validate_capture(name, audits[name])
    if args.qa_boards:
        from publish_motion_qa import publish
        publish(args.qa_boards,args.dest)
    if args.tuner or args.overlay:
        from build_motion_tuner import build
        build(args.dest / 'tuner.html',overlay=args.overlay)
    if args.overlay:
        from game_review_motion import encoder
        subprocess.run(["node", Path(__file__).with_name("record_pigman_overlay.cjs"),
                        args.dest / 'tuner.html', args.dest / 'motion'], check=True,
                       env={**os.environ, "FFMPEG": encoder()})
    motion = motion_gallery(args.source,args.dest)
    form_gallery(args.source,args.dest)
    report, files, cards = [], {}, [[], [], [], []]
    args.dest.joinpath('img').mkdir(parents=True, exist_ok=True)
    hero = showcase(args.dest / 'img')
    for name, _, title, group in shots:
        path = args.source / (name + '.png')
        stats = checked[name]
        audit = audits[name]
        dest = args.dest / 'img' / (name + '.webp')
        with Image.open(path) as image:
            image.save(dest, 'WEBP', quality=88, method=6)
        thumbnail(path, args.dest / "thumb", dest.name)
        report.append(dict(file=dest.name, thumbnail="thumb/"+dest.name, statistics=stats, capture=audit,
                           parameters=dict(display=':93', viewport=[1280, 800], engine_build=engine_build,
                                           renderer=audit.get('renderer','unknown'), quality=88, offline=True)))
        files[name] = path
        caption = f"第 {audit['day'] + 1} 天 · 1280 × 800"
        escaped = html.escape(title)
        cards[group].append(f'''<article><a class="shot" href="img/{name}.webp" data-title="{escaped}"><img src="thumb/{name}.webp" width="512" height="320" alt="{escaped}" loading="lazy" fetchpriority="low"></a>
<div class="info"><h3>{escaped}</h3><p>{caption}</p></div></article>''')
    sections = ''.join(f'<section id="group-{i}"><h2>{title}</h2><div class="grid">{"".join(cards[i])}</div></section>' for i, title in enumerate(GROUPS))
    page = '''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pet Together 宠伴同行 · 实机画廊</title><style>
:root{--bg:#14191b;--panel:#1d2326;--line:#4d4336;--ink:#efe1c4;--muted:#b9ad99;--gold:#cca34e}
*{box-sizing:border-box}body{margin:0;padding:24px 4vw 60px;background:radial-gradient(ellipse at top,#342b20,transparent 65%),var(--bg);color:var(--ink);font:15px/1.6 "Noto Serif CJK SC","Songti SC",serif}header{border-bottom:2px solid var(--line);padding-bottom:20px}h1{color:var(--gold);margin:10px 0;font-size:clamp(25px,4vw,40px)}nav{display:flex;flex-wrap:wrap;gap:10px}nav a,.tag,button{border:1px solid var(--gold);border-radius:5px;background:#30291f;color:var(--ink);padding:7px 13px;text-decoration:none}nav a[aria-current]{background:var(--gold);color:#191611;font-weight:bold}header p{color:var(--muted);max-width:900px}h2{color:#e2c792;border-left:4px solid var(--gold);padding-left:12px;margin-top:35px;font-size:22px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,450px),1fr));gap:22px}article{background:var(--panel);border:1px solid var(--line);box-shadow:0 8px 20px #0003;border-radius:7px;overflow:hidden}.shot{display:block;cursor:zoom-in}.shot img{display:block;width:100%;height:auto;aspect-ratio:8/5}.info{padding:15px 18px;border-top:1px solid var(--line)}h3{font-size:19px;margin:10px 0}.info p,small{color:var(--muted);font-size:12px;overflow-wrap:anywhere}.tag{font:12px monospace;padding:3px 7px}dialog{width:98vw;max-width:1600px;max-height:98vh;padding:12px;background:#161c1e;color:var(--ink);border:2px solid var(--gold)}dialog::backdrop{background:#07090beb}.dialogbar{display:flex;align-items:center;justify-content:space-between;gap:12px}dialog img{display:block;max-width:100%;max-height:calc(95vh - 70px);margin:auto;object-fit:contain}button{cursor:pointer;font:inherit}a:focus-visible,button:focus-visible{outline:3px solid #efe1c4;outline-offset:3px}footer{margin-top:32px;color:var(--muted);font-size:12px}
.showcase{display:grid;grid-template-columns:9fr 16fr;gap:22px}
.showcase .shot img{aspect-ratio:auto}
.showcase .info{display:flex;align-items:center;flex-wrap:wrap;justify-content:space-between;gap:5px 16px}
.showcase h3{margin:0}.info a,footer a{color:#e8c97e;text-underline-offset:4px}
.wave-latest video{display:block;width:100%;height:auto;aspect-ratio:8/5;background:#080c0d}.wave-pictures{margin-top:22px}.wave-latest .shot img{aspect-ratio:auto}.wave-latest>p{color:var(--muted)}
@media(max-width:850px){.showcase{grid-template-columns:1fr}}
</style></head><body>''' + navigation('/game-review/') + '''<header>
<h1>Pet Together 宠伴同行</h1>
''' + ('<nav aria-label="画廊目录"><a href="#wave12">Wave 8–12 最新演示</a><a href="#motion">实机录像</a><a href="#casts">27 种伙伴动作</a><a href="#looks">形态对照</a><a href="#panels">交互界面</a><a href="#captures">全部截图</a><a href="#group-3">日常与战斗</a></nav>' if motion else '') + '''
</header>''' + wave12_feature(args.dest) + wave6_links(args.dest) + motion + '<div id="captures"></div>' + hero + f'<h2>{len(report)} 张游戏实拍</h2>' + sections + '''
<dialog id="lightbox" aria-label="截图全屏查看"><div class="dialogbar"><strong id="caption"></strong><button id="fullscreen">全屏</button><button id="close">关闭 ×</button></div><img id="large" alt=""></dialog>
<footer><a href="manifest.json">查看实机截图的拍摄记录</a></footer>
<script>const box=document.querySelector('#lightbox'),large=document.querySelector('#large');for(const link of document.querySelectorAll('.shot'))link.addEventListener('click',e=>{e.preventDefault();large.src=link.href;large.alt=link.dataset.title;document.querySelector('#caption').textContent=link.dataset.title;box.showModal()});document.querySelector('#close').onclick=()=>box.close();document.querySelector('#fullscreen').onclick=()=>{if(box.requestFullscreen)box.requestFullscreen().catch(()=>{})};box.addEventListener('click',e=>{if(e.target===box)box.close()});box.addEventListener('close',()=>{if(document.fullscreenElement)document.exitFullscreen()});</script></body></html>'''
    (args.dest / 'index.html').write_text(page, encoding='utf-8')
    (args.dest / 'manifest.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    for index in range((len(shots)+10)//11):
        group = shots[index * 11:(index + 1) * 11]
        overview([(s[0], files[s[0]]) for s in group], Path(f'/tmp/palcraft_gamereview_v3_qa_{index+1}.webp'))
    print(f'Published {len(report)} audited real-client captures to {args.dest}')


if __name__ == '__main__':
    main()
