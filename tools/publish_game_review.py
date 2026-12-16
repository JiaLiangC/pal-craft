#!/usr/bin/env python3
"""Publish only audited real-client captures; print numeric checks, never image data."""
from __future__ import annotations

import argparse
import hashlib
import html
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageStat

SHOTS = [
    ('01_pets_tier1_evo_shiny', 'WORLD', '主力六宠：一阶、进化与异色', 0),
    ('02_pets_rift_and_ecology', 'WORLD', '四裂隙宠与生态全明星', 0),
    ('03_buildings_camp_panoramic', 'WORLD', '营地木刻建筑全景', 0),
    ('04_district_lines_and_bubbles', 'B02 / A03', '相性连线与伙伴冒泡', 0),
    ('05_gear_paperdolls_and_spheres', 'WORLD', '装备纸娃娃、六类球与贡箱', 0),
    ('06_crafting_menu_recipes', 'CRAFT', '原版制作栏与配方进度锁', 0),
    ('07_ui_A01_capture_field', 'A01', '野外捕捉与异色偶遇', 1),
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
]
GROUPS = ['一、精灵与大世界', '二、10 大核心原型 UI（A01–F01）', '三、跨季时间加速实机']
PAGES = {
    '10_ui_B01_camp_home': 'base', '11_ui_B02_camp_upgrade_districts': 'upgrade',
    '12_ui_C01_pet_profile_card': 'pals', '12b_pet_evolution': 'pals',
    '13_ui_D01_work_plan': 'jobs', '14_ui_D02_warehouse_stock': 'warehouse',
    '15b_nursery_vein': 'facilities', '15c_ancient_vein': 'facilities',
    '16_ui_F01_boss_ledger_stray_tribute': 'bosses', '16b_stray_visitors': 'wanderers',
    '16c_pigking_tribute': 'tribute', '16d_species_encyclopedia': 'encyclopedia',
}


def validate_capture(name, audit):
    assert audit['screen'] in ('HUD', 'PalCraftManagement', 'PalCraftArchive', 'PalCraftQuickOrders'), (name, audit['screen'])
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
        assert audit['crafting']
    elif name.startswith('07_'):
        assert audit['capture_hint']
    elif name.startswith('08_'):
        assert audit['screen'] == 'PalCraftQuickOrders' and audit['radial']
    elif name.startswith('09_'):
        assert audit['wheel'] and audit['event_entries'] >= 3
    elif name.startswith('14b_'):
        assert audit['native_buttons']
    elif name.startswith('15_ui'):
        assert audit['screen'] == 'PalCraftArchive'
    elif name.startswith('17_'):
        assert audit['season'] == 'winter' and audit['pet_count'] >= 8


def statistics(path):
    with Image.open(path) as source:
        assert source.size == (1280, 800), (path.name, source.size)
        gray = source.convert('L')
        stat = ImageStat.Stat(gray)
        regions = [ImageStat.Stat(gray.crop(b)).stddev[0] for b in
                   ((0, 0, 1280, 150), (160, 140, 1120, 690), (0, 650, 1280, 800))]
        assert 12 < stat.mean[0] < 245 and stat.var[0] > 324 and min(regions) > 5, path.name
        return dict(size=[1280, 800], mean=round(stat.mean[0], 3), variance=round(stat.var[0], 3),
                    region_stddev=[round(v, 3) for v in regions])


