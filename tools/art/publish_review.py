#!/usr/bin/env python3
"""
Build and publish the Pal-Craft art review gallery from art_raw/ into /srv/pal-craft-preview/art-review/
as fast-loading transparent WebP previews, including automatic Boss silhouettes and cleared seals.
"""
from __future__ import annotations

import html as html_lib
import json
import os
import time
from pathlib import Path
from PIL import Image, ImageDraw

REPO = Path("/jialiangc/bigdata/prjs/pal-craft")
SRC = REPO / "art_raw"
DEST = Path("/srv/pal-craft-preview/art-review")
IMG_DEST = DEST / "img"

MANIFESTS = [
    ("0.8 MVP", REPO / "tools/art/mvp-0.8.json"),
    ("0.9 强敌包", REPO / "tools/art/pack-0.9.json"),
    ("0.10 终局全图鉴", REPO / "tools/art/pack-0.10.json"),
]

CATEGORY_LABELS = {
    "pets": "1. 伙伴立绘、进化与 Tier-1 独立异色",
    "buildings": "2. 营地木刻建筑（9 类 · 512×512 接地锚点）",
    "spheres": "3. 精灵球（4 常规 + 2 终局阵营球）",
    "gear": "4. 1 格携带装备纸娃娃（四阶进度锁）与贡箱",
    "props": "5. 劳作挂件与货舱道具（FollowSymbol）",
    "bosses": "6. 四阶 Boss 头像卡（含自动剪影与通关章）",
    "ui": "7. 木刻羊皮纸 UI 套件与勋章底框",
}


def save_webp(src_png: Path, dst_webp: Path) -> None:
    if dst_webp.is_file() and dst_webp.stat().st_mtime >= src_png.stat().st_mtime:
        return
    im = Image.open(src_png)
    im.save(dst_webp, format="WEBP", quality=92, method=6)


