"""Deterministic, staged museum portal built from original art and active captures."""
from __future__ import annotations

from dataclasses import dataclass
import ctypes
import hashlib
import html
from html.parser import HTMLParser
import json
import math
import os
from pathlib import Path
import posixpath
import re
import shutil
import tempfile
from urllib.parse import unquote, urlsplit

from PIL import Image
from petanim.catalog import NATIVE_HOUNDS, SIGNATURES, SIGNATURE_FORMS

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'art_raw'
ASSETS = Path(__file__).with_name('game_review_assets')
NAV = (
    ('index.html', '总览'), ('animations.html', '实机动画'),
    ('camp.html', '营地建筑'), ('ui.html', '界面与 HUD'), ('art.html', '原画详情'),
)
TOUR_IDS = tuple(f'cast{i}' for i in range(1, 10))
# Archived painted signatures do not describe what the current router plays.
LIVE_SIGNATURES = SIGNATURES.keys() - NATIVE_HOUNDS - {'beefalo', 'pigman'}
OX_ART = 'pets_hd/beefalo_contract.png'
OX_GUARD = 'pets_hd/beefalo_guard.png'
OX_SHEETS = {OX_ART, OX_GUARD}
SWINE_SHEETS = {'pets_hd/pigman_contract.png', 'pets_hd/pigman_lunar_crest.png', 'pets_hd/pigman_foreman_mane.png'}
OUTFIT_SHEETS = SWINE_SHEETS | {f'pets_hd/{kind}_contract.png' for kind in ('bee','hound')}
OUTFIT_BOARDS = (
    ('pigman', '猪人', '一阶青金双叶，林场领班后梳硬鬃，月光狂猪佩戴月晶额饰。', 1),
    ('bee', '蜜蜂', '双叶小冠、蜂蜡冠、五瓣花冠。正背使用飞行转向姿势。', 1),
    ('hound', '猎犬家族', '四种猎犬与九个进化分支。普通猎犬基础态只换带绳上颌，保留原生眼睛和耳朵。', 3),
)
OX_PACKAGE = ROOT / 'anim/pc_ox_contract.zip'
PILOT_FILES = ('beefalo-contract.webp', 'beefalo-detail.webp')
PILOT_MOVIE = 'beefalo-contract.mp4'
TOUR_STAGES = dict(basic='基础动作', growth='成长', branch='进化分支', variant='特殊变异', skill='代表技能')
VIDEO_NOTES = {
    'logger': '劳作结算 · 行进、砍倒树木并收取原木',
    'chop': '劳作结算 · 击中树干并采收原木',
    'garden': '生活结算 · 检查种花落点、材料与花瓣消耗',
    'haul': '运输结算 · 装载、送达、卸空',
    'farm': '劳作结算 · 播种与农田照料',
    'gather': '劳作结算 · 矿区采集',
    'fish': '劳作结算 · 记录上钩和入仓',
    'guard': '守营实战 · 守卫接敌、蝴蝶避险，战后恢复派工',
    'combat': '战斗结算 · 查看技能命中与伤害',
    'combat-live': '实战叠加演示 · 额外特效不结算伤害',
    'pigman_fx': '特效演示 · 昼夜对照，不是额外可学招式',
    'sleep': '营地生活 · 进食与夜宿',
    'spa': '生活结算 · 温泉休息与恢复',
    'evolve': '进化实录 · 换形与余辉',
    'growth_ui': '详情页实录 · 进化确认与只读招式演示',
    'camp-live': '场景演示 · 营地交互与昼夜灯光',
}
LIVE = (
    dict(id='camp-live', video='wave12-camp-live.mp4', poster='wave12-camp-day.webp',
         title='营地昼夜 · 建筑交互与夜间灯光', tag='昼夜营地 · 建筑交互'),
    dict(id='combat-live', video='wave12-combat-live.mp4', poster='wave12-hud-cooldowns.webp',
         title='三犬围攻 · 额外元素演出样片', tag='实战叠加演出 · 额外特效不参与伤害'),
)
UI = (
    ('wave19-ui-beefalo-base.webp', '皮弗娄牛伙伴档案', '青金叶饰头带，保留原生体态与双角'),
    ('wave19-ui-beefalo-caravan.webp', '商队头牛伙伴档案', '金角环与商队鞍具，空载也能识别职业'),
    ('wave19-ui-beefalo-guard.webp', '铁角护卫伙伴档案', '锻铁冲角与低背甲，卸空保留战帘'),
    ('wave19-ui-hound.webp', '猎犬伙伴档案', '原生四向骨架、粗壮短腿与契约头绳'),
    ('wave18d-ui-rabbit.webp', '兔子伙伴档案', '新手绘伙伴、原始母版待机与底座留白'),
    ('wave12-hud-cooldowns.webp', '三宠常驻战斗 HUD', '真实三槽冷却、状态徽标、血条脉冲'),
    ('wave7d-ui-profile.webp', '动态伙伴详情页', '实时 UIAnim 演示动作与细体技能卡'),
    ('wave12-ui-variants.webp', '物种图鉴与形态记录', '实得印章、未解锁立绘与下一步收集提示'),
    ('wave7d-ui-base.webp', '营地总览卷轴界面', '营地管理与伙伴派工'),
    ('wave7d-ui-hud.webp', '三犬实战同屏 HUD 布局', '伙伴队列与战斗信息'),
)
PLANNING_UI = (
    ('jobs-priority.webp', '自动派工偏好', '优先、空闲时或禁止，逐个岗位保存'),
    ('production-gap.webp', '生产缺口', '区分可取库存、在途货物和已接工单'),
    ('production-orders.webp', '持续补库', '委托按可取余量维持目标，不是再追加一批'),
    ('expedition-preview.webp', '出征装包 · 讨伐两趟', '按选定授权仓与随行驮包试算，确认前不扣料'),
    ('expedition-loaded.webp', '实物装包 · 交接回执', '确认后重新核对已带数量与可退原堆，缺料不补发'),
    ('wall-care.webp', '战后修缮', '演示墙体受损后，仓主用同材质墙段逐次确认修缮'),
)
GROWTH_UI = (
    ('growth-branches.webp', '选一条成长路线', '先看岗位、分支招式和材料，未知立绘不剧透'),
    ('growth-learned.webp', '林场领班 · 顺手补种', '进化后的真实形态与当前预设、技能槽'),
    ('skill-rehearsal.webp', '寒流吐息 · 单招演示', '冰猎犬的原生动作与冰系余辉。演示不消耗技能书'),
    ('collection-clue.webp', '未见闻 · 寻找线索', '点选剪影查询栖息线索，不会增加见闻或点亮印章'),
    ('work-planning.webp', '营地派工', '选择伙伴、工作、区域与收货路线'),
    ('combat-wheel.webp', '按住 V · 选择守点', '按键时锁定地面位置，移动选择方向，不更换守点'),
)
PRIMARY = {
    'pigman': ('forest_foreman', 'pigman_foreman', '林场领班'),
    'hound': ('pack_leader', 'hound_alpha', '群猎头犬'),
    'firehound': ('hearth_chef', 'firehound_chef', '灶火大厨'),
    'icehound': ('frost_inspector', 'icehound_warden', '冰霜巡查员'),
    'bee': ('holy_honey_healer', 'bee_medic', '圣蜜医蜂'),
}
BASE_ART = {
    'frostfirehound': 'frostfire_hound_base', 'shadow_monkey': 'shadow_monkey',
    'moonmoth': 'moonmoth_lunar', 'saladmander': 'saladmander_lunar',
    'cave_bat': 'cave_bat_shadow',
}
ELEMENTS = dict(grass='草木', dark='暗影', shadow='暗影', fire='火焰', ice='冰霜', rock='岩石',
                bolt='雷电', thunder='雷电', lunar='月辉', heal='治愈')
ROLES = dict(chop='伐木', gather='采集', plant='播种', harvest='收获', guard='守卫',
             kindle='生火', extinguish='灭火', cool='冷藏', mine='采矿', tend='园艺',
             smelt='冶炼', haul='运输', heal='治疗', fish='垂钓', support='支援', apiary='养蜂', flower='花艺')
BUILDING_NAMES = dict(furnace='营地熔炉', nursery='孵化巢', spa='暗影温泉',
                      terminal='监工台', terminal_lv1='监工台 Lv.1 / Lv.2',
                      terminal_lv3='监工台 Lv.3 / Lv.4', terminal_lv5='监工台 Lv.5',
                      archive='伙伴收藏柜', crate='猪王贡箱与补给箱', feeder='伙伴食槽',
                      vein='远古矿脉', bed='伙伴睡床', bed_upgraded='升级伙伴睡床', workpost='派工告示牌')
FX_NAMES = dict(bolt='雷霆爆发', burst='元素爆发', fire='火焰爆发', frost='霜冻扩散',
                heal='治愈光芒', ice='寒冰碎晶', lunar='月辉爆发', shadow='暗影爆发',
                slash='斩击弧光', ground='地面法阵', ritual='仪式符文', proj='元素投射物',
                chips='木屑', ember='余烬', petal='花瓣', shards='晶体碎片', spark='电火花',
                splash='水花', shadow_wisp='暗影游丝')
CAMP_FX_NAMES = dict(chimney_smoke='烟囱细烟', chimney_smoke_2='烟囱宽散烟缕', hearth_glow='炉膛微光', water_ripple='平水涟漪',
                     spa_steam='温泉细汽', spa_steam_2='温泉左旋细汽', spa_steam_3='温泉双瓣细汽',
                     cool_mist='低矮冷雾', rune_breath='巢光与符纹呼吸',
                     mineral_glint='矿石微闪', transfer_glint='交接光点', dust_settle='落尘',
                     water_splash='局部水花', work_debris='劳动碎屑', sleep_zzz='睡眠笔触', droplet='水滴')
