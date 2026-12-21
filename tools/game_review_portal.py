"""Deterministic, staged museum portal built from original art and active captures."""
from __future__ import annotations

from dataclasses import dataclass
import ctypes
import hashlib
import html
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import tempfile
from urllib.parse import unquote, urlsplit

from PIL import Image
from petanim.catalog import SIGNATURES, SIGNATURE_FORMS

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'art_raw'
ASSETS = Path(__file__).with_name('game_review_assets')
NAV = (
    ('index.html', '总览'), ('animations.html', '实机动画'),
    ('camp.html', '营地建筑'), ('ui.html', '界面与 HUD'), ('art.html', '原画详情'),
)
LIVE = (
    dict(id='camp-live', video='wave12-camp-live.mp4', poster='wave12-camp-day.webp',
         title='营地昼夜 · 建筑交互与夜间灯光', tag='昼夜营地 · 建筑交互'),
    dict(id='combat-live', video='wave12-combat-live.mp4', poster='wave12-hud-cooldowns.webp',
         title='旗舰实战 · 40 FPS 招牌与进化伙伴', tag='旗舰实战 · 招牌动作'),
)
UI = (
    ('wave19-ui-beefalo-base.webp', '皮弗娄牛伙伴档案', '栗棕毛色、编织双叶额带与月纹，原版六面动作'),
    ('wave19-ui-beefalo-caravan.webp', '商队头牛伙伴档案', '青金额带、铃铛与双月饰带，世界和底座一致'),
    ('wave19-ui-hound.webp', '猎犬伙伴档案', '原版四向骨架、圆形眼白与粗壮自然步态'),
    ('wave18d-ui-rabbit.webp', '兔子伙伴档案', '新手绘伙伴、原始母版待机与底座留白'),
    ('wave12-hud-cooldowns.webp', '三宠常驻战斗 HUD', '真实三槽冷却、状态徽标、血条脉冲'),
    ('wave7d-ui-profile.webp', '动态伙伴详情页', '实时 UIAnim 演示动作与细体技能卡'),
    ('wave12-ui-variants.webp', '物种图鉴与孵化巢', '特殊变异与遗传概率'),
    ('wave7d-ui-base.webp', '营地总览卷轴界面', '营地管理与伙伴派工'),
    ('wave7d-ui-hud.webp', '三犬实战同屏 HUD 布局', '伙伴队列与战斗信息'),
)
PRIMARY = {
    'pigman': ('forest_foreman', 'pigman_foreman', '森林领班'),
    'hound': ('pack_leader', 'hound_alpha', '群猎头犬'),
    'firehound': ('hearth_chef', 'firehound_chef', '灶火大厨'),
    'icehound': ('frost_inspector', 'icehound_warden', '冰霜巡查员'),
    'beefalo': ('caravan_leader', 'beefalo_caravan', '商队头牛'),
    'bee': ('holy_honey_healer', 'bee_medic', '圣蜜医蜂'),
}
BASE_ART = {
    'frostfirehound': 'frostfire_hound_base', 'shadow_monkey': 'shadow_monkey',
    'moonmoth': 'moonmoth_lunar', 'saladmander': 'saladmander_lunar',
    'cave_bat': 'cave_bat_shadow',
}
NATIVE_HOUNDS = {'hound', 'firehound', 'icehound', 'frostfirehound'}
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
        evidence = stage / 'motion/capture-evidence.json'
        self.evidence = json.loads(evidence.read_text()) if evidence.exists() else None
        self.pets = []
        self.owners = {}
        self.buildings = json.loads((ROOT / 'tools/art/camp-anims.json').read_text())['buildings']
        packs = [pack for item in self.buildings.values() for pack in item['packs']]
        if len(packs) != 16 or len(set(packs)) != 16:
            raise ValueError('Expected 16 distinct building animation packs')

    def export_art(self):
        for folder in ('pets', 'pets_hd', 'buildings', 'buildings_hd', 'fx', 'camp_fx', *(name for name, _ in MISC)):
            files = sorted((ART / folder).glob('*_painted.png' if folder == 'buildings_hd' else '*.png'))
            if not files:
                raise ValueError(f'No original artwork in {folder}')
            for source in files:
                key = source.relative_to(ART).as_posix()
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
                    if folder not in ('pets_hd', 'buildings_hd'):
                        thumb = 'art/thumb/' + str(Path(key).with_suffix('.webp'))
                        preview = self.stage / thumb
                        preview.parent.mkdir(parents=True, exist_ok=True)
                        image.thumbnail((480, 360), Image.Resampling.LANCZOS)
                        image.save(preview, 'WEBP', quality=83, method=4)
                self.art[key] = Artwork(key, raw, thumb, width, height, digest)

    def pet_catalog(self):
        for species, info in self.species.items():
            master = BASE_ART.get(species, species + '_base')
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
        sheets = {key for pet in self.pets for key in self.pet_sheets(pet)}
        expected = {key for key in self.art if key.startswith('pets_hd/')}
        if len(self.pets) != 33 or sheets != expected:
            raise ValueError(f'Companion sheet coverage mismatch: {expected - sheets}')

    def pet_sheets(self, pet):
        prefix = 'pets_hd/' + pet['prefix'] + '_'

        def order(key):
            action = Path(key).stem[len(pet['prefix']) + 1:]
            priority = {'walk': 0, 'skill': 1, 'states': 3, 'chop': 4}.get(action, 2)
            return priority, key

        return sorted((key for key in self.art if key.startswith(prefix)), key=order)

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
        return (f'<a class="original checker" href="{raw}" data-lightbox data-title="{esc(title)}" '
                f'data-width="{art.width}" data-height="{art.height}"><img src="{src}" '
                f'width="{art.width}" height="{art.height}" loading="lazy" decoding="async" alt="{esc(title)}"></a>')

    def art_card(self, page, key, title, note='', *, large=False):
        art = self.art[key]
        return (f'<article class="card artwork{" large-art" if large else ""}">{self.image(page, art, title, large=large)}'
                f'<div class="info"><h3>{esc(title)}</h3><p>{esc(note)}</p><div class="meta">PNG 原图 · '
                f'{art.width} × {art.height}</div><a class="download" href="{esc(relative(page, art.raw))}" '
                'download>下载 PNG 原图 ↗</a></div></article>')

    def capture(self, page, filename, title, note=''):
        target = 'motion/' + filename
        with Image.open(self.stage / target) as image:
            width, height = image.size
        versioned = target+'?v='+hashlib.sha256((self.stage/target).read_bytes()).hexdigest()[:12]
        art = Artwork(target, versioned, versioned, width, height, '')
        return (f'<article class="card capture">{self.image(page, art, title)}<div class="info"><h3>{esc(title)}</h3>'
                f'<p>{esc(note)}</p><div class="meta">{width} × {height} · 实机截图</div>'
                f'<a class="download" href="{esc(relative(page, versioned))}" download>下载截图原图 ↗</a></div></article>')

    def video(self, page, record):
        title = record['title']
        species = ' / '.join(self.species[s]['name'] for s in record.get('species', []))
        tag = species or record.get('tag', '实机动作 · ' + record['id'])
        src, poster = (esc(relative(page, 'motion/' + record[field])+'?v='
                          +hashlib.sha256((self.stage/'motion'/record[field]).read_bytes()).hexdigest()[:12])
                       for field in ('video', 'poster'))
        return (f'<article class="card video-card"><video src="{src}" poster="{poster}" controls muted loop playsinline '
                f'preload="none" aria-label="{esc(title)}"></video><div class="info"><div class="eyebrow">{esc(tag)}</div>'
                f'<h3>{esc(title)}</h3><p>静音实机录像 · 可循环播放</p><a class="download" href="{src}" download>'
                '下载 MP4 ↗</a></div></article>')

    def page(self, path, title, intro, body, *, active='art.html', crumbs=(), parent=None, back='返回上一级', tools=''):
        nav = ''.join(f'<a href="{esc(relative(path, url))}"' + (' aria-current="page"' if url == active else '') +
                      f'>{label}</a>' for url, label in NAV)
        trail = [('index.html', '总览'), *crumbs]
        breadcrumb = ''.join(f'<li><a href="{esc(relative(path, url))}">{esc(label)}</a></li>' for url, label in trail)
        breadcrumb += f'<li aria-current="page">{esc(title)}</li>'
        hierarchy = ''
        if parent:
            hierarchy = (f'<nav class="breadcrumbs" aria-label="面包屑"><ol>{breadcrumb}</ol></nav>'
                         f'<div class="return-bar"><a class="button back" href="{esc(relative(path, parent))}">← {esc(back)}</a>'
                         f'<a class="quiet" href="{esc(relative(path, "index.html"))}">返回总览</a>{tools}</div>')
        css, js = (esc(relative(path, 'assets/gallery.' + ext)) for ext in ('css', 'js'))
        proof_link = (f'<a href="{esc(relative(path, "motion/capture-evidence.json"))}">查看静音采集与冷却验证记录</a>'
                      if self.evidence else '')
        document = f'''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="description" content="{esc(intro)}">
<title>{esc(title)} · 宠伴同行原画馆</title><link rel="stylesheet" href="{css}"><script src="{js}" defer></script></head>
<body><a class="skip" href="#content">跳至内容</a><header class="site-header"><div class="header-inner">
<a class="brand" href="{esc(relative(path, 'index.html'))}"><span class="brand-mark" aria-hidden="true">伴</span>
<span>宠伴同行 Pal-Craft <small>· 实机与原画馆</small></span></a><nav class="primary" aria-label="主导航">{nav}</nav></div></header>
<main id="content">{hierarchy}<div class="page-heading"><p class="eyebrow">PAL-CRAFT / THE WOODCUT ARCHIVE</p>
<h1>{esc(title)}</h1><p class="intro">{esc(intro)}</p></div>{body}</main>
<footer><span>宠伴同行 · 手绘木刻档案</span><p>逐张收录原始画稿，保留绘制尺寸与透明通道。点击图像可全屏查看、1:1 放大与下载。</p>
<small>{'Wave 19：牛与猎犬统一皮肤、搬运、战斗、睡眠、温泉、营地昼夜及相关界面已静音重拍；旧手绘步态表作为制作资料保留。' if self.evidence else '既有实机录像与原始美术；验证范围以各项采集说明为准。'}</small>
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
        return dict(videos=len(self.motion) + len(LIVE), ui_captures=len(UI),
                    camp_captures=2, companions=len(self.pets), buildings=16,
                    signature_groups=len(SIGNATURES),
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

    def main_pages(self):
        count = self.counts()
        path = 'index.html'
        metrics = '<div class="metrics" aria-label="馆藏概览">' + ''.join(
            f'<div><strong>{number}</strong><span>{label}</span></div>' for number, label in (
                ('33 位', '独立伙伴原画展位'), (f'{count["signature_groups"]} 组', '40 FPS 招牌与技能 FX'),
                ('16 栋', '定基座动画建筑'), ('0', '缺动画 / Lua 异常 · Wave 18D 实拍') if self.evidence else ('33 包', '整身手绘伙伴'))
        ) + '</div>'
        featured = self.section('featured', '最新实机精选', '从营地的晨昏，到伙伴并肩出战的瞬间。',
                                [self.video(path, item) for item in LIVE], 'grid two')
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
        categories = self.section('collections', '四馆，一段同行之旅', '选择一个展馆，循着面包屑慢慢看。',
                                  [self.entrance_card(path, target, key, f'{i:02}', title, text, amount)
                                   for i, (target, key, title, text, amount) in enumerate(entrances, 1)], 'grid two')
        self.page(path, '让每一笔手绘，都有自己的展位。',
                  '走进宠伴同行的木刻世界。实机动画、营地日常与逐张高清原画，在这里依次展开。',
                  metrics + featured + categories, active=path)
        path = 'animations.html'
        groups = [
            ('flagship', '旗舰战斗与 40 FPS 招牌', '招牌演出、进化与协同战斗',
             [LIVE[1], *(r for r in self.motion if r['id'] in ('pigman_fx', 'logger', 'chop', 'combat', 'evolve'))]),
            ('daily', '营地日常与劳作', '农田、池塘、花圃、运输、采矿与夜宿',
             [r for r in self.motion if r['id'] not in ('pigman_fx', 'logger', 'chop', 'combat', 'evolve') and not r['id'].startswith('cast')]),
            ('lineups', '27 种伙伴全动作实机巡礼', '九组伙伴，以中文物种名逐一辨认',
             sorted((r for r in self.motion if r['id'].startswith('cast')), key=lambda r: r['id'])),
        ]
        tabs = '<nav class="tabs" aria-label="录像分类">' + ''.join(f'<a href="#{anchor}">{title}</a>' for anchor, title, _, _ in groups) + '</nav>'
        body = tabs + ''.join(self.section(anchor, title, f'{description} · {len(records)} 段录像',
                                            [self.video(path, r) for r in records], 'grid two')
                               for anchor, title, description, records in groups)
        self.page(path, '实机动画与战斗', f'{count["videos"] - 1} 段静音录像 · 旗舰招牌、日常劳作与 27 物种巡礼。',
                  body, active=path, parent='index.html', back='返回总览')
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
        body = self.section('captures', '界面与实时 HUD', '五张原始实拍，可放大查看、前后切换与下载。',
                            [self.capture(path, filename, title, note) for filename, title, note in UI], 'grid two')
        self.page(path, '界面与 HUD', '三宠冷却、伙伴档案、物种图鉴与卷轴营地，一张张看清。', body,
                  active=path, parent='index.html', back='返回总览')
        path = 'art.html'
        albums = [
            ('pets', 'pets/pigman_base.png', '伙伴原画与逐帧原图',
             '27 种基础伙伴与 6 位进化旗舰，进入单伙伴详情查看立绘、步行、技能、招牌与状态原图。', count['pets']),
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

    def pet_pages(self):
        page = 'art/pets.html'
        cards = []
        for key in sorted(k for k in self.art if k.startswith('pets/')):
            stem, art = Path(key).stem, self.art[key]
            title = self.pet_title(stem)
            pet = next((p for p in self.pets if p['master'] == stem), None)
            species = self.owners[stem]
            info = self.species[species]
            group = pet['group'] if pet else 'other'
            signature = bool(pet and species not in NATIVE_HOUNDS and species in SIGNATURES and (
                pet['group'] == 'base' or pet['id'] == species + '_' + SIGNATURE_FORMS.get(species, '')))
            tags = group + (' signature' if signature else '')
            target = f'pet/{pet["id"]}.html' if pet else relative(page, art.raw)
            attrs = '' if pet else f' data-lightbox data-title="{esc(title)}" data-width="{art.width}" data-height="{art.height}"'
            cards.append(f'<article class="card portrait" data-pet-tags="{tags}"><a class="portrait-link" href="{target}"{attrs}>'
                         f'<div class="checker"><img src="{esc(relative(page, art.thumb))}" width="{art.width}" height="{art.height}" '
                         f'loading="lazy" alt="{esc(title)}"></div><div class="info"><h3>{esc(title)}</h3>'
                         f'<p>{esc(info["element"])} / {esc(info["role"])}</p><span class="badge">原始手绘立绘</span>'
                         + ('<span class="badge">原版四向动作 · 专属皮肤</span>' if species in NATIVE_HOUNDS else '')
                         + ('<span class="badge">40 FPS 招牌</span>' if signature else '') + '</div></a>'
                         + (f'<a class="related" href="pet/{species}.html">查看所属伙伴与逐帧原图 →</a>' if not pet else '')
                         + '</article>')
        filters = '<div class="filters" role="group" aria-label="伙伴原画筛选">' + ''.join(
            f'<button type="button" data-pet-filter="{key}" aria-pressed="{"true" if key == "all" else "false"}">{label}</button>'
            for key, label in (('all', '全部'), ('base', '27 基础伙伴'), ('flagship', '6 进化旗舰'),
                               ('signature', '有 40 FPS 招牌'), ('other', '其他进化与特殊变异原画'))
        ) + '</div><p class="filter-status" aria-live="polite">98 张伙伴立绘 · 33 位伙伴可进入逐帧详情</p>'
        self.page(page, '伙伴原画', '每位伙伴都有自己的展位。先看立绘，再进入 33 位升级伙伴的独立逐帧原画详情。',
                  filters + '<div class="grid portraits">' + ''.join(cards) + '</div>',
                  crumbs=(('art.html', '原画详情'),), parent='art.html', back='返回原画分类')
        for index, pet in enumerate(self.pets):
            page = f'art/pet/{pet["id"]}.html'
            neighbors = ''.join(f'<a class="button" href="{self.pets[(index + offset) % len(self.pets)]["id"]}.html">{label}</a>'
                                for offset, label in ((-1, '← 上一位'), (1, '下一位 →')))
            body = self.section('master', '01 / 原始立绘原图', '原始 PNG · 完整尺寸 · 透明通道',
                                [self.art_card(page, 'pets/' + pet['master'] + '.png', pet['name'], large=True)], 'single master')
            sheets = []
            for key in self.pet_sheets(pet):
                action = Path(key).stem[len(pet['prefix']) + 1:]
                if action == 'walk':
                    label = '步行 Walk · 16 帧原图'
                elif action == 'states':
                    label = '状态 States · 8 帧原图'
                elif action == 'chop':
                    label = '伐木 Chop · 16 帧原图'
                elif action.startswith('sig') or action in ('cleave', 'pounce', 'charge'):
                    label = '40 FPS 招牌大招 · 16 帧原图'
                else:
                    label = '攻击 / 技能 Skill · 16 帧原图'
                sheets.append(self.art_card(page, key, label, pet['name'] + ' · 整张手绘帧表原图', large=True))
            native = pet['species'] in NATIVE_HOUNDS or pet['species']=='beefalo'
            title = '02 / 原始手绘帧表存档' if native else '02 / 逐帧手绘原图'
            note = ('当前游戏采用原版步态与专属皮肤；以下保留原始制作资料。' if native else '')
            if native:
                body += '<p><a class="button" href="../../animations.html#lineups">查看当前游戏动作 →</a></p>'
            archive = self.section('sheets', title, note + f'{len(sheets)} 张独立帧表，点击可进入 1:1 原图模式。', sheets, 'sheet-stack')
            body += ('<details class="card"><summary>查看原始制作资料 · '+str(len(sheets))+' 张手绘帧表</summary>'
                     +archive+'</details>') if native else archive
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
                'combat', 'sleep', 'spa', 'evolve', 'pigman_fx', *(f'cast{i}' for i in range(1, 10))}
    if not expected <= set(active):
        raise ValueError(f'Missing active motion keys: {expected - set(active)}')
    for record in records:
        if not record['video'].endswith('.mp4') or not record['poster'].endswith('.webp'):
            raise ValueError(f'Expected one MP4 and one WebP poster: {record["id"]}')
    keep = {name for record in records for name in (record['video'], record['poster'])}
    keep.update(record[field] for record in LIVE for field in ('video', 'poster'))
    keep.update(name for name, _, _ in UI)
    keep.add('wave12-camp-night.webp')
    if (source / 'capture-evidence.json').is_file():
        proof = json.loads((source / 'capture-evidence.json').read_text())
        if (proof.get('pause_override_used') is not False or not proof.get('audio')
                or proof.get('cooldown_verified') is not True or proof.get('damage_trail_verified') is not True
                or proof.get('audio_failures') or proof.get('residual_processes')
                or set(proof.get('logs', {})) != {'Master', 'client'}
                or any(any(counts.values()) for counts in proof['logs'].values())
                or any(sample['streams'] or sample['routes'] or sample['physical_alsa_fds'] for sample in proof['audio'])):
            raise ValueError('Live capture failed silence, cleanup or log audit')
        keep.add('capture-evidence.json')
    dest = stage / 'motion'
    dest.mkdir()
    for name in sorted(keep):
        if Path(name).name != name or not (source / name).is_file():
            raise ValueError(f'Missing or unsafe active media: {name}')
        shutil.copyfile(source / name, dest / name)
    (dest / 'index.json').write_text(json.dumps(records, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return records


def exchange_trees(stage, dest):
    """Linux atomic directory exchange: readers always see a complete tree."""
    libc = ctypes.CDLL(None, use_errno=True)
    rename = libc.renameat2
    rename.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    if rename(-100, os.fsencode(stage), -100, os.fsencode(dest), 2):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(dest))


def publish(dest, motion_source=None):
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