def derive_boss_variants(src_png: Path, stem: str) -> tuple[str, str]:
    sil_name = f"{stem}_silhouette.webp"
    clr_name = f"{stem}_cleared.webp"
    sil_p = IMG_DEST / sil_name
    clr_p = IMG_DEST / clr_name
    if not (sil_p.is_file() and sil_p.stat().st_mtime >= src_png.stat().st_mtime):
        boss_im = Image.open(src_png).convert("RGBA")
        alpha = boss_im.getchannel("A")
        sil = Image.new("RGBA", boss_im.size, (26, 29, 28, 255))
        sil.putalpha(alpha)
        sil.save(sil_p, format="WEBP", quality=92, method=6)
    if not (clr_p.is_file() and clr_p.stat().st_mtime >= src_png.stat().st_mtime):
        cleared = Image.open(src_png).convert("RGBA")
        draw = ImageDraw.Draw(cleared)
        w, h = cleared.size
        cx, cy, r = int(w * 0.80), int(h * 0.20), max(18, int(w * 0.13))
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(150, 44, 38, 232), outline=(29, 27, 24, 255), width=4)
        draw.ellipse((cx - r + 6, cy - r + 6, cx + r - 6, cy + r - 6), outline=(239, 225, 196, 220), width=2)
        s = int(r * 0.42)
        draw.line([(cx - s, cy + 1), (cx - s // 4, cy + s - 2), (cx + s + 1, cy - s + 2)], fill=(239, 225, 196, 255), width=5)
        cleared.save(clr_p, format="WEBP", quality=92, method=6)
    return sil_name, clr_name


def main() -> None:
    IMG_DEST.mkdir(parents=True, exist_ok=True)
    ver = str(int(time.time()))

    grouped: dict[str, list[dict]] = {k: [] for k in CATEGORY_LABELS}
    total_planned = 0
    total_ready = 0

    for pack_label, mpath in MANIFESTS:
        if not mpath.is_file():
            continue
        data = json.loads(mpath.read_text(encoding="utf-8"))
        for it in data.get("items", []):
            total_planned += 1
            src_png = SRC / it["out"]
            if not src_png.is_file():
                continue
            total_ready += 1
            cat = it.get("category", "props")
            if cat not in grouped:
                grouped[cat] = []
            stem = it["out"].replace("/", "_").rsplit(".", 1)[0]
            webp_name = f"{stem}.webp"
            save_webp(src_png, IMG_DEST / webp_name)
            meta_p = src_png.with_suffix(".png.json")
            meta = json.loads(meta_p.read_text(encoding="utf-8")) if meta_p.is_file() else {}
            entry = {
                "id": it["id"],
                "pack": pack_label,
                "cat": cat,
                "webp": webp_name,
                "size": meta.get("final_size", it.get("resize", "")),
                "model": meta.get("model", it.get("model", "")),
                "trans": meta.get("transparent_pct"),
                "refs": [Path(r).name for r in it.get("refs", [])],
                "prompt": meta.get("prompt", it.get("prompt", "")),
                "short": it.get("prompt", "")[:90],
            }
            if cat == "bosses":
                sil_name, clr_name = derive_boss_variants(src_png, stem)
                entry["boss_sil"] = sil_name
                entry["boss_clr"] = clr_name
            grouped[cat].append(entry)

    sections_html = []
    nav_links = []

    fm_dir = SRC / "_form_samples"
    sw_dir = SRC / "_sweetspot_samples"
    vf_dir = SRC / "_vanilla_faithful_samples"
    vref_dir = SRC / "_vanilla_refs"
    if fm_dir.is_dir():
        fm_map = {
            "pigman_base": ("pig.png", "猪人 · 外形重塑 1 阶伙伴版", "打破臃肿蛋躯，重塑为高耸刺毛大头紧凑小壮汉比例 + 原版一字眉草裙 + 暗红铜铃围巾"),
            "hound_base": ("hound.png", "猎犬 · 外形重塑 1 阶伙伴版", "打破扁平尖角大嘴，重塑为抬头昂首蓬松鬃毛狼犬伙伴体态 + 原版尖耳翘粉鼻斜白眼"),
            "beefalo_base": ("beefalo.png", "皮弗娄牛 · 外形重塑 1 阶伙伴版", "彻底打破原版驼背椭圆，重塑为抬头挺胸敏捷紧凑小蛮牛比例 + 分叉大角与红带铜铃"),
            "rook_base": ("rook.png", "发条战车 · 外形重塑 1 阶伙伴版（已认可）", "打破呆板正面方砖，重塑为 3/4 霸气侧正装甲蒸汽战车 + 排气管红布条与肩甲爪轮徽记"),
            "grassgekko_base": ("grassgekko.png", "草壁虎 · 外形重塑 1 阶伙伴版", "打破平面正侧面，重塑为 3/4 抬头警觉紧凑拱背草鬣蜥伙伴 + 蓬松草扇尾"),
            "leif_base": ("treeguard.png", "树精 Leif · 外形重塑 1 阶伙伴版", "打破瘦高平松树，重塑为墩实宽肩 3/4 树苗守护者体态 + 枝桠红布带与营地小挂饰"),
            "cave_bat_shadow": ("batilisk.png", "洞穴蝙蝠 · 外形重塑 1 阶伙伴版", "彻底清除旧版猎犬串台，重塑为 3/4 灵动半展翅大耳红眼暗影小蝠（闭嘴露小獠牙）"),
        }
        fm_cards = []
        for stem_id, (ref_file, label, desc) in fm_map.items():
            fm_png = fm_dir / f"{stem_id}.png"
            if not fm_png.is_file() and stem_id == "rook_base":
                fm_png = sw_dir / f"{stem_id}.png"
            ref_png = vref_dir / ref_file
            if not (fm_png.is_file() and ref_png.is_file()):
                continue
            ref_webp = f"vref_{stem_id}.webp"
            fm_webp = f"fm_new_{stem_id}.webp"
            save_webp(ref_png, IMG_DEST / ref_webp)
            save_webp(fm_png, IMG_DEST / fm_webp)
            fm_cards.append(f"""
            <article class="compare-card" style="border-color:#d96b43">
              <div class="compare-pair">
                <div class="compare-half card" data-img="img/{ref_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（原版野生怪）" data-meta="Don't Starve Together 原版野生形态" data-prompt="官方原版造型">
                  <span class="badge-ref">原版野生</span>
                  <div class="stage"><img src="img/{ref_webp}?v={ver}" alt="vanilla"></div>
                </div>
                <div class="compare-half card" data-img="img/{fm_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（外形重塑 · 1 阶伙伴版）" data-meta="保留原版核心基因 + 重塑伙伴体型轮廓 + 暗红契约信物" data-prompt="{html_lib.escape(desc)}">
                  <span class="badge-new" style="background:#d96b43;color:#fff">★ 伙伴新外形</span>
                  <div class="stage"><img src="img/{fm_webp}?v={ver}" alt="form"></div>
                </div>
              </div>
              <div class="info">
                <h3>{html_lib.escape(label)}</h3>
                <p class="lead" style="margin:0">{html_lib.escape(desc)}</p>
              </div>
            </article>""")
        if fm_cards:
            nav_links.append(f'<a href="#sec-form-redesign" style="border-color:#d96b43;color:#ffb499;font-weight:700;">★★★★ 外形重塑伙伴版 ({len(fm_cards)})</a>')
            sections_html.append(
                f'<section id="sec-form-redesign"><h2>★★★★ 外形重塑 · 1 阶伙伴最终基准（原版野生 vs 伙伴新外形 · {len(fm_cards)} 组）</h2>'
                f'<div class="compare-grid">{"".join(fm_cards)}</div></section>'
            )

    if sw_dir.is_dir():
        sw_map = {
            "pigman_base": ("pig.png", "猪人 · 驯化伙伴平衡版", "100% 保留原版宽躯/一字眉/草裙，升级为 3/4 叉腰灵动站姿 + 暗红营地围巾铜铃"),
            "hound_base": ("hound.png", "猎犬 · 驯化伙伴平衡版", "100% 保留原版尖耳/翘粉鼻/锯齿楔形毛身，改为警觉闭嘴蹲守态 + 破旧暗红骨扣围巾"),
            "beefalo_base": ("beefalo.png", "皮弗娄牛 · 驯化伙伴平衡版", "100% 保留原版分叉大角/深棕脸盘/山羊胡，升级温润灵动眼神 + 牛角红布带与黄铜铃"),
            "rook_base": ("rook.png", "发条战车 · 驯化伙伴平衡版", "100% 保留原版铆钉铁红/T 型冲角，改为 3/4 霸气侧正视角 + 排气管小蒸汽/红布条/肩甲爪轮徽记"),
        }
        sw_cards = []
        for stem_id, (ref_file, label, desc) in sw_map.items():
            sw_png = sw_dir / f"{stem_id}.png"
            vf_png = vf_dir / f"{stem_id}.png"
            ref_png = vref_dir / ref_file
            if not (sw_png.is_file() and vf_png.is_file() and ref_png.is_file()):
                continue
            ref_webp = f"vref_{stem_id}.webp"
            vf_webp = f"vf_new_{stem_id}.webp"
            sw_webp = f"sw_new_{stem_id}.webp"
            save_webp(ref_png, IMG_DEST / ref_webp)
            save_webp(vf_png, IMG_DEST / vf_webp)
            save_webp(sw_png, IMG_DEST / sw_webp)
            sw_cards.append(f"""
            <article class="compare-card" style="border-color:#e89b48">
              <div class="compare-triple">
                <div class="compare-half card" data-img="img/{ref_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（原版参考）" data-meta="Don't Starve Together 原版野生怪" data-prompt="官方原版造型">
                  <span class="badge-ref">原版野生</span>
                  <div class="stage"><img src="img/{ref_webp}?v={ver}" alt="vanilla"></div>
                </div>
                <div class="compare-half card" data-img="img/{vf_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（上一版 · 太像原版）" data-meta="1:1 复刻原版，缺少伙伴区分度" data-prompt="上一版 1:1 复刻">
                  <span class="badge-old">太像原版</span>
                  <div class="stage"><img src="img/{vf_webp}?v={ver}" alt="vf"></div>
                </div>
                <div class="compare-half card" data-img="img/{sw_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（黄金平衡版 · 驯化伙伴）" data-meta="保留原版 DNA + 3/4 灵动姿态 + 统一营地暗红信物" data-prompt="{html_lib.escape(desc)}">
                  <span class="badge-new" style="background:#e89b48;color:#1b1510">★ 伙伴平衡版</span>
                  <div class="stage"><img src="img/{sw_webp}?v={ver}" alt="sweetspot"></div>
                </div>
              </div>
              <div class="info">
                <h3>{html_lib.escape(label)}</h3>
                <p class="lead" style="margin:0">{html_lib.escape(desc)}</p>
              </div>
            </article>""")
        if sw_cards:
            nav_links.append(f'<a href="#sec-sweetspot" style="border-color:#e89b48;color:#f7bd78;font-weight:700;">★★★ 伙伴平衡版样张 ({len(sw_cards)})</a>')
            sections_html.append(
                f'<section id="sec-sweetspot"><h2>★★★ 黄金平衡版：既 0.2 秒认出原版，又一眼看出是“我的驯化伙伴”（{len(sw_cards)} 组三列对比）</h2>'
                f'<div class="triple-grid">{"".join(sw_cards)}</div></section>'
            )

    if vf_dir.is_dir():
        vf_map = {
            "pigman_base": ("pig.png", "猪人 · 还原原版宽躯草裙与一字眉", "严格对齐原版 DST 橄榄球宽躯、草裙、一字眉、亮黑豆眼，嘴角温和闭合"),
            "hound_base": ("hound.png", "猎犬 · 还原原版尖耳楔形大嘴怪", "彻底摒弃长腿垂耳卡通狗，还原原版尖耳、翘粉鼻、锯齿大嘴、无瞳白眼与短尖爪"),
            "beefalo_base": ("beefalo.png", "皮弗娄牛 · 还原原版扁分叉大角与白眼脸盘", "还原原版残缺扁平分叉大角、深棕圆脸盘、柔和白眼、方鼻孔与山羊胡"),
            "rook_base": ("rook.png", "发条战车 · 还原原版铆钉铁红战车", "彻底去牛铃，还原原版暗红铆钉铁甲、T 型冲角、双排气管与淡黄机械眼"),
            "grassgekko_base": ("grassgekko.png", "草壁虎 · 还原原版四足趴地草背壁虎", "彻底去直立人形与斜挎包，还原原版四足低伏、深棕绿条纹与草丛背脊/尾"),
            "leif_base": ("treeguard.png", "树精 Leif · 还原原版高耸常青松树怪", "彻底去矮精灵与水壶，还原原版尖顶常青松针树身、暗影凹眼与树根脚"),
        }
        vf_cards = []
        for stem_id, (ref_file, label, desc) in vf_map.items():
            new_png = vf_dir / f"{stem_id}.png"
            old_png = SRC / "pets" / f"{stem_id}.png"
            ref_png = vref_dir / ref_file
            if not (new_png.is_file() and old_png.is_file() and ref_png.is_file()):
                continue
            ref_webp = f"vref_{stem_id}.webp"
            old_webp = f"pets_{stem_id}.webp"
            new_webp = f"vf_new_{stem_id}.webp"
            save_webp(ref_png, IMG_DEST / ref_webp)
            save_webp(old_png, IMG_DEST / old_webp)
            save_webp(new_png, IMG_DEST / new_webp)
            vf_cards.append(f"""
            <article class="compare-card" style="border-color:#74c69d">
              <div class="compare-triple">
                <div class="compare-half card" data-img="img/{ref_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（原版 DST 参考）" data-meta="Don't Starve Together 官方原版造型参考" data-prompt="官方原版造型与剪影基准">
                  <span class="badge-ref">原版参考</span>
                  <div class="stage"><img src="img/{ref_webp}?v={ver}" alt="vanilla"></div>
                </div>
                <div class="compare-half card" data-img="img/{old_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（旧版跑偏）" data-meta="旧版 · 纯文本脑补/跨物种串台" data-prompt="旧版跑偏造型">
                  <span class="badge-old">旧版</span>
                  <div class="stage"><img src="img/{old_webp}?v={ver}" alt="old"></div>
                </div>
                <div class="compare-half card" data-img="img/{new_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（新版原版忠实重绘）" data-meta="新版 · 对照原版剪影的路线 A 木刻重绘" data-prompt="{html_lib.escape(desc)}">
                  <span class="badge-new">新版木刻</span>
                  <div class="stage"><img src="img/{new_webp}?v={ver}" alt="new"></div>
                </div>
              </div>
              <div class="info">
                <h3>{html_lib.escape(label)}</h3>
                <p class="lead" style="margin:0">{html_lib.escape(desc)}</p>
              </div>
            </article>""")
        if vf_cards:
            nav_links.append(f'<a href="#sec-vanilla-compare" style="border-color:#74c69d;color:#95e0b8;font-weight:700;">★★ 原版对照重绘样张 ({len(vf_cards)})</a>')
            sections_html.append(
                f'<section id="sec-vanilla-compare"><h2>★★ 原版 DST 对照重绘样张（原版参考 vs 旧版 vs 新版木刻 · {len(vf_cards)} 组）</h2>'
                f'<div class="triple-grid">{"".join(vf_cards)}</div></section>'
            )

    eye_sample_dir = SRC / "_eye_samples"
    if eye_sample_dir.is_dir():
        eye_meta = {
            "pigman_base": ("猪人 · 纯黑实心豆眼", "去掉白眼仁，改为原版猪人/威尔逊式纯黑小豆眼 + 轻眉褶"),
            "beefalo_base": ("皮弗娄牛 · 厚刘海半遮眼", "垂落额毛盖住上半眼眶，只露沉稳深色眼珠，还原原版憨厚感"),
            "hound_base": ("猎犬 · 微挑锐利野性眼", "改为原版猎犬的狭长斜挑杏仁眼 + 淡琥珀微光，找回野性警觉"),
            "bee_base": ("蜜蜂 · 纯黑椭圆豆眼", "100% 实心炭黑垂直椭圆豆眼、去嘴线，纯正原版 DST 蜜蜂脸"),
            "firehound_chef": ("火犬主厨 · 暗金微光锐利眼", "保留厨师帽与木勺配饰，仅将眼神精修为暗金微光斜挑野性眼"),
            "catcoon_base": ("浣猫 · 半眯狡黠猫眼", "去掉呆瞪大白眼与横嘴线，改为微斜半眯暖杏猫眼 + 小巧猫嘴"),
            "tallbird_base": ("高脚鸟 · 重上眼皮单大眼", "保留原版标志性单大眼，加上压低重上眼皮与聚焦大瞳孔去呆气"),
            "shadow_monkey": ("暗影猴 · 暗紫微光斜挑眼", "去白圆眼，改为深凹炭黑眼眶 + 幽微淡紫暗影裂隙微光眼"),
            "moonmoth_lunar": ("月蛾 · 纯黑微光蛾眼", "去白圆眼与横嘴线，改为纯黑垂直椭圆虫眼 + 极淡月青光泽"),
        }
        compare_cards = []
        for sample_png in sorted(eye_sample_dir.glob("*.png")):
            stem_id = sample_png.stem
            old_png = SRC / "pets" / sample_png.name
            if not old_png.is_file():
                continue
            new_webp = f"eye_new_{stem_id}.webp"
            old_webp = f"pets_{stem_id}.webp"
            save_webp(sample_png, IMG_DEST / new_webp)
            save_webp(old_png, IMG_DEST / old_webp)
            label, desc = eye_meta.get(stem_id, (stem_id, "原版眼神改版样张"))
            compare_cards.append(f"""
            <article class="compare-card">
              <div class="compare-pair">
                <div class="compare-half card" data-img="img/{old_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（旧版）" data-meta="旧版 · 统一白圆眼" data-prompt="旧版大白眼">
                  <span class="badge-old">旧版</span>
                  <div class="stage"><img src="img/{old_webp}?v={ver}" alt="old"></div>
                </div>
                <div class="compare-half card" data-img="img/{new_webp}?v={ver}" data-title="{html_lib.escape(stem_id)}（改版）" data-meta="改版 · 原版 DST 分物种眼神" data-prompt="{html_lib.escape(desc)}">
                  <span class="badge-new">改版</span>
                  <div class="stage"><img src="img/{new_webp}?v={ver}" alt="new"></div>
                </div>
              </div>
              <div class="info">
                <h3>{html_lib.escape(label)}</h3>
                <p class="lead" style="margin:0">{html_lib.escape(desc)}</p>
              </div>
            </article>""")
        if compare_cards:
            nav_links.append(f'<a href="#sec-eye-compare" style="border-color:#cca34e;color:#f0ca75;font-weight:700;">★ 原版眼神改版对比 ({len(compare_cards)})</a>')
            sections_html.append(
                f'<section id="sec-eye-compare"><h2>★ 原版眼神改版对比样张（旧版大白眼 vs 改版原版眼神 · {len(compare_cards)} 组）</h2>'
                f'<div class="compare-grid">{"".join(compare_cards)}</div></section>'
            )

    for cat_key, cat_title in CATEGORY_LABELS.items():
        entries = grouped.get(cat_key, [])
        if not entries:
            continue
        nav_links.append(f'<a href="#sec-{cat_key}">{html_lib.escape(cat_title.split("（")[0])} ({len(entries)})</a>')
        cards = []
        for e in entries:
            trans_tag = f"透明 {e['trans']}%" if e["trans"] is not None else ""
            refs_html = (
                f'<span class="ref">ref: {html_lib.escape(", ".join(e["refs"]))}</span>'
                if e["refs"]
                else '<span class="anchor">风格锚图</span>'
            )
            boss_extra = ""
            if e.get("boss_sil"):
                boss_extra = (
                    f'<div class="boss-mini">'
                    f'<img src="img/{e["boss_sil"]}?v={ver}" title="未击败剪影" alt="剪影">'
                    f'<img src="img/{e["boss_clr"]}?v={ver}" title="击败通关章" alt="通关">'
                    f'</div>'
                )
            cards.append(f"""
            <article class="card" data-pack="{html_lib.escape(e['pack'])}" data-img="img/{e['webp']}?v={ver}" data-title="{html_lib.escape(e['id'])}" data-meta="{html_lib.escape(f"{e['pack']} · {e['model']} · {e['size']} · {trans_tag}")}" data-prompt="{html_lib.escape(e['prompt'])}">
              <div class="stage"><img src="img/{e['webp']}?v={ver}" alt="{html_lib.escape(e['id'])}" loading="lazy">{boss_extra}</div>
              <div class="info">
                <h3>{html_lib.escape(e['id'])}</h3>
                <div class="tags">
                  <span class="pack">{html_lib.escape(e['pack'])}</span>
                  <span>{html_lib.escape(e['size'])}</span>
                  <span>{html_lib.escape(e['model'].replace('gpt-image-2.6-', ''))}</span>
                  <span>{html_lib.escape(trans_tag)}</span>
                  {refs_html}
                </div>
              </div>
            </article>""")
        sections_html.append(f'<section id="sec-{cat_key}"><h2>{html_lib.escape(cat_title)}（已出 {len(entries)} 张）</h2><div class="grid">{"".join(cards)}</div></section>')

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pal-Craft 全量美术资源审阅（{total_ready}/{total_planned} · 饥荒手绘木刻风）</title>
<style>
  :root {{ --bg: #14191b; --card: #1d2326; --border: #4d4336; --ink: #efe1c4; --muted: #a9a295; --gold: #cca34e; }}
  * {{ box-sizing: border-box; }}
  body {{ margin: 0; font: 14px/1.55 "PingFang SC","Microsoft YaHei",sans-serif; background: var(--bg); color: var(--ink); padding: 20px 4vw 60px; }}
  header {{ display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 14px; border-bottom: 2px solid var(--border); padding-bottom: 14px; margin-bottom: 16px; }}
  h1 {{ margin: 0; font-size: 21px; color: var(--gold); }}
  .lead {{ margin: 4px 0 0; color: var(--muted); font-size: 13px; }}
  .controls {{ display: flex; flex-wrap: wrap; gap: 8px; }}
  .controls button {{ background: #262e31; color: var(--ink); border: 1px solid var(--border); border-radius: 6px; padding: 6px 11px; cursor: pointer; font: inherit; }}
  .controls button.active {{ background: var(--gold); color: #1b1916; font-weight: 700; border-color: #ebd08f; }}
  nav.toc {{ display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 24px; }}
  nav.toc a {{ color: #e2c792; text-decoration: none; background: #1e2528; border: 1px solid #3c362d; padding: 5px 10px; border-radius: 5px; font-size: 13px; }}
  nav.toc a:hover {{ border-color: var(--gold); }}
  section {{ margin-bottom: 34px; }}
  h2 {{ font-size: 17px; color: #e2c792; margin: 0 0 14px; border-left: 4px solid var(--gold); padding-left: 10px; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(225px, 1fr)); gap: 14px; }}
  .compare-grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(370px, 1fr)); gap: 16px; }}
  .triple-grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(520px, 1fr)); gap: 16px; }}
  .compare-card {{ background: var(--card); border: 2px solid var(--gold); border-radius: 10px; overflow: hidden; }}
  .compare-pair {{ display: grid; grid-template-columns: 1fr 1fr; gap: 2px; background: #3b3328; }}
  .compare-triple {{ display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 2px; background: #3b3328; }}
  .compare-half {{ position: relative; border: 0; border-radius: 0; }}
  .compare-half .stage {{ height: 220px; }}
  .badge-ref, .badge-old, .badge-new {{ position: absolute; top: 8px; left: 8px; z-index: 2; font-size: 11px; padding: 2px 7px; border-radius: 4px; font-weight: 700; }}
  .badge-ref {{ background: rgba(45,94,77,.92); color: #d8f5e5; border: 1px solid #74c69d; }}
  .badge-old {{ background: rgba(68,54,48,.88); color: #d9c4b0; border: 1px solid #6b564a; }}
  .badge-new {{ background: rgba(196,154,68,.95); color: #191611; border: 1px solid #f2da9d; }}
  .card {{ background: var(--card); border: 1px solid var(--border); border-radius: 8px; overflow: hidden; cursor: zoom-in; transition: transform .15s, border-color .15s; }}
  .card:hover {{ transform: translateY(-2px); border-color: var(--gold); }}
  .stage {{ position: relative; height: 215px; display: flex; align-items: center; justify-content: center; padding: 12px; background: #14191b; transition: background .2s; }}
  body.bg-dusk .stage {{ background: #2d251e; }}
  body.bg-parchment .stage {{ background: #e8d8b7; }}
  body.bg-checker .stage {{
    background-color: #2b2f31;
    background-image: linear-gradient(45deg, #3c4245 25%, transparent 25%), linear-gradient(-45deg, #3c4245 25%, transparent 25%), linear-gradient(45deg, transparent 75%, #3c4245 75%), linear-gradient(-45deg, transparent 75%, #3c4245 75%);
    background-size: 20px 20px; background-position: 0 0, 0 10px, 10px -10px, -10px 0;
  }}
  .stage > img {{ max-width: 100%; max-height: 100%; object-fit: contain; }}
  .boss-mini {{ position: absolute; right: 6px; bottom: 6px; display: flex; gap: 4px; background: rgba(18,22,24,.78); padding: 3px; border-radius: 5px; border: 1px solid #4d4336; }}
  .boss-mini img {{ width: 38px; height: 38px; object-fit: contain; }}
  .info {{ padding: 10px 12px 12px; border-top: 1px solid #302d28; }}
  .info h3 {{ margin: 0 0 6px; font-size: 14px; color: var(--ink); word-break: break-all; }}
  .tags {{ display: flex; flex-wrap: wrap; gap: 4px; }}
  .tags span {{ font-size: 11px; padding: 2px 6px; border-radius: 4px; background: #283033; color: #c7c1b4; }}
  .tags span.pack {{ background: #362e23; color: #e2c792; }}
  .tags span.anchor {{ background: #47391e; color: #f0ca75; }}
  .tags span.ref {{ background: #243638; color: #8ec9c2; }}
  dialog {{ background: #1a2022; color: var(--ink); border: 2px solid var(--gold); border-radius: 10px; max-width: min(760px, 94vw); padding: 18px; }}
  dialog::backdrop {{ background: rgba(8,10,12,.82); }}
  .dlg-head {{ display: flex; justify-content: space-between; align-items: center; gap: 12px; margin-bottom: 12px; }}
  .dlg-stage {{ display: flex; justify-content: center; padding: 18px; border-radius: 6px; background: #14191b; margin-bottom: 12px; }}
  body.bg-dusk .dlg-stage {{ background: #2d251e; }}
  body.bg-parchment .dlg-stage {{ background: #e8d8b7; }}
  body.bg-checker .dlg-stage {{
    background-color: #2b2f31;
    background-image: linear-gradient(45deg, #3c4245 25%, transparent 25%), linear-gradient(-45deg, #3c4245 25%, transparent 25%), linear-gradient(45deg, transparent 75%, #3c4245 75%), linear-gradient(-45deg, transparent 75%, #3c4245 75%);
    background-size: 20px 20px; background-position: 0 0, 0 10px, 10px -10px, -10px 0;
  }}
  .dlg-stage img {{ max-width: 100%; max-height: 58vh; object-fit: contain; }}
  .dlg-prompt {{ font-size: 12px; color: var(--muted); background: #121618; padding: 10px; border-radius: 6px; max-height: 130px; overflow: auto; }}
</style>
</head>
<body class="bg-night">
<nav class="toc" aria-label="画廊切换"><a href="/game-review/" style="background:#cca34e;color:#191611;font-weight:700;padding:10px 16px">🎮 游戏实机截图</a><a href="/art-review/" aria-current="page">🎨 94 项木刻底图</a><a href="/">🌐 HTML 交互演示</a></nav>
<header>
  <div>
    <h1>Pal-Craft · 全量美术资源审阅画廊（已同步 {total_ready} / {total_planned} 张）</h1>
    <p class="lead">路线 A：纯正饥荒手绘木刻风（中性平和表情）· 点击任意卡片看 1:1 大图与提示词 · Boss 卡右下角附自动派生剪影/通关章预览</p>
  </div>
  <div class="controls">
    <button class="active" data-bg="bg-night">饥荒黑夜</button>
    <button data-bg="bg-dusk">黄昏暖暗</button>
    <button data-bg="bg-parchment">暖羊皮纸</button>
    <button data-bg="bg-checker">透明网格</button>
  </div>
</header>
<nav class="toc">{''.join(nav_links)}</nav>
{''.join(sections_html)}
<dialog id="lb">
  <div class="dlg-head">
    <div><strong id="lb-title"></strong><div id="lb-meta" class="lead"></div></div>
    <button id="lb-close" style="background:#333a3d;color:#efe1c4;border:1px solid #665846;border-radius:5px;padding:6px 12px;cursor:pointer;">关闭 (Esc)</button>
  </div>
  <div class="dlg-stage"><img id="lb-img" alt=""></div>
  <div class="dlg-prompt" id="lb-prompt"></div>
</dialog>
<script>
  document.querySelectorAll(".controls button").forEach(btn => {{
    btn.onclick = () => {{
      document.body.className = btn.dataset.bg;
      document.querySelectorAll(".controls button").forEach(b => b.classList.toggle("active", b === btn));
    }};
  }});
  const lb = document.getElementById("lb");
  document.getElementById("lb-close").onclick = () => lb.close();
  lb.addEventListener("click", e => {{ if (e.target === lb) lb.close(); }});
  document.querySelectorAll(".card").forEach(c => {{
    c.onclick = () => {{
      document.getElementById("lb-title").textContent = c.dataset.title;
      document.getElementById("lb-meta").textContent = c.dataset.meta;
      document.getElementById("lb-img").src = c.dataset.img;
      document.getElementById("lb-prompt").textContent = "Prompt: " + c.dataset.prompt;
      lb.showModal();
    }};
  }});
</script>
</body>
</html>
"""
    (DEST / "index.html").write_text(page, encoding="utf-8")
    os.system(f"chmod -R a+rX {DEST}")
    print(f"Published {total_ready}/{total_planned} assets to {DEST} (v={ver})")


if __name__ == "__main__":
    main()