MISC = (
    ('ui_myth', '手绘元素蜡封与卷轴角花'), ('workshop', '工坊海报'),
    ('spheres', '六类伙伴球'), ('flowers', '花卉原画'), ('gear', '装备原画'), ('bosses', 'Boss 图鉴原画'),
)
MISC_NAMES = {
    'crest_bolt': '雷电蜡封', 'crest_earth': '岩土蜡封', 'crest_shadow': '暗影蜡封',
    'crest_fire': '火焰蜡封', 'crest_lunar': '月辉蜡封', 'crest_heal': '治愈蜡封',
    'crest_ice': '冰霜蜡封', 'scroll_corner': '卷轴角花',
    'pet_together_cover': '宠伴同行 · 工坊封面', 'pet_together_cover_raw': '工坊封面 · 绘制底稿',
    'workshop_banner_4grid': '宠伴同行 · 四格工坊海报',
    'sphere_bait': '诱饵伙伴球', 'sphere_brilliant': '辉煌伙伴球', 'sphere_shadow': '暗影伙伴球',
    'sphere_void': '虚空伙伴球', 'sphere_dusk': '暮色伙伴球', 'sphere_heavy': '沉重伙伴球',
    'daisy': '雏菊', 'sunflower': '向日葵', 'rose': '玫瑰', 'tulip': '郁金香',
    'lily': '百合', 'lavender': '薰衣草', 'bluebell': '风铃草', 'dandelion': '蒲公英',
    'pansy': '三色堇', 'hydrangea': '绣球', 'morning_glory': '牵牛花', 'gypsophila': '满天星',
    'jessamine': '茉莉', 'starflower': '星花', 'spider_lily': '彼岸花', 'moonflower': '月光花',
    'snow_lotus': '雪莲', 'ghost_pipe': '幽灵花',
    'gear_bell': '伙伴铃铛', 'gear_craftsman': '工匠护具', 'gear_clover': '幸运四叶草',
    'gear_dragonscale_collar': '龙鳞项圈', 'gear_fang_badge': '尖牙徽章',
    'gear_shield_collar': '盾牌项圈', 'gear_brilliant_collar': '辉煌项圈',
    'gear_dreadstone_collar': '绝望石项圈', 'gear_lunar_cooler_bag': '月辉冷藏袋',
    'gear_void_fang': '虚空之牙', 'gear_brightshade_blade': '亮茄利刃',
    'gear_beequeen_crown': '蜂王冠冕', 'gear_saddlebag': '伙伴鞍袋',
    'gear_scrap_cog': '废铁齿轮', 'prop_pigking_crate': '猪王贡箱',
    'boss_antlion': '蚁狮', 'boss_armored_bearger': '装甲熊獾', 'boss_bearger': '熊獾',
    'boss_beequeen': '蜂王', 'boss_celestial_champion': '天体英雄',
    'boss_crystal_deerclops': '晶化独眼巨鹿', 'boss_deerclops': '独眼巨鹿',
    'boss_dragonfly': '龙蝇', 'boss_fuelweaver': '远古织影者', 'boss_great_worm': '远古巨虫',
    'boss_ink_blights': '墨影三杰', 'boss_klaus': '克劳斯', 'boss_moosegoose': '麋鹿鹅',
    'boss_nightmare_werepig': '梦魇疯猪', 'boss_possessed_varg': '附身座狼',
    'boss_scrappy_werepig': '废铁疯猪',
}


def esc(value):
    return html.escape(str(value), quote=True)


def relative(page, target):
    return posixpath.relpath(target, posixpath.dirname(page) or '.')


def check_chapters(record):
    chapters = record.get('chapters')
    if chapters is None or chapters == []:
        return
    if not isinstance(chapters, list) or len(record.get('species', [])) != 3:
        raise ValueError(f'Invalid tour lineup: {record["id"]}')
    previous = -1
    for index, chapter in enumerate(chapters):
        if not isinstance(chapter, dict):
            raise ValueError(f'Invalid tour chapter: {record["id"]} #{index + 1}')
        start, title, labels = (chapter.get(key) for key in ('start', 'title', 'labels'))
        if (type(start) not in (float, int) or not math.isfinite(start)
                or (not index and start != 0) or start <= previous
                or start >= record.get('duration', math.inf)
                or chapter.get('kind') not in TOUR_STAGES
                or not isinstance(title, str) or not title.strip()
                or not isinstance(labels, list) or len(labels) != 3
                or not all(isinstance(label, str) and label.strip() for label in labels)):
            raise ValueError(f'Invalid tour chapter: {record["id"]} #{index + 1}')
        previous = start


def species_catalog():
    """Read display metadata without importing builders or executing game code."""
    source = (ROOT / 'scripts/palcraft/species.lua').read_text(encoding='utf-8')
    matches = list(re.finditer(r'^add\("([^"]+)", "([^"]+)", "([^"]+)", [^\n]+?"([a-z_]+)", budget', source, re.M))
    result = {}
    for index, match in enumerate(matches):
        key, name, element, role = match.groups()
        block = source[match.end():matches[index + 1].start() if index + 1 < len(matches) else len(source)]
        forms = dict(re.findall(r'form\("([^"]+)", "([^"]+)"', block))
        result[key] = dict(name=name, element=ELEMENTS[element], role=ROLES.get(role, role), forms=forms)
    if len(result) != 27:
        raise ValueError(f'Expected 27 species, found {len(result)}')
    return result


@dataclass(frozen=True)
class Artwork:
    source: str
    raw: str
    thumb: str
    width: int
    height: int
    sha256: str