def overview(files, target):
    width, height = 320, 224
    columns = 4
    sheet = Image.new('RGB', (columns * width, ((len(files) + columns - 1) // columns) * height), '#171b1b')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 10)
    for i, (name, path) in enumerate(files):
        x, y = i % columns * width, i // columns * height
        with Image.open(path) as image:
            image.thumbnail((320, 200), Image.Resampling.LANCZOS)
            sheet.paste(image.convert('RGB'), (x, y))
        label = name + '.webp'
        draw.text((x + 3, y + 201), label[:44], fill='#efe1c4', font=font)
        if len(label) > 44:
            draw.text((x + 3, y + 212), label[44:], fill='#efe1c4', font=font)
    for quality in (55, 45, 35, 25, 18, 12, 8):
        sheet.save(target, 'WEBP', quality=quality, method=6)
        if target.stat().st_size < 110000:
            print('Overview saved (not displayed):', target, target.stat().st_size, 'bytes')
            return
    raise RuntimeError('Overview exceeds 110 KB')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=Path('/tmp/palcraft-shots-raw'))
    parser.add_argument('--dest', type=Path, default=Path('/srv/pal-craft-preview/game-review'))
    parser.add_argument('--overview', type=Path, default=Path('/tmp/palcraft_game_shots_qa.webp'))
    args = parser.parse_args()
    shots = SHOTS + [s for s in EXTRAS if (args.source / (s[0] + '.png')).is_file()]
    shots.sort(key=lambda shot: (shot[3], shot[0]))
    audit_path = args.source / 'audits.json'
    audits = json.loads(audit_path.read_text())
    report, files, cards = [], [], [[], [], []]
    for name, tag, title, group in shots:
        path = args.source / (name + '.png')
        stats = statistics(path)
        audit = audits[name]
        validate_capture(name, audit)
        args.dest.joinpath('img').mkdir(parents=True, exist_ok=True)
        dest = args.dest / 'img' / (name + '.webp')
        with Image.open(path) as image:
            image.save(dest, 'WEBP', quality=88, method=6)
        sha = hashlib.sha256(path.read_bytes()).hexdigest()
        report.append(dict(file=dest.name, raw_sha256=sha, statistics=stats, capture=audit,
                           parameters=dict(display=':93', viewport=[1280, 800], engine_build=765779,
                                           renderer='Mesa llvmpipe', quality=88, offline=True)))
        files.append((name, path))
        caption = f"1280 × 800 · Xvfb :93 · Mesa llvmpipe · {audit['season']} / 第 {audit['day'] + 1} 天 · WebP Q88"
        escaped = html.escape(title)
        cards[group].append(f'''<article><a class="shot" href="img/{name}.webp" data-title="{escaped}"><img src="img/{name}.webp" width="1280" height="800" alt="{escaped}" loading="lazy"></a>
<div class="info"><span class="tag">{html.escape(tag)}</span><h3>{escaped}</h3><p>{html.escape(caption)}</p><small>{name}.webp</small></div></article>''')
    sections = ''.join(f'<section id="group-{i}"><h2>{title}</h2><div class="grid">{"".join(cards[i])}</div></section>' for i, title in enumerate(GROUPS))
    page = '''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pal-Craft · 真实游戏实机画廊</title><style>
:root{--bg:#14191b;--panel:#1d2326;--line:#4d4336;--ink:#efe1c4;--muted:#b9ad99;--gold:#cca34e}
*{box-sizing:border-box}body{margin:0;padding:24px 4vw 60px;background:radial-gradient(ellipse at top,#342b20,transparent 65%),var(--bg);color:var(--ink);font:15px/1.6 "Noto Serif CJK SC","Songti SC",serif}header{border-bottom:2px solid var(--line);padding-bottom:20px}h1{color:var(--gold);margin:10px 0;font-size:clamp(25px,4vw,40px)}nav{display:flex;flex-wrap:wrap;gap:10px}nav a,.tag,button{border:1px solid var(--gold);border-radius:5px;background:#30291f;color:var(--ink);padding:7px 13px;text-decoration:none}nav a[aria-current]{background:var(--gold);color:#191611;font-weight:bold}header p{color:var(--muted);max-width:900px}h2{color:#e2c792;border-left:4px solid var(--gold);padding-left:12px;margin-top:35px;font-size:22px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,450px),1fr));gap:22px}article{background:var(--panel);border:1px solid var(--line);box-shadow:0 8px 20px #0003;border-radius:7px;overflow:hidden}.shot{display:block;cursor:zoom-in}.shot img{display:block;width:100%;height:auto;aspect-ratio:8/5}.info{padding:15px 18px;border-top:1px solid var(--line)}h3{font-size:19px;margin:10px 0}.info p,small{color:var(--muted);font-size:12px;overflow-wrap:anywhere}.tag{font:12px monospace;padding:3px 7px}dialog{width:98vw;max-width:1600px;max-height:98vh;padding:12px;background:#161c1e;color:var(--ink);border:2px solid var(--gold)}dialog::backdrop{background:#07090beb}.dialogbar{display:flex;align-items:center;justify-content:space-between;gap:12px}dialog img{display:block;max-width:100%;max-height:calc(95vh - 70px);margin:auto;object-fit:contain}button{cursor:pointer;font:inherit}a:focus-visible,button:focus-visible{outline:3px solid #efe1c4;outline-offset:3px}footer{margin-top:32px;color:var(--muted);font-size:12px}
</style></head><body><header><nav aria-label="画廊切换"><a aria-current="page" href="/game-review/">🎮 游戏实机截图</a><a href="/art-review/">🎨 94 项木刻底图</a><a href="/">🌐 HTML 交互演示</a></nav>
<h1>灰松营地 · 实机观察册</h1><p>真实《饥荒联机版》本机专服 + 独立图形客户端。常规画面锁定白天，跨季画面由控制台推进十天并切换冬季。仅对 QA 客户端静音；所有场景与界面均在游戏中运行。</p>
<p>点击截图放大，Esc 返回。图片通过尺寸、亮度、像素方差、区域对比度及实际控件状态检查；人工视觉验收待外部独立完成。</p></header>''' + sections + '''
<dialog id="lightbox" aria-label="截图全屏查看"><div class="dialogbar"><strong id="caption"></strong><button id="fullscreen">全屏</button><button id="close">关闭 ×</button></div><img id="large" alt=""></dialog>
<footer>数字质检与拍摄记录：<a href="manifest.json">manifest.json</a> · 不代表真实双客户端、洞穴与长期平衡验收。</footer>
<script>const box=document.querySelector('#lightbox'),large=document.querySelector('#large');for(const link of document.querySelectorAll('.shot'))link.addEventListener('click',e=>{e.preventDefault();large.src=link.href;large.alt=link.dataset.title;document.querySelector('#caption').textContent=link.dataset.title;box.showModal()});document.querySelector('#close').onclick=()=>box.close();document.querySelector('#fullscreen').onclick=()=>{if(box.requestFullscreen)box.requestFullscreen().catch(()=>{})};box.addEventListener('click',e=>{if(e.target===box)box.close()});box.addEventListener('close',()=>{if(document.fullscreenElement)document.exitFullscreen()});</script></body></html>'''
    (args.dest / 'index.html').write_text(page, encoding='utf-8')
    (args.dest / 'manifest.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    overview(files, args.overview)
    print(f'Published {len(report)} audited real-client captures to {args.dest}')


if __name__ == '__main__':
    main()