class Portal:
    def __init__(self, stage, motion):
        self.stage = stage
        self.species = species_catalog()
        self.art = {}
        self.motion = motion
        self.by_id = {r['id']: r for r in motion}
        self.pilot = (stage / 'pilot' / PILOT_FILES[0]).is_file()
        self.pigman = (stage/'pigman/native.json').is_file()
        self.outfits = (stage/'outfits/outfits.json').is_file()
        evidence = stage / 'motion/capture-evidence.json'
        self.evidence = json.loads(evidence.read_text()) if evidence.exists() else None
        proof = self.evidence or {}
        ox_session = proof.get('tour_retakes', {}).get('cast1', proof)
        digest = ox_session.get('ox_contract')
        self.ox_live = bool(digest and OX_PACKAGE.is_file() and digest == hashlib.sha256(OX_PACKAGE.read_bytes()).hexdigest())
        self.ui = tuple(row for row in UI if self.ox_live or not row[0].startswith('wave19-ui-beefalo-'))
        if 'growth_ui' in self.by_id:
            self.ui = GROWTH_UI + self.ui
        if all((stage/'motion'/name).is_file() for name,_,_ in PLANNING_UI):
            self.ui = PLANNING_UI + self.ui
        self.pets = []
        self.owners = {}
        self.buildings = json.loads((ROOT / 'tools/art/camp-anims.json').read_text())['buildings']
        packs = [pack for item in self.buildings.values() for pack in item['packs']]
        if len(packs) != 16 or len(set(packs)) != 16:
            raise ValueError('Expected 16 distinct building animation packs')

    def export_art(self, only=None):
        for folder in ('pets', 'pets_hd', 'buildings', 'buildings_hd', 'fx', 'camp_fx', *(name for name, _ in MISC)):
            files = sorted((ART / folder).glob('*_painted.png' if folder == 'buildings_hd' else '*.png'))
            if not files:
                raise ValueError(f'No original artwork in {folder}')
            for source in files:
                key = source.relative_to(ART).as_posix()
                if only is not None and key not in only:
                    continue
                if key.startswith('pets_hd/pigman_') and key not in SWINE_SHEETS:
                    continue
                # Keep legacy ox masters and full-body timelines in the source
                # archive. Only the approved accessory sheets belong in this gallery.
                if folder in ('pets', 'pets_hd') and 'beefalo' in source.stem and key not in OX_SHEETS:
                    continue
                raw = 'art/raw/' + key
                target = self.stage / raw
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target)
                digest = hashlib.sha256(source.read_bytes()).hexdigest()
                if hashlib.sha256(target.read_bytes()).hexdigest() != digest:
                    raise ValueError(f'Original copy differs: {key}')
                with Image.open(source) as image:
                    width, height = image.size
                    thumb = raw
                    # Full-size sheets are only loaded lazily on individual detail pages.
                    if folder not in ('pets_hd', 'buildings_hd') or key in OX_SHEETS or key in OUTFIT_SHEETS:
                        thumb = 'art/thumb/' + str(Path(key).with_suffix('.webp'))
                        preview = self.stage / thumb
                        preview.parent.mkdir(parents=True, exist_ok=True)
                        image.thumbnail((480, 360), Image.Resampling.LANCZOS)
                        image.save(preview, 'WEBP', quality=83, method=4)
                self.art[key] = Artwork(key, raw, thumb, width, height, digest)

    def pet_catalog(self):
        for species, info in self.species.items():
            master = Path(OX_ART).stem if species == 'beefalo' else BASE_ART.get(species, species + '_base')
            prefix = 'pigman_base' if species == 'pigman' else species
            self.pets.append(dict(id=species, species=species, name=info['name'], master=master, prefix=prefix, group='base'))
            if species in PRIMARY:
                form, master, name = PRIMARY[species]
                prefix = 'pigman_foreman' if species == 'pigman' else f'evo_{species}_{form}'
                self.pets.append(dict(id=f'{species}_{form}', species=species, name=name, master=master, prefix=prefix, group='flagship'))
        for pet in self.pets:
            self.owners[pet['master']] = pet['species']
        for key in sorted(self.art):
            if not key.startswith('pets/'):
                continue
            stem = Path(key).stem
            if stem in self.owners:
                continue
            alias = stem.removesuffix('_shiny')
            if alias in self.owners:
                self.owners[stem] = self.owners[alias]
                continue
            candidate = stem.removeprefix('evo_').removeprefix('shiny_')
            species = next((s for s in sorted(self.species, key=len, reverse=True)
                            if candidate == s or candidate.startswith(s + '_')), None)
            if not species:
                raise ValueError(f'Unassigned companion original: {key}')
            self.owners[stem] = species
        sheets = {key for pet in self.pets for key in self.pet_sheets(pet)} | OX_SHEETS | OUTFIT_SHEETS
        expected = {key for key in self.art if key.startswith('pets_hd/')}
        if len(self.pets) != len(self.species) + len(PRIMARY) or sheets != expected:
            raise ValueError(f'Companion sheet coverage mismatch: {expected ^ sheets}')

    def pet_sheets(self, pet):
        prefix = 'pets_hd/' + pet['prefix'] + '_'

        def order(key):
            action = Path(key).stem[len(pet['prefix']) + 1:]
            priority = {'walk': 0, 'coat': 0, 'skill': 1, 'states': 3, 'chop': 4}.get(action, 2)
            return priority, key

        return sorted((key for key in self.art if key.startswith(prefix) and key not in OX_SHEETS
                       and key not in OUTFIT_SHEETS), key=order)

    def pet_title(self, stem):
        pet = next((p for p in self.pets if p['master'] == stem), None)
        if pet:
            return pet['name']
        species = self.owners[stem]
        if stem.startswith('shiny_') or stem.endswith('_shiny'):
            original = next((p['name'] for p in self.pets if p['master'] == stem.removesuffix('_shiny')), self.species[species]['name'])
            return original + ' · 特殊变异'
        form = stem.removeprefix('evo_' + species + '_')
        return self.species[species]['forms'].get(form, self.species[species]['name'] + ' · 进化立绘')

    def image(self, page, art, title, *, large=False):
        raw = esc(relative(page, art.raw))
        src = raw if large else esc(relative(page, art.thumb))
        if art.source in OX_SHEETS or art.source in OUTFIT_SHEETS:
            raw += '?v=' + art.sha256[:12]
            src += '?v=' + art.sha256[:12]
        return (f'<a class="original checker" href="{raw}" data-lightbox data-title="{esc(title)}" '
                f'data-width="{art.width}" data-height="{art.height}"><img src="{src}" '
                f'width="{art.width}" height="{art.height}" loading="lazy" decoding="async" alt="{esc(title)}"></a>')

    def art_card(self, page, key, title, note='', *, large=False):
        art = self.art[key]
        download = relative(page, art.raw) + ('?v=' + art.sha256[:12] if key in OX_SHEETS | OUTFIT_SHEETS else '')
        return (f'<article class="card artwork{" large-art" if large else ""}">{self.image(page, art, title, large=large)}'
                f'<div class="info"><h3>{esc(title)}</h3><p>{esc(note)}</p><div class="meta">PNG 原图 · '
                f'{art.width} × {art.height}</div><a class="download" href="{esc(download)}" '
                'download>下载 PNG 原图 ↗</a></div></article>')

    def capture(self, page, filename, title, note=''):
        target = 'motion/' + filename
        with Image.open(self.stage / target) as image:
            width, height = image.size
        versioned = target+'?v='+hashlib.sha256((self.stage/target).read_bytes()).hexdigest()[:12]
        art = Artwork(target, versioned, versioned, width, height, '')
        return (f'<article class="card capture" id="shot-{esc(Path(filename).stem)}">{self.image(page, art, title)}<div class="info"><h3>{esc(title)}</h3>'
                f'<p>{esc(note)}</p><div class="meta">{width} × {height} · 实机截图</div>'
                f'<a class="download" href="{esc(relative(page, versioned))}" download>下载截图原图 ↗</a></div></article>')

    def media_url(self, page, filename):
        asset = 'motion/' + filename
        return relative(page, asset) + '?v=' + hashlib.sha256((self.stage / asset).read_bytes()).hexdigest()[:12]

    def video(self, page, record):
        title = record['title']
        species = ' / '.join(self.species[s]['name'] for s in record.get('species', []))
        tag = species or record.get('tag', '实机动作 · ' + record['id'])
        src, poster = (esc(self.media_url(page, record[field])) for field in ('video', 'poster'))
        note = VIDEO_NOTES.get(record['id'], '静音实机录像 · 可循环播放')
        if record['id'] == 'haul':
            note = '商队头牛 · ' + note
        return (f'<article class="card video-card" id="play-{esc(record["id"])}"><video src="{src}" poster="{poster}" controls muted loop playsinline '
                f'preload="none" aria-label="{esc(title)}"></video><div class="info"><div class="eyebrow">{esc(tag)}</div>'
                f'<h3>{esc(title)}</h3><p>{esc(note)}</p><a class="download" href="{src}" download>'
                '下载 MP4 ↗</a></div></article>')

    def tour(self):
        """One player, shared by both top-level pages. No video URLs in preload links."""
        reels, positions, roster, options, direct = [], [], [], [], []
        covered = set()
        for number, key in enumerate(TOUR_IDS, 1):
            record = self.by_id[key]
            ids = record.get('species', [])
            if len(ids) != 3 or any(s not in self.species for s in ids):
                raise ValueError(f'Expected three known companions in {key}: {ids}')
            covered.update(ids)
            positions.append(f'<span class="tour-anchor" id="play-{key}"></span>')
            pets, links, choices = [], [], []
            for sid in ids:
                name = self.species[sid]['name']
                if sid == 'beefalo':
                    thumb = self.art[OX_ART].thumb + '?v=' + self.art[OX_ART].sha256[:12]
                else:
                    thumb = self.art['pets/' + BASE_ART.get(sid, sid + '_base') + '.png'].thumb
                pets.append(dict(id=sid, name=name, thumb=thumb))
                positions.append(f'<span class="tour-anchor" id="tour-{esc(sid)}"></span>')
                links.append(f'<a href="#tour-{esc(sid)}" data-tour-pet="{esc(sid)}">{esc(name)}</a>')
                choices.append(f'<option value="{esc(sid)}">{esc(name)}</option>')
            title = ' / '.join(p['name'] for p in pets)
            url, poster = (self.media_url('index.html', record[field]) for field in ('video', 'poster'))
            chapters = record.get('chapters') or []
            historical = 'beefalo' in ids and not self.ox_live
            reels.append(dict(id=key, title=title, url=url, poster=poster, pets=pets, chapters=chapters, historical=historical))
            roster.append(f'<li><span>{number:02}</span>{"".join(links)}</li>')
            options.append(f'<optgroup label="第 {number} 组">{"".join(choices)}</optgroup>')
            direct.append(f'<li><a href="{esc(url)}">{number:02} · {esc(title)}</a></li>')
        if covered != set(self.species):
            raise ValueError(f'Missing companions in action tour: {sorted(set(self.species) - covered)}')

        first = reels[0]
        labels = first['chapters'][0]['labels'] if first['chapters'] else [p['name'] for p in first['pets']]
        seats = ''.join(
            f'<a class="tour-seat" href="art/pet/{p["id"]}.html">'
            f'<img src="{esc(p["thumb"])}" alt="" width="44" height="44" decoding="async">'
            f'<span><b>{place} · {esc(p["name"])}</b><span>{esc(label)}</span></span></a>'
            for place, p, label in zip(('左', '中', '右'), first['pets'], labels))
        shortcuts = ''.join(f'<button type="button" data-tour-kind="{kind}">{label}</button>'
                            for kind, label in TOUR_STAGES.items())
        payload = json.dumps(reels, ensure_ascii=False, separators=(',', ':')).replace('<', r'\u003c')
        return f'''<section id="lineups" class="tour" aria-label="27 种伙伴全动作实机巡礼">
{''.join(positions)}
<script type="application/json" id="tour-reels">{payload}</script>
<div class="tour-stage">
  <div class="tour-head">
    <span class="tour-number" data-tour-number>01 / 09</span>
    <h2 data-tour-title>{esc(first['chapters'][0]['title'] if first['chapters'] else '基础动作')}</h2>
    <select class="tour-mobile" aria-label="选择巡礼伙伴">{''.join(options)}</select>
    <a class="tour-download" href="{esc(first['url'])}" download>下载 MP4</a>
  </div>
  <video id="tour-player" src="{esc(first['url'])}" poster="{esc(first['poster'])}"
    controls muted playsinline loop preload="none" aria-label="{esc(first['title'])}" aria-describedby="tour-context"></video>
  <div class="tour-readout" aria-label="画面从左至右，点名字查看原画" aria-live="polite">{seats}</div>
  <div class="tour-scrub" hidden>
    <div class="tour-kinds" role="group" aria-label="按阶段跳转">{shortcuts}</div>
    <div class="tour-chapters">
      <button type="button" data-tour-step="-1" aria-label="上一章">←</button>
      <select aria-label="跳转到指定章节"></select>
      <button type="button" data-tour-step="1" aria-label="下一章">→</button>
      <a class="tour-share" href="?chapter=1#tour-{esc(first['pets'][0]['id'])}">本章链接</a>
    </div>
  </div>
  <p id="tour-context">{"第一组含旧版牛，仅作历史记录。" if first['historical'] else "实机动作演示，画面与下方名字从左到右对应。"}</p>
</div>
<aside class="tour-roster" aria-label="按伙伴名字选片">
  <div class="tour-search"><label for="tour-search">伙伴索引</label>
    <input id="tour-search" type="search" placeholder="搜索 27 种伙伴" autocomplete="off" aria-controls="tour-list"></div>
  <ol id="tour-list">{''.join(roster)}</ol>
  <p class="tour-empty" hidden role="status">没找到这个名字，试试输入“牛”或“猎犬”。</p>
  <p class="tour-hint">每组三位，点名字切换录像。点画面下的伙伴看原画。</p>
</aside>
<div class="tour-foot"><span>巡礼展示动作与招式，不代表伤害或产出结算。</span>
  <a href="animations.html#play-combat">看战斗命中 →</a><a href="animations.html#daily">看劳作实收 →</a>
</div>
<noscript>直接播放各组实机录像：<ol>{''.join(direct)}</ol></noscript>
</section>'''

    def page(self, path, title, intro, body, *, active='art.html', crumbs=(), parent=None, back='返回上一级', tools='', tour=False):
        links = NAV[:1] + (('pilot.html', '皮弗娄牛'),) + NAV[1:] if self.pilot else NAV
        if self.pigman:
            links = links[:1] + (('pigman/index.html', '猪人'),) + links[1:]
        nav = ''.join(f'<a href="{esc(relative(path, url))}"' + (' aria-current="page"' if url == active else '') +
                      f'>{label}</a>' for url, label in links)
        trail = [('index.html', '总览'), *crumbs]
        breadcrumb = ''.join(f'<li><a href="{esc(relative(path, url))}">{esc(label)}</a></li>' for url, label in trail)
        breadcrumb += f'<li aria-current="page">{esc(title)}</li>'
        hierarchy = ''
        if parent:
            hierarchy = (f'<nav class="breadcrumbs" aria-label="面包屑"><ol>{breadcrumb}</ol></nav>'
                         f'<div class="return-bar"><a class="button back" href="{esc(relative(path, parent))}">← {esc(back)}</a>'
                         f'<a class="quiet" href="{esc(relative(path, "index.html"))}">返回总览</a>{tools}</div>')
        css, js = (esc(relative(path, 'assets/' + name) + '?v=' + hashlib.sha256((ASSETS / name).read_bytes()).hexdigest()[:12])
                   for name in ('gallery.css', 'gallery.js'))
        proof_link = (f'<a href="{esc(relative(path, "motion/capture-evidence.json"))}">查看静音采集与冷却验证记录</a>'
                      if self.evidence else '')
        document = f'''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="description" content="{esc(intro)}">
<title>{esc(title)} · 宠伴同行原画馆</title><link rel="stylesheet" href="{css}"><script src="{js}" defer></script></head>
<body><a class="skip" href="#content">跳至内容</a><header class="site-header"><div class="header-inner">
<a class="brand" href="{esc(relative(path, 'index.html'))}"><span class="brand-mark" aria-hidden="true">伴</span>
<span>宠伴同行 Pal-Craft <small>· 实机与原画馆</small></span></a><nav class="primary" aria-label="主导航">{nav}</nav></div></header>
<main id="content" class="{'tour-page' if tour else 'archive-page'}">{hierarchy}<div class="page-heading"><p class="eyebrow">PAL-CRAFT / THE WOODCUT ARCHIVE</p>
<h1>{esc(title)}</h1><p class="intro">{esc(intro)}</p></div>{body}</main>
<footer><span>宠伴同行 · 手绘木刻档案</span><p>逐张收录原始画稿，保留绘制尺寸与透明通道。点击图像可全屏查看、1:1 放大与下载。</p>
<small>实录来自独立存档的静音客户端。离线合成只展示部件、朝向与运动，不证明命中或物资结算。</small>
<a href="{esc(relative(path, 'assets/catalog.json'))}">查看馆藏目录与原图尺寸</a>{proof_link}</footer>
<dialog id="lightbox" aria-labelledby="lightbox-title"><div class="lightbox-bar"><div><strong id="lightbox-title"></strong>
<span id="lightbox-meta" aria-live="polite"></span></div><button type="button" id="lightbox-close" autofocus>关闭 ×</button></div>
<div class="lightbox-stage checker"><img id="lightbox-image" alt=""></div><div class="lightbox-controls">
<button type="button" id="lightbox-prev">← 上一张</button><button type="button" id="lightbox-zoom" aria-pressed="false">1:1 原图</button>
<a id="lightbox-download" class="button" download>下载原图 ↗</a><button type="button" id="lightbox-next">下一张 →</button></div>
<p class="lightbox-hint">← → 切换 · Esc 返回 · 原图模式下可滚动查看</p></dialog></body></html>
'''
        dest = self.stage / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(document, encoding='utf-8')

    @staticmethod
    def section(anchor, title, description, cards, layout='grid'):
        return (f'<section id="{anchor}"><div class="section-heading"><h2>{title}</h2><p>{description}</p></div>'
                f'<div class="{layout}">{"".join(cards)}</div></section>')

    def counts(self):
        return dict(videos=sum(r['id'] != 'haul' or self.ox_live for r in self.motion) + len(LIVE),
                    ui_captures=len(self.ui),
                    camp_captures=2, companions=len(self.pets), buildings=16,
                    signature_groups=len(LIVE_SIGNATURES),
                    pets=sum(key.startswith(('pets/', 'pets_hd/')) for key in self.art),
                    buildings_art=sum(key.startswith(('buildings/', 'buildings_hd/')) for key in self.art),
                    fx=sum(key.startswith(('fx/', 'camp_fx/')) for key in self.art),
                    misc=sum(key.split('/')[0] in {folder for folder, _ in MISC} for key in self.art),
                    originals=len(self.art))

    def entrance_card(self, page, target, key, number, title, text, count):
        art = self.art[key]
        return (f'<a class="card entrance" href="{esc(relative(page, target))}"><div class="entrance-art checker">'
                f'<img src="{esc(relative(page, art.thumb))}" width="{art.width}" height="{art.height}" '
                f'alt="{esc(title)}" loading="lazy"></div><div class="info"><span class="eyebrow">馆藏 {number} / {count}</span>'
                f'<h2>{title} <span aria-hidden="true">↗</span></h2><p>{text}</p><span class="enter-label">进入展馆 →</span></div></a>')

    def pilot_url(self, name):
        return f'pilot/{name}?v=' + hashlib.sha256((self.stage / 'pilot' / name).read_bytes()).hexdigest()[:12]

    def ox_spotlight(self):
        if not self.pilot:
            return ''
        links = [('beefalo', '三态与负载'), ('detail', '进化剪影')]
        if (self.stage / 'pilot' / PILOT_MOVIE).is_file():
            links.insert(0, ('motion', '播放动作'))
        shortcuts = ''.join(f'<a class="button" href="pilot.html#{key}">{text}</a>' for key, text in links)
        return (f'<aside class="ox-feature" aria-label="皮弗娄牛离线预览">'
                f'<a class="ox-cover" href="pilot.html#detail"><img src="{self.pilot_url(PILOT_FILES[1])}" '
                'alt="查看皮弗娄牛的三态特写与去鞍剪影" decoding="async"></a>'
                '<div><span class="eyebrow">离线合成 · 皮弗娄牛</span>'
                '<h2>商队头牛与铁角护卫</h2>'
                '<p>一边是金环弯角与旅行卷包，一边是锻铁冲角与贴背重甲。卸下货物，看看两条分支各自保留了什么。</p>'
                f'<div class="ox-links">{shortcuts}</div></div></aside>')

    def pigman_page(self):
        path = 'pigman/index.html'
        folder = self.stage / 'pigman'

        def plate(key):
            png, thumb = f'{key}.png', f'{key}.webp'
            digest = hashlib.sha256((folder/png).read_bytes()).hexdigest()
            with Image.open(folder/png) as im:
                if im.format != 'PNG':
                    raise ValueError(f'Invalid native preview: {png}')
                width, height = im.size
            with Image.open(folder/thumb) as im:
                if im.format != 'WEBP' or (folder/thumb).stat().st_size >= 120000:
                    raise ValueError(f'Invalid native thumbnail: {thumb}')
            version = '?v='+digest[:12]
            return Artwork(key, 'pigman/'+png+version, 'pigman/'+thumb+version, width, height, digest)

        whole = plate('native')
        board = (f'<article class="card large-art">{self.image(path, whole, "猪人三态 · 原生姿势对照")}</article>'
                 f'<div class="ox-links"><a class="button" href="{relative(path, whole.raw)}" download>下载对照图 · PNG</a>'
                 '<a class="button" href="#forms">查看单体细节 ↓</a></div>')
        forms = (
            ('base', '收服伙伴', '原版猪人体态，暖金和青绿双叶系在一侧耳根。'),
            ('forest_foreman', '林场领班', '耳根保留一金一绿双叶，额上长出向后梳的硬鬃。沿用原生双臂与步态。'),
            ('moon_pig', '月光狂猪', '沿用疯猪的弯肘与獠牙，保留银蓝毛色和月晶额饰。颜色按档案页近似显示。'),
        )
        cards = []
        for key, title, note in forms:
            art = plate(key)
            detail = f'pigman/{key}.html'
            cards.append(f'<article class="card">{self.image(path, art, title)}'
                         f'<div class="info"><h3><a href="{key}.html">{title}</a></h3><p>{note}</p>'
                         f'<a class="download" href="{key}.html">查看六种姿势 →</a></div></article>')
            self.page(detail, title + ' · 原生姿势', note + ' 离线合成，非实机录像。',
                      f'<article class="card single">{self.image(detail, art, title, large=True)}</article>',
                      active=path, parent=path, crumbs=((path, '猪人三态'),), back='三态对照',
                      tools=f'<a class="button" href="{relative(detail, art.raw)}" download>下载单体对照图</a>')
        body = self.section('native', '三态原生基底', '林场领班的鬃毛与编绳共用一个挂点，三态均为空手作业。',
                            [board], 'single')
        body += self.section('forms', '单体细节', '点击图片可按原始尺寸放大，左右切换形态。', cards, 'grid art-grid')
        title, intro = '猪人 · 林场领班与青金双叶', '按当前饰件包离线合成，非实机录像。'
        close = plate('ear-knot')
        body = self.section('headbands', '三向佩戴与出力', '同一侧耳根的金绿双叶，转身后仍系在同一只耳边。',
            [f'<article class="card single">{self.image(path,close,title)}</article>'
             f'<div class="ox-links"><a class="button" href="{relative(path,close.raw)}" download>下载特写 PNG</a>'
             '<a class="button" href="#native">查看三态预览 ↓</a></div>'], 'single') + body
        mane = plate('mane')
        body = self.section('mane','林场领班 · 后梳硬鬃','正侧背、跑动与空手出力，点击图片放大。',
            [f'<article class="card single">{self.image(path,mane,"林场领班 · 硬鬃特写")}</article>'
             '<div class="ox-links"><a class="button" href="../animations.html#play-chop">实机伐木</a>'
             '<a class="button" href="../animations.html#tour-pigman">成长巡礼</a>'
             '<a class="button" href="#native">三态对照</a></div>'], 'single') + body
        self.page(path, title, intro, body, active=path, parent='index.html', back='画廊总览')

    def outfit_page(self):
        path = 'outfits.html'
        links = ''.join(f'<a href="#{kind}">{title}</a>' for kind,title,_,_ in OUTFIT_BOARDS)
        body = f'<nav class="tabs">{links}<a href="animations.html">实机巡礼</a></nav>'
        for kind,title,note,n in OUTFIT_BOARDS:
            cards = []
            for i in range(n):
                filename = f'outfits/{kind}{i}.webp'
                source = self.stage/filename
                url = filename+'?v='+hashlib.sha256(source.read_bytes()).hexdigest()[:12]
                with Image.open(source) as img:
                    art = Artwork(filename,url,url,img.width,img.height,'')
                cards.append(f'<article class="card">{self.image(path,art,title)}</article>')
            body += self.section(kind,title,note,cards,'single')
            link = ('<a class="button" href="pigman/index.html">三向特写</a>' if kind == 'pigman' and self.pigman
                    else f'<a class="button" href="animations.html#tour-{kind}">实机巡礼</a>')
            body += (f'<div class="ox-links">{link}'
                     f'<a class="button" href="art/pet/{kind}.html#contract">部件原画</a></div>')
        self.page(path,'契约与进化 · 19 种外观','原生动作与原创部件离线合成。单格按可见范围取景，不能据此比较实际体型。',
                  body,parent='index.html',back='返回总览')

    def pilot_page(self):
        path = 'pilot.html'
        views = (
            ('beefalo', PILOT_FILES[0], '三形态与载货变化',
             '商队头牛用旅行鞍，铁角护卫在背甲上加小捆。两者卸空后都只去掉货物。'),
            ('detail', PILOT_FILES[1], '三态特写与进化剪影',
             '同一行走姿势，下排为便于比较角形和头鬃，临时隐藏旅行鞍和背甲。'),
        )
        tabs = []
        content = []
        if (self.stage / 'pilot' / PILOT_MOVIE).is_file():
            video = self.pilot_url(PILOT_MOVIE)
            tabs.append('<a href="#motion">动作预览</a>')
            content.append(self.section('motion', '动作预览', '本地读取原生动作与项目部件合成，不是客户端录屏。', [
                f'<article class="card ox-video"><video src="{video}" controls muted playsinline loop '
                f'preload="metadata" aria-label="牛的动作预览"></video>'
                f'<a class="download" href="{video}" download>下载离线视频 ↗</a></article>'], 'single'))
        for key, name, title, note in views:
            tabs.append(f'<a href="#{key}">{title}</a>')
            url = self.pilot_url(name)
            with Image.open(self.stage / 'pilot' / name) as img:
                width, height = img.size
            tile = Artwork(name, url, url, width, height, '')
            content.append(self.section(key, title, note, [
                f'<article class="card">{self.image(path, tile, title)}</article>'], 'single'))
        tabs.append('<a href="art/pet/beefalo.html#sheets">分支原画</a>')
        if self.ox_live:
            tabs.extend(('<a href="ui.html#shot-wave19-ui-beefalo-guard">护卫档案</a>',
                         '<a href="animations.html#tour-beefalo">实机巡礼</a>',
                         '<a href="animations.html#play-haul">实机搬运</a>'))
        nav = '<nav class="tabs" aria-label="牛的预览项目">' + ''.join(tabs) + '</nav>'
        self.page(path, '皮弗娄牛 · 离线预览', '原生六向动作与局部换件。此处只看外观，不代表真实位移、碰撞或入仓结算。',
                  nav + ''.join(content), active=path, parent='index.html', back='返回总览')

    def pigman_notice(self):
        if not self.pigman:
            return ''
        manifest = json.loads((self.stage/'pigman/native.json').read_text())
        if swine_digest(self.evidence or {}) == manifest['contract']:
            return ('<p id="swine-version" class="intro">猪人 · 领班后梳硬鬃与原生空手动作 '
                    '<a class="button" href="animations.html#play-logger">看走跑与伐木</a>'
                    '<a class="button" href="pigman/index.html">看三向细节</a></p>')
        return ('<p id="swine-version" class="intro">录像中的猪人为旧版，当前版本使用原生空手动作。'
                '<a class="button" href="pigman/index.html">查看 F 版青金双叶与三态 →</a></p>')

    def main_pages(self):
        count = self.counts()
        path = 'index.html'
        tour = self.tour()
        intro = ('九组同场实录 · 从基础动作、成长和分支，到特殊变异与代表招式。'
                 if all(self.by_id[key].get('chapters') for key in TOUR_IDS)
                 else '九组同场实录 · 按伙伴名字选片，查看走跑、劳作和休息等动作。')
        if not self.ox_live:
            intro += ' 第一组含旧版牛，仅作历史记录。'
        growth = [self.by_id[k] for k in ('evolve','growth_ui') if k in self.by_id]
        picks = [*growth, *LIVE] if 'growth_ui' in self.by_id else LIVE
        featured = self.section('featured', '实机精选', '从分支选择与招式领悟，到营地晨昏和实战。',
                                [self.video(path, item) for item in picks], 'grid two')
        entrances = [
            ('animations.html', 'pets/pigman_foreman.png', '实机动画与战斗',
             '招牌战斗、劳作日常，27 物种全动作录像。', f'{count["videos"] - 1} 段视频'),
            ('camp.html', 'buildings/camp_furnace.png', '营地建筑与交互',
             '白昼与夜间灯光对比，16 栋建筑定基座动画。', '19 项展品'),
            ('ui.html', 'ui_myth/crest_lunar.png', '界面与实时 HUD',
             '三宠冷却 HUD、动态伙伴详情、特殊变异图鉴与繁育。', f'{count["ui_captures"]} 张实拍'),
            ('art.html', 'pets/rook_base.png', '原画画廊（逐张原图）',
             '按伙伴、建筑、特效和界面分类，逐张查看独立高清原图。', f'{count["originals"]} 张 PNG 原图'),
        ]
        categories = self.section('collections', '分类浏览', '实机、界面与原画分开查看。',
                                  [self.entrance_card(path, target, key, f'{i:02}', title, text, amount)
                                   for i, (target, key, title, text, amount) in enumerate(entrances, 1)], 'grid two')
        outfits = ('<div class="ox-links"><a class="button" href="outfits.html">猪人、蜜蜂与猎犬 · 19 种外观对照 →</a></div>'
                   if self.outfits else '')
        self.page(path, '27 种伙伴全动作实机巡礼', intro,
                  self.pigman_notice() + outfits + self.ox_spotlight() + tour + featured + categories, active=path, tour=True)
        path = 'animations.html'
        groups = [
            ('growth', '进化与学招', '世界换形与详情页分开看，演示不会替换招式', growth),
            ('flagship', '伐木与协同战斗', '真实劳作、实战与独立的昼夜特效样片',
             [*(self.by_id[k] for k in ('logger','chop','combat','pigman_fx')), LIVE[1]]),
            ('daily', '营地日常与劳作', '农田、池塘、花圃、采矿与夜宿',
             [r for r in self.motion if r['id'] not in ('pigman_fx', 'logger', 'chop', 'combat', 'evolve','growth_ui', *TOUR_IDS)
              and (r['id'] != 'haul' or self.ox_live)]),
        ]
        tabs = '<nav class="tabs" aria-label="录像分类"><a href="#lineups">全动作巡礼</a>' + ''.join(
            f'<a href="#{anchor}">{title}</a>' for anchor, title, _, _ in groups) + '</nav>'
        body = tabs + tour + ''.join(self.section(anchor, title, f'{description} · {len(records)} 段录像',
                                            [self.video(path, r) for r in records], 'grid two')
                               for anchor, title, description, records in groups)
        self.page(path, '实机动画与战斗', intro, self.pigman_notice()+body, active=path, parent='index.html', back='返回总览', tour=True)
        path = 'camp.html'
        body = self.section('camp-live', '营地昼夜实机视频', '建筑交互与夜间灯光', [self.video(path, LIVE[0])], 'single')
        body += self.section('day-night', '昼夜客户端灯光实拍对比', '点击任意实拍，全屏对照原图。', [
            self.capture(path, 'wave12-camp-day.webp', '白昼营地', '日光下的建筑、伙伴与工作区域'),
            self.capture(path, 'wave12-camp-night.webp', '夜间营地', '夜间灯光、建筑局部亮光与花卉')], 'grid two')
        cards = []
        for key, item in self.buildings.items():
            for pack in item['packs']:
                ident, name = self.building_identity(key, pack)
                cards.append(self.building_link(path, ident, item, name))
        body += self.section('buildings', '16 栋定基座建筑', '地基保持固定，只有局部部件进入循环。点击建筑查看独立立绘与手绘动画原图。', cards, 'grid portraits')
        body += '<p><a class="button" href="art/buildings.html">查看全部建筑原画原图 →</a></p>'
        self.page(path, '营地建筑与交互', '昼夜灯光与营地日常，连接每一栋建筑的独立原画详情。', body,
                  active=path, parent='index.html', back='返回总览')
        path = 'ui.html'
        body = self.section('learning', '进化与学招', '点击播放查看确认、换形和技能预览。',
                            [self.video(path, item) for item in growth], 'grid two')
        body += self.section('captures', '界面与实时 HUD', f'{len(self.ui)} 张原始实拍，可放大查看、前后切换与下载。',
                             [self.capture(path, filename, title, note) for filename, title, note in self.ui], 'grid two')
        self.page(path, '界面与 HUD', '三宠冷却、伙伴档案、物种图鉴与卷轴营地，一张张看清。', body,
                  active=path, parent='index.html', back='返回总览')
        path = 'art.html'
        albums = [
            ('pets', 'pets/pigman_base.png', '伙伴原画与逐帧原图',
             '查看皮弗娄牛的两张分支合表，以及其他伙伴的立绘、技能与动作原图。', count['pets']),
            ('buildings', 'buildings/camp_archive.png', '营地建筑原画',
             '12 张独立建筑立绘与 13 张局部动画手绘帧表；补给箱立绘另见装备馆。', count['buildings_art']),
            ('fx', 'fx/fire.png', '技能特效与元素原画',
             '元素爆发、斩击弧光、地面法阵、仪式、投射物与散射粒子，逐张陈列。', count['fx']),
            ('misc', 'workshop/pet_together_cover.png', '界面蜡封、工坊海报与球体 / 花卉原画',
             '界面、海报、伙伴球、花卉、装备与 Boss 图鉴原画。', count['misc']),
        ]
        body = self.section('albums', '原画馆藏目录', f'{count["originals"]} 张独立全分辨率 PNG · 原样保留透明通道',
                            [self.entrance_card(path, f'art/{key}.html', thumb, f'{i:02}', title, note, f'{amount} 张原图')
                             for i, (key, thumb, title, note, amount) in enumerate(albums, 1)], 'grid two')
        self.page(path, '原画详情', '按类别进入。每幅立绘和每张手绘帧表都有独立原图、尺寸与 PNG 下载入口。',
                  body, parent='index.html', back='返回总览')

    @staticmethod
    def building_identity(key, pack):
        if key.startswith('terminal_'):
            ident = pack.removeprefix('pc_dark_')
            name = '监工台' + (f' Lv.{ident[-1]}' if '_lv' in ident else ' · 基础型')
            return ident, name
        return key, BUILDING_NAMES[key]

    def building_link(self, page, ident, item, name):
        art = self.art[item['master']]
        return (f'<a class="card portrait" href="{esc(relative(page, f"art/building/{ident}.html"))}">'
                f'<div class="checker"><img src="{esc(relative(page, art.thumb))}" width="{art.width}" height="{art.height}" '
                f'alt="{esc(name)}" loading="lazy"></div><div class="info"><h3>{esc(name)}</h3>'
                f'<p>12 帧局部循环 · {item["fps"]} FPS</p><span class="badge">固定地基 · 手绘局部动画</span>'
                '<p class="enter-label">查看建筑原画 →</p></div></a>')

    def swine_art_page(self, page, pet, neighbors):
        body = self.section('contract', '契约与进化部件', '只替换头饰，身体、双臂和步态均沿用原生动作。', [
            self.art_card(page, 'pets_hd/pigman_contract.png', 'F 版青金双叶耳结',
                          '上格正面，下格背面。侧面直接取自收服伙伴原稿。', large=True),
            self.art_card(page, 'pets_hd/pigman_foreman_mane.png', '林场领班 · 后梳硬鬃',
                          '正面、侧面、背面。组装时沿用一阶双叶编绳。', large=True),
            self.art_card(page, 'pets_hd/pigman_lunar_crest.png', '月光狂猪 · 月晶额饰',
                          '正面、侧面、背面。', large=True)], 'single')
        if self.pigman:
            body += '<a class="button" href="../../pigman/index.html">查看三向佩戴与三态预览</a>'
        body += self.section('master', '耳结来源', '只采用耳侧的金绿双叶，不用立绘替换身体。',
                             [self.art_card(page, 'pets/pigman_base.png', '契约伙伴原稿', large=True)], 'single master')
        self.page(page, pet['name'], '原生动作 · 空手作业', body,
                  crumbs=(('art.html','原画详情'), ('art/pets.html','伙伴原画')),
                  parent='art/pets.html', back='返回伙伴原画', tools=neighbors)

    def pet_pages(self):
        page = 'art/pets.html'
        cards = []
        portraits = sorted(k for k in self.art if k.startswith('pets/'))
        for key in [OX_ART, *portraits]:
            stem, art = Path(key).stem, self.art[key]
            title = self.pet_title(stem)
            pet = next((p for p in self.pets if p['master'] == stem), None)
            species = self.owners[stem]
            info = self.species[species]
            group = pet['group'] if pet else 'other'
            signature = bool(pet and species in LIVE_SIGNATURES and (
                pet['group'] == 'base' or pet['id'] == species + '_' + SIGNATURE_FORMS.get(species, '')))
            tags = group + (' signature' if signature else '')
            target = f'pet/{pet["id"]}.html' if pet else relative(page, art.raw)
            attrs = '' if pet else f' data-lightbox data-title="{esc(title)}" data-width="{art.width}" data-height="{art.height}"'
            thumb = relative(page, art.thumb) + ('?v=' + art.sha256[:12] if key == OX_ART else '')
            badge = '契约、商队与盾卫 · 两张合表' if key == OX_ART else '原始手绘立绘'
            cards.append(f'<article class="card portrait" data-pet-tags="{tags}"><a class="portrait-link" href="{target}"{attrs}>'
                         f'<div class="checker"><img src="{esc(thumb)}" width="{art.width}" height="{art.height}" '
                         f'loading="lazy" alt="{esc(title)}"></div><div class="info"><h3>{esc(title)}</h3>'
                         f'<p>{esc(info["element"])} / {esc(info["role"])}</p><span class="badge">{badge}</span>'
                         + ('<span class="badge">原版四向动作 · 专属皮肤</span>' if species in NATIVE_HOUNDS else '')
                         + ('<span class="badge">40 FPS 招牌</span>' if signature else '') + '</div></a>'
                         + (f'<a class="related" href="pet/{species}.html">查看所属伙伴与逐帧原图 →</a>' if not pet else '')
                         + '</article>')
        filters = '<div class="filters" role="group" aria-label="伙伴原画筛选">' + ''.join(
            f'<button type="button" data-pet-filter="{key}" aria-pressed="{"true" if key == "all" else "false"}">{label}</button>'
            for key, label in (('all', '全部'), ('base', '基础伙伴'), ('flagship', '进化伙伴'),
                               ('signature', '有 40 FPS 招牌'), ('other', '其他进化与特殊变异原画'))
        ) + f'</div><p class="filter-status" aria-live="polite">{len(cards)} 张图 · {len(self.pets)} 个独立详情页</p>'
        self.page(page, '伙伴原画', '牛的部件和其余伙伴的立绘按物种归档，点开查看完整原图。',
                  filters + '<div class="grid portraits">' + ''.join(cards) + '</div>',
                  crumbs=(('art.html', '原画详情'),), parent='art.html', back='返回原画分类')
        self.pet_details()

    def pet_details(self, only=None):
        for index, pet in enumerate(self.pets):
            if only and pet['species'] != only:
                continue
            page = f'art/pet/{pet["id"]}.html'
            neighbors = ''.join(f'<a class="button" href="{self.pets[(index + offset) % len(self.pets)]["id"]}.html">{label}</a>'
                                for offset, label in ((-1, '← 上一位'), (1, '下一位 →')))
            if pet['species'] == 'pigman':
                self.swine_art_page(page, pet, neighbors)
                continue
            if pet['species'] == 'beefalo':
                links = []
                if self.pilot:
                    links.append('<a class="button" href="../../pilot.html#beefalo">三形态与负载 · 离线预览</a>')
                if self.ox_live:
                    links.append('<a class="button" href="../../animations.html#tour-beefalo">实机巡礼</a>')
                body = '<div class="ox-links">' + ''.join(links) + '</div>'
                body += self.section('sheets', '契约与进化部件', '按部件与朝向分格，不是连续动画帧。', [
                    self.art_card(page, OX_GUARD, '铁角护卫 · 锻铁盾卫六件合表',
                                  '上排是冲角、贴眉护额和下须，下排是同一套低背甲的三个视角。', large=True),
                    self.art_card(page, OX_ART, '一阶与商队 · 九件饰件原稿',
                                  '沿用叶结、金环角、鞍具和货包。原稿里的铜额片和旧护角不再装配。', large=True)
                ], 'single')
                self.page(page, pet['name'], '原生六向动作 · 契约与进化差分', body,
                          crumbs=(('art.html', '原画详情'), ('art/pets.html', '伙伴原画')),
                          parent='art/pets.html', back='返回伙伴原画', tools=neighbors)
                continue
            description = '原始 PNG · 完整尺寸 · 透明通道'
            if pet['species'] in NATIVE_HOUNDS:
                description = '旧立绘仅作身份与材质参考，实际眼形与原生四向动作以对应形态装配图为准。'
            body = self.section('master', '01 / 原始立绘原图', description,
                                [self.art_card(page, 'pets/' + pet['master'] + '.png', pet['name'], large=True)], 'single master')
            family = 'hound' if pet['species'] in NATIVE_HOUNDS else pet['species']
            contract = f'pets_hd/{family}_contract.png'
            if contract in OUTFIT_SHEETS:
                body += self.section('contract', '契约与进化部件', '按物种共用的可组合部件，不是动画帧。',
                    [self.art_card(page,contract,'职业与契约合表','原生身体和动作由游戏提供。',large=True)], 'single')
                if self.outfits:
                    body += f'<a class="button" href="../../outfits.html#{family}">查看装配效果</a>'
            sheets = []
            for key in self.pet_sheets(pet):
                action = Path(key).stem[len(pet['prefix']) + 1:]
                if action == 'walk':
                    label = '步行 Walk · 16 帧原图'
                elif action == 'states':
                    label = '状态 States · 8 帧原图'
                elif action.startswith('sig') or action in ('cleave', 'pounce', 'charge'):
                    label = '40 FPS 招牌大招 · 16 帧原图'
                else:
                    label = '攻击 / 技能 Skill · 16 帧原图'
                sheets.append(self.art_card(page, key, label, pet['name'] + ' · 整张手绘帧表原图', large=True))
            body += f'<p><a class="button" href="../../animations.html#tour-{pet["species"]}">查看当前游戏动作 →</a></p>'
            if sheets:
                title = '02 / 动作设计原图'
                body += self.section('sheets', title,
                    f'{len(sheets)} 张独立画稿，点击可进入 1:1 原图模式。', sheets, 'sheet-stack')
            variants = [key for key in sorted(self.art) if key.startswith('pets/')
                        and self.owners[Path(key).stem] == pet['species'] and Path(key).stem != pet['master']]
            if variants:
                body += self.section('variants', '03 / 进化与特殊变异立绘原图', '同物种的其他独立画稿，一张张收录。',
                                     [self.art_card(page, key, self.pet_title(Path(key).stem)) for key in variants], 'grid art-grid')
            self.page(page, pet['name'], f'{self.species[pet["species"]]["element"]} / {self.species[pet["species"]]["role"]} · 立绘、逐帧手绘与同物种形态原图',
                      body, crumbs=(('art.html', '原画详情'), ('art/pets.html', '伙伴原画')),
                      parent='art/pets.html', back='返回伙伴原画', tools=neighbors)

    def building_pages(self):
        page = 'art/buildings.html'
        cards = []
        for key in sorted(k for k in self.art if k.startswith('buildings/')):
            ident, item = next((ident, item) for ident, item in self.buildings.items() if item['master'] == key)
            cards.append(self.building_link(page, ident, item, BUILDING_NAMES[ident]))
        body = self.section('masters', '12 张独立建筑立绘', '逐栋进入原画详情，查看立绘与局部动画手绘帧表。', cards, 'grid art-grid')
        body += '<p><a class="button" href="building/crate.html">另看：补给箱立绘与局部动画原图 →</a></p>'
        self.page(page, '营地建筑原画', '12 张原始建筑立绘与 13 张局部动画帧表，连接 16 个固定地基动画建筑。', body,
                  crumbs=(('art.html', '原画详情'),), parent='art.html', back='返回原画分类')
        for key, item in self.buildings.items():
            for pack in item['packs']:
                ident, name = self.building_identity(key, pack)
                page = f'art/building/{ident}.html'
                body = self.section('originals', '立绘与局部动画手绘原图', f'12 帧局部循环 · {item["fps"]} FPS · 地基保持固定', [
                    self.art_card(page, item['master'], name + ' · 原始立绘', large=True),
                    self.art_card(page, f'buildings_hd/{key}_painted.png', name + ' · 局部动画手绘帧表',
                                  '12 格工作循环 + 4 格开启 / 耗尽状态', large=True)], 'grid two building-detail')
                body += f'<p><a class="button" href="../../camp.html#buildings">返回营地建筑与交互 →</a></p>'
                self.page(page, name, '原始建筑立绘与完整手绘帧表，可分别查看、放大和下载。', body,
                          crumbs=(('art.html', '原画详情'), ('art/buildings.html', '营地建筑原画')),
                          parent='art/buildings.html', back='返回建筑原画')

    def fx_pages(self):
        page = 'art/fx.html'
        groups = {key: [] for key in ('元素爆发', '斩击弧光', '地面法阵', '仪式与投射物', '散射粒子')}
        particles = {'chips', 'ember', 'petal', 'shards', 'spark', 'splash', 'shadow_wisp'}
        for key in sorted(k for k in self.art if k.startswith('fx/')):
            stem = Path(key).stem
            group = ('散射粒子' if stem in particles else '斩击弧光' if stem.startswith('slash')
                     else '地面法阵' if stem.startswith('ground') else '仪式与投射物' if stem.startswith(('ritual', 'proj')) else '元素爆发')
            title = FX_NAMES.get(stem)
            if not title:
                base, element = stem.rsplit('_', 1)
                title = ELEMENTS.get(element, '月辉' if element == 'lunar' else element) + ' · ' + FX_NAMES[base]
            groups[group].append(self.art_card(page, key, title))
        body = ''.join(self.section(f'fx-{index}', group, f'{len(cards)} 张独立原图', cards, 'grid art-grid')
                       for index, (group, cards) in enumerate(groups.items(), 1))
        body += self.section('camp-ambient', '营地环境笔触', '15 个 40 FPS 片段，16 张透明度阶梯原图；六缕蒸汽与烟雾单向升起、柔和消融。',
                             [self.art_card(page, key, CAMP_FX_NAMES[Path(key).stem])
                              for key in sorted(self.art) if key.startswith('camp_fx/')], 'grid art-grid')
        self.page(page, '技能特效原画', '全部元素、弧光、法阵与散射原画，逐张展示完整原图。', body,
                  crumbs=(('art.html', '原画详情'),), parent='art.html', back='返回原画分类')

    def misc_pages(self):
        page = 'art/misc.html'
        tabs = '<nav class="tabs" aria-label="界面与生态原画分类">' + ''.join(f'<a href="#{folder}">{name}</a>' for folder, name in MISC) + '</nav>'
        body = tabs
        for folder, name in MISC:
            keys = sorted(k for k in self.art if k.startswith(folder + '/'))
            body += self.section(folder, name, f'{len(keys)} 张独立 PNG 原图',
                                 [self.art_card(page, key, MISC_NAMES[Path(key).stem]) for key in keys],
                                 'grid two' if folder == 'workshop' else 'grid art-grid')
        self.page(page, '界面、海报与生态原画', '蜡封、卷轴、工坊海报、伙伴球、花卉、装备与 Boss 图鉴，逐张收录。', body,
                  crumbs=(('art.html', '原画详情'),), parent='art.html', back='返回原画分类')

    def build(self):
        self.export_art()
        self.pet_catalog()
        self.main_pages()
        if self.pigman:
            self.pigman_page()
        if self.pilot:
            self.pilot_page()
        if self.outfits:
            self.outfit_page()
        self.pet_pages()
        self.building_pages()
        self.fx_pages()
        self.misc_pages()
        (self.stage / 'assets').mkdir(exist_ok=True)
        for name in ('gallery.css', 'gallery.js'):
            shutil.copyfile(ASSETS / name, self.stage / 'assets' / name)
        catalog = dict(counts=self.counts(), originals=[vars(art) for art in self.art.values()])
        (self.stage / 'assets/catalog.json').write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        return catalog['counts']


class References(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.refs = []
        self.ids = set()

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if values.get('id'):
            if values['id'] in self.ids:
                raise ValueError(f'Duplicate HTML id: {values["id"]}')
            self.ids.add(values['id'])
        fields = {'a': ('href',), 'img': ('src',), 'video': ('src', 'poster'),
                  'source': ('src',), 'script': ('src',), 'link': ('href',)}
        self.refs.extend(values[field] for field in fields.get(tag, ()) if values.get(field))


def verify_site(folder):
    """Check every local reference, fragment and page's reachability before publish."""
    folder = folder.resolve()
    pages = {}
    for path in sorted(folder.rglob('*.html')):
        document = path.read_text(encoding='utf-8')
        if '\u5f02\u8272' in document:
            raise ValueError(f'Forbidden gallery terminology: {path}')
        parser = References()
        parser.feed(document)
        pages[path.resolve()] = parser
    errors, references, graph = [], 0, {}
    for page, parser in pages.items():
        graph[page] = set()
        for value in parser.refs:
            url = urlsplit(value)
            if url.scheme or url.netloc:
                continue
            references += 1
            path = unquote(url.path)
            if path.startswith('/game-review/'):
                target = folder / path.removeprefix('/game-review/')
            elif path.startswith('/'):
                errors.append(f'{page}: reference leaves portal: {value}')
                continue
            else:
                target = page.parent / path if path else page
            if target.is_dir():
                target /= 'index.html'
            target = target.resolve()
            if not target.is_relative_to(folder) or not target.is_file():
                errors.append(f'{page.relative_to(folder)}: missing {value}')
            elif target in pages:
                graph[page].add(target)
                if url.fragment and unquote(url.fragment) not in pages[target].ids:
                    errors.append(f'{page.relative_to(folder)}: missing fragment {value}')
    seen, pending = set(), [folder / 'index.html']
    while pending:
        page = pending.pop()
        if page not in seen:
            seen.add(page)
            pending.extend(graph.get(page, set()) - seen)
    errors.extend(f'Unreachable page: {p.relative_to(folder)}' for p in pages.keys() - seen)
    if errors:
        raise ValueError('\n'.join(errors))
    return dict(html_pages=len(pages), local_references=references, broken_links=0, forbidden_terms=0)


def inventory(folder):
    paths = [path for path in folder.rglob('*') if path.is_file()] if folder.exists() else []
    return dict(files=len(paths), file_bytes=sum(path.stat().st_size for path in paths),
                disk_bytes=sum(path.stat().st_blocks * 512 for path in [folder, *folder.rglob('*')]) if folder.exists() else 0)


def clean_capture(proof):
    if not isinstance(proof, dict) or proof.get('pause_override_used') is not False:
        return False
    samples, logs = proof.get('audio'), proof.get('logs')
    return (not proof.get('audio_failures') and not proof.get('residual_processes')
            and isinstance(logs, dict) and set(logs) == {'Master', 'client'}
            and all(isinstance(row, dict) and row and not any(row.values()) for row in logs.values())
            and isinstance(samples, list) and bool(samples)
            and all(isinstance(sample, dict) and all(key in sample and not sample[key] for key in
                    ('streams', 'routes', 'physical_alsa_fds')) for sample in samples))


def swine_digest(proof):
    return proof.get('foreman_capture',{}).get('swine_contract') or proof.get('outfits',{}).get('pc_swine_contract')


def check_swine_reels(active, proof):
    from publish_game_review import validate_chop
    contract = hashlib.sha256((ROOT/'anim/pc_swine_contract.zip').read_bytes()).hexdigest()
    if swine_digest(proof) != contract:
        raise ValueError('Pigman outfit changed: recapture the pilot reels before publishing')
    replacement = proof.get('foreman_capture')
    if replacement is not None:
        expected = {k:active[k]['video'] for k in ('growth_ui','chop','evolve','pigman_fx')}
        if not clean_capture(replacement) or replacement.get('foreman') != expected:
            raise ValueError('Missing or stale foreman capture evidence')
        first = proof.get('tour_retakes',{}).get('cast1',{})
        if first.get('swine_contract') != contract:
            raise ValueError('First group missing the approved foreman identity')
    haul = proof.get('haul_capture')
    if haul and (not clean_capture(haul) or haul.get('haul') != active['haul']['video']):
        raise ValueError('Stale independent hauling recording')
    for key in ('logger', 'chop'):
        work = active[key]['evidence']
        validate_chop(work, foreman=key == 'chop')
        if not work.get('timber') or not work.get('chop'):
            raise ValueError(f'{key}: no timber receipt')
    basic = active['cast1']['evidence']['rigs']['pigman']['clips']['primary']
    if (basic['expected'],basic['clip'],basic['build'],basic['source']) != ('chop','atk','pig_build','native'):
        raise ValueError('Unexpected Pigman work animation in the tour')
    for key in ('cast1', 'chop', 'logger', 'pigman_fx', 'growth_ui', 'sleep', 'evolve'):
        name = active[key]['video']
        if not re.fullmatch(key + '-[a-f0-9]{12}\\.mp4', name):
            raise ValueError(f'Unexpected reel name: {name}')


def check_bee_reel(record):
    rig = record.get('evidence', {}).get('rigs', {}).get('bee', {})
    for action, clip, frames in (('cast','atk',27), ('guard','evade',20)):
        row = rig.get('clips', {}).get(action, {})
        expected = dict(expected=action, clip=clip, source='native', level='L1', bank='bee',
                        build='bee_build', skin='pc_bee_skin', facings=4, custom=False)
        if (any(row.get(field) != value for field, value in expected.items())
                or row.get('fallback') or abs(row.get('length', 0) - frames/30) > .001):
            raise ValueError(f'Outdated bee {action} pose: recapture cast3 with the native outfit')


def copy_motion(source, stage):
    records = json.loads((source / 'index.json').read_text(encoding='utf-8'))
    # The index selects the active hash; directory timestamps never resurrect old clips.
    active = {}
    for record in records:
        key = record['id']
        if not re.fullmatch(r'[a-z0-9_]+', key):
            raise ValueError(f'Invalid active motion key: {key}')
        active[key] = record
    records = [active[key] for key in sorted(active)]
    expected = {'logger', 'garden', 'guard', 'chop', 'haul', 'farm', 'gather', 'fish',
                'combat', 'sleep', 'spa', 'evolve', 'pigman_fx', *TOUR_IDS}
    if not expected <= set(active):
        raise ValueError(f'Missing active motion keys: {expected - set(active)}')
    for record in records:
        if not record['video'].endswith('.mp4') or not record['poster'].endswith('.webp'):
            raise ValueError(f'Expected one MP4 and one WebP poster: {record["id"]}')
        if record['id'] in TOUR_IDS:
            check_chapters(record)
    keep = {name for record in records for name in (record['video'], record['poster'])}
    keep.update(record[field] for record in LIVE for field in ('video', 'poster'))
    keep.update(name for name, _, _ in UI)
    if 'growth_ui' in active:
        keep.update(name for name, _, _ in GROWTH_UI)
    keep.add('wave12-camp-night.webp')
    chaptered = any(active[key].get('chapters') for key in TOUR_IDS)
    proof = {}
    if (source / 'capture-evidence.json').is_file():
        proof = json.loads((source / 'capture-evidence.json').read_text())
        if not clean_capture(proof) or proof.get('cooldown_verified') is not True or proof.get('damage_trail_verified') is not True:
            raise ValueError('Live capture failed silence, cleanup or log audit')
        keep.add('capture-evidence.json')
        if chaptered:
            if (ROOT/'anim/pc_swine_contract.zip').is_file():
                check_swine_reels(active, proof)
            if (ROOT/'anim/pc_honey_contract.zip').is_file():
                check_bee_reel(active['cast3'])
    planning = proof.get('planning_capture')
    if planning is not None:
        if not clean_capture(planning):
            raise ValueError('Invalid planning UI recording session')
        for filename, _, _ in PLANNING_UI:
            if planning['screens'].get(Path(filename).stem) != hashlib.sha256((source/filename).read_bytes()).hexdigest():
                raise ValueError(f'Stale planning capture: {filename}')
            keep.add(filename)
    for name, keys in (('featured', ('growth_ui', 'evolve', 'combat')), ('tour', TOUR_IDS)):
        extra = proof.get(name + '_capture')
        if extra is None and not (name == 'tour' and (chaptered or proof.get('tour_retakes'))):
            continue
        if not clean_capture(extra) or not all(k in active for k in keys) or set(extra.get('reels', {})) != set(keys):
            raise ValueError(f'{name.title()} retake has incomplete or invalid capture evidence')
        reels = dict(extra['reels'])
        if name == 'tour':
            for key, retake in proof.get('tour_retakes', {}).items():
                if (key not in reels or not clean_capture(retake)
                        or retake.get('reels') != {key: active[key]['video']}):
                    raise ValueError(f'Invalid independent recording for {key}')
                if 'butterfly_scenes' in retake:
                    if key != 'cast7' or retake['butterfly_scenes'] != {
                            name:active[name]['video'] for name in ('farm','guard','garden')}:
                        raise ValueError('Stale butterfly scene in the seventh group')
                if 'haul' in retake:
                    if retake['haul'] != active['haul']['video']:
                        raise ValueError('Stale hauling reel in the Beefalo capture')
                    for stem, digest in retake['screens'].items():
                        if stem+'.webp' not in keep or hashlib.sha256((source/(stem+'.webp')).read_bytes()).hexdigest() != digest:
                            raise ValueError(f'Stale Beefalo capture: {stem}')
                reels[key] = retake['reels'][key]
        if reels != {k: active[k]['video'] for k in keys}:
            raise ValueError(f'{name.title()} files do not match the recorded sessions')
    dest = stage / 'motion'
    dest.mkdir()
    # Supply types for ordinary GET/HEAD without changing the host's config.
    # BusyBox may still emit its own type for partial (206) responses.
    (dest / 'httpd.conf').write_text('.mp4:video/mp4\n.json:application/json\n', encoding='ascii')
    for name in sorted(keep):
        if Path(name).name != name or not (source / name).is_file():
            raise ValueError(f'Missing or unsafe active media: {name}')
        match = re.search(r'-([a-f0-9]{12})\.mp4$', name)
        if match and hashlib.sha256((source/name).read_bytes()).hexdigest()[:12] != match[1]:
            raise ValueError(f'Video content does not match the published filename: {name}')
        shutil.copyfile(source / name, dest / name)
    (dest / 'index.json').write_text(json.dumps(records, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return records


def copy_pilot(source, dest):
    """Only publish current ox previews. Never inherit old workbenches or whole-body comparisons."""
    stamp = 'pc_ox_contract.sha256'
    for name in (*PILOT_FILES, stamp):
        path = source / name
        if not path.is_file() or path.is_symlink():
            raise ValueError(f'Missing or unsafe ox review input: {path}')
    digest = (source / stamp).read_text(encoding='ascii').strip().split()
    if not digest or digest[0] != hashlib.sha256(OX_PACKAGE.read_bytes()).hexdigest():
        raise ValueError('Ox contract preview does not match the installed pc_ox_contract.zip')
    dest.mkdir()
    for name in PILOT_FILES:
        with Image.open(source / name) as image:
            if image.format != 'WEBP':
                raise ValueError(f'Invalid preview: {name}')
            image.verify()
        shutil.copyfile(source / name, dest / name)
    (dest / stamp).write_text(digest[0] + '\n', encoding='ascii')
    movie = source / PILOT_MOVIE
    if movie.is_file():
        if movie.is_symlink():
            raise ValueError(f'Unsafe ox preview: {movie}')
        with movie.open('rb') as stream:
            if stream.read(8)[4:] != b'ftyp':
                raise ValueError(f'Invalid MP4: {movie}')
        shutil.copyfile(movie, dest / PILOT_MOVIE)
        (dest / 'httpd.conf').write_text('.mp4:video/mp4\n', encoding='ascii')


def copy_pigman(source, dest):
    manifest = json.loads((source/'native.json').read_text())
    inputs = {'contract': ROOT/'anim/pc_swine_contract.zip',
              'catalog': ROOT/'scripts/palcraft/companion_parts.lua'}
    for key, path in inputs.items():
        if manifest[key] != hashlib.sha256(path.read_bytes()).hexdigest():
            raise ValueError(f'Stale Pigman native preview: {key}')
    dest.mkdir()
    if manifest.get('headpiece') != 'pc_ear_knot':
        raise ValueError('Expected current ear knot preview')
    keys = ['native', 'base', 'forest_foreman', 'moon_pig', 'ear-knot', 'mane']
    for key in keys:
        for suffix in ('.png', '.webp'):
            name = key + suffix
            shutil.copyfile(source/name, dest/name)
            if hashlib.sha256((dest/name).read_bytes()).hexdigest() != manifest['files'][name]:
                raise ValueError(f'Changed Pigman plate: {name}')
    shutil.copyfile(source/'native.json', dest/'native.json')
    return manifest['files']['native.png']


def exchange_trees(stage, dest):
    """Linux atomic directory exchange: readers always see a complete tree."""
    libc = ctypes.CDLL(None, use_errno=True)
    rename = libc.renameat2
    rename.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    if rename(-100, os.fsencode(stage), -100, os.fsencode(dest), 2):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(dest))


def copy_outfits(source, dest, pigman=None):
    stamp = 'outfits.json'
    expected = {name:hashlib.sha256((ROOT/'anim'/(name+'.zip')).read_bytes()).hexdigest()
                for name in ('pc_swine_contract','pc_honey_contract','pc_canine_contract','pc_hound_leaders')}
    registered = json.loads((source/stamp).read_text())
    if pigman:
        registered['pc_swine_contract'] = json.loads((pigman/'native.json').read_text())['contract']
    if registered != expected:
        raise ValueError('Stale outfit previews: compile the current companion contracts first')
    dest.mkdir()
    (dest/stamp).write_text(json.dumps(registered,indent=2)+'\n')
    for kind,_,_,n in OUTFIT_BOARDS:
        for i in range(n):
            filename = f'{kind}{i}.webp'
            item = pigman/'native.webp' if pigman and kind=='pigman' else source/filename
            with Image.open(item) as img:
                img.verify()
            shutil.copyfile(item,dest/filename)


def publish(dest, motion_source=None, pilot_source=None, outfit_source=None, pigman_source=None):
    """Build and validate completely, then replace the tree with rollback on failure."""
    if dest.is_symlink():
        raise ValueError('The portal destination must be a real directory')
    dest = dest.resolve()
    if dest == ROOT or dest in ROOT.parents or ROOT in dest.parents:
        raise ValueError('Publish outside the source repository')
    before = inventory(dest)
    old_paths = {p.relative_to(dest).as_posix() for p in dest.rglob('*') if p.is_file()}
    with tempfile.TemporaryDirectory(prefix='.game-review-stage-', dir=dest.parent) as temporary:
        work = Path(temporary)
        stage = work / 'site'
        stage.mkdir()
        records = copy_motion(Path(motion_source) if motion_source else dest / 'motion', stage)
        pilot = Path(pilot_source) if pilot_source else dest / 'pilot'
        if pilot_source or (pilot / PILOT_FILES[0]).is_file():
            copy_pilot(pilot, stage / 'pilot')
        outfits = Path(outfit_source) if outfit_source else dest/'outfits'
        if pigman_source or (dest/'pigman/native.json').is_file():
            copy_pigman(pigman_source or dest/'pigman', stage/'pigman')
        if outfit_source or (outfits/'outfits.json').is_file():
            copy_outfits(outfits,stage/'outfits',stage/'pigman' if pigman_source else None)
        counts = Portal(stage, records).build()
        checks = verify_site(stage)
        new_paths = {p.relative_to(stage).as_posix() for p in stage.rglob('*') if p.is_file()}
        exchange_trees(stage, dest)
        shutil.rmtree(stage)
    after = inventory(dest)
    report = dict(destination=str(dest), before=before, after=after,
                  removed_obsolete_files=len(old_paths - new_paths), counts=counts, verification=checks)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return report
