#!/usr/bin/env python3
"""
Build and publish the Pal-Craft art review gallery from art_raw/ into /srv/pal-craft-preview/art-review/
as fast-loading transparent WebP previews, including automatic Boss silhouettes and cleared seals.
"""
from __future__ import annotations

import html as html_lib
import json
import subprocess
import sys
import time
from pathlib import Path
from PIL import Image, ImageDraw

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
from preview_portal import navigation, thumbnail
SRC = REPO / "art_raw"
DEST = Path("/srv/pal-craft-preview/art-review")
IMG_DEST = DEST / "img"

MANIFESTS = [
    ("0.8 MVP", REPO / "tools/art/mvp-0.8.json"),
    ("0.9 强敌包", REPO / "tools/art/pack-0.9.json"),
    ("0.10 终局全图鉴", REPO / "tools/art/pack-0.10.json"),
    ("Tier-C 全量手绘补齐", REPO / "tools/art/pack-tierc.json"),
    ("花艺图鉴", REPO / "tools/art/flowers.json"),
]

CATEGORY_LABELS = {
    "flowers": "18 种花谱花卉",
    "pets": "27 基础伙伴 · 青金双叶契约",
    "evolved": "44 全分支二阶正式进化",
    "shiny": "27 种伙伴特殊变异原画",
    "buildings": "12 营地木刻建筑（含 Lv.5 终极监工台）",
    "spheres": "6 契约精灵球",
    "gear": "15 携带装备与贡箱",
    "supplies": "7 营地补给、四季核心与球袋",
    "props": "4 劳作挂件与货舱道具",
    "bosses": "16 四阶 Boss 头像卡（含 32 剪影/通关章）",
    "ui": "3 木刻羊皮纸 UI 套件",
}


def save_webp(src_png: Path, dst_webp: Path) -> None:
    if dst_webp.exists() and dst_webp.stat().st_mtime_ns >= src_png.stat().st_mtime_ns:
        return
    with Image.open(src_png) as im:
        pending = dst_webp.with_suffix(".pending")
        im.save(pending, format="WEBP", quality=92, method=6)
        pending.replace(dst_webp)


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
    seen = set()
    # Use the same species, names and nectar tiers as the in-game selector.
    flower_rows = subprocess.check_output([
        "lua", "-e", 'package.path="scripts/?.lua;"..package.path;'
        'for _,f in ipairs(require("palcraft/flowers").Pool) do print("flower_"..f.id,f.name,f.tier) end'
    ], cwd=REPO, text=True).splitlines()
    flowers = {}
    for row in flower_rows:
        key, name, tier = row.split("\t")
        quality = ("普通", "优良", "稀有", "传说")[int(tier) - 1]
        flowers[key] = " · ".join((name, quality, "蜜源" if int(tier) <= 2 else "观赏"))

    for pack_label, mpath in MANIFESTS:
        data = json.loads(mpath.read_text(encoding="utf-8"))
        for it in data.get("items", []):
            assert it["out"] not in seen, it["out"]
            seen.add(it["out"])
            src_png = SRC / it["out"]
            cat = it.get("category", data.get("defaults", {}).get("category", "props"))
            if cat == "pets":
                if it["id"].endswith("_shiny"):
                    cat = "shiny"
                elif src_png.stem.startswith("evo_") or src_png.stem in {
                    "pigman_foreman", "beefalo_caravan", "hound_alpha", "firehound_chef", "icehound_warden", "bee_medic"
                }:
                    cat = "evolved"
            if cat not in grouped:
                grouped[cat] = []
            stem = it["out"].replace("/", "_").rsplit(".", 1)[0]
            webp_name = f"{stem}.webp"
            total_planned += 1
            if not src_png.is_file():
                raise FileNotFoundError(src_png)
            save_webp(src_png, IMG_DEST / webp_name)
            thumbnail(src_png, DEST / "thumb", webp_name, (288, 256))
            meta_p = src_png.with_suffix(".png.json")
            meta = json.loads(meta_p.read_text(encoding="utf-8")) if meta_p.is_file() else {}
            total_ready += 1
            entry = {
                "id": flowers[it["id"]] if cat == "flowers" else it["id"],
                "pack": pack_label,
                "cat": cat,
                "webp": webp_name,
                "size": meta.get("final_size", it.get("resize", data.get("defaults", {}).get("resize", ""))),
                "model": meta.get("model", it.get("model", "")),
                "trans": meta.get("transparent_pct"),
                "refs": [Path(r).name for r in meta.get("refs", it.get("refs", []))],
                "prompt": meta.get("prompt", it.get("prompt", "")),
                "short": it.get("prompt", "")[:90],
            }
            if cat == "bosses":
                sil_name, clr_name = derive_boss_variants(src_png, stem)
                for badge in (sil_name, clr_name):
                    thumbnail(IMG_DEST / badge, DEST / "thumb", badge, (80, 80))
                entry["boss_sil"] = sil_name
                entry["boss_clr"] = clr_name
            grouped[cat].append(entry)

    assert total_ready == total_planned == 179
    assert {k: len(v) for k, v in grouped.items()} == dict(
        flowers=18, pets=27, evolved=44, shiny=27, buildings=12, spheres=6, gear=15, supplies=7, props=4, bosses=16, ui=3
    )
    sections_html = []
    nav_links = []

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
                    f'<img src="thumb/{e["boss_sil"]}?v={ver}" title="未击败剪影" alt="剪影" loading="lazy">'
                    f'<img src="thumb/{e["boss_clr"]}?v={ver}" title="击败通关章" alt="通关" loading="lazy">'
                    f'</div>'
                )
            cards.append(f"""
            <article class="card" data-pack="{html_lib.escape(e['pack'])}" data-img="img/{e['webp']}?v={ver}" data-title="{html_lib.escape(e['id'])}" data-meta="{html_lib.escape(f"{e['pack']} · {e['model']} · {e['size']} · {trans_tag}")}" data-prompt="{html_lib.escape(e['prompt'])}">
              <div class="stage"><img src="thumb/{e['webp']}?v={ver}" alt="{html_lib.escape(e['id'])}" loading="lazy">{boss_extra}</div>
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
        notice = ''
        if cat_key == 'pets':
            notice = ('<p class="archive-note">本组用于核对青金编绳和双叶结。猎犬立绘早于圆眼修订，'
                      '不能用来判断游戏中的眼形和步态。'
                      '<a href="/game-review/outfits.html#hound">查看四种猎犬与九个分支的圆眼装配图 →</a></p>')
        sections_html.append(f'<section id="sec-{cat_key}"><h2>{html_lib.escape(cat_title)}（已出 {len(entries)} 张）</h2>{notice}<div class="grid">{"".join(cards)}</div></section>')

    index = DEST / "index.html"
    portal = navigation("/art-review/")
    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pal-Craft 美术原画库（{total_ready}/{total_planned}）</title>
<style>
  :root {{ --bg: #14191b; --card: #1d2326; --border: #4d4336; --ink: #efe1c4; --muted: #a9a295; --gold: #cca34e; }}
  * {{ box-sizing: border-box; }}
  body {{ margin: 0; font: 14px/1.55 "PingFang SC","Microsoft YaHei",sans-serif; background: var(--bg); color: var(--ink); padding: 20px 4vw 60px; }}
  header {{ display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 14px; border-bottom: 2px solid var(--border); padding-bottom: 14px; margin-bottom: 16px; }}
  h1 {{ margin: 0; font-size: 21px; color: var(--gold); }}
  .lead {{ margin: 4px 0 0; color: var(--muted); font-size: 13px; }}
  .archive-note {{ background: #253431; padding: 12px 16px; line-height: 1.8; }}
  .archive-note a {{ color: #ffda8c; display: inline-block; margin-right: 6px; }}
  .controls {{ display: flex; flex-wrap: wrap; gap: 8px; }}
  .controls button {{ background: #262e31; color: var(--ink); border: 1px solid var(--border); border-radius: 6px; padding: 6px 11px; cursor: pointer; font: inherit; }}
  .controls button.active {{ background: var(--gold); color: #1b1916; font-weight: 700; border-color: #ebd08f; }}
  nav.toc {{ display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 24px; }}
  nav.toc a {{ color: #e2c792; text-decoration: none; background: #1e2528; border: 1px solid #3c362d; padding: 5px 10px; border-radius: 5px; font-size: 13px; }}
  nav.toc a:hover {{ border-color: var(--gold); }}
  section {{ margin-bottom: 34px; }}
  h2 {{ font-size: 17px; color: #e2c792; margin: 0 0 14px; border-left: 4px solid var(--gold); padding-left: 10px; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(225px, 1fr)); gap: 14px; }}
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
  .tags span:empty {{ display: none; }}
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
{portal}
<header>
  <div>
    <h1>Pal-Craft · 美术原画库（已同步 {total_ready} / {total_planned} 张）</h1>
    <p class="lead">基础伙伴 27 / 进化分支 44 / 特殊变异 27 / 蝴蝶专属花卉 18。这里保存设计原稿，不是游戏当前装配。</p>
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
      document.getElementById("lb-prompt").textContent = c.dataset.prompt;
      lb.showModal();
    }};
  }});
</script>
</body>
</html>
"""
    staged = index.with_suffix(".html.tmp")
    staged.write_text(page, encoding="utf-8")
    staged.chmod(0o644)
    staged.replace(index)
    print(f"Published {total_ready}/{total_planned} assets to {DEST} (v={ver})")


if __name__ == "__main__":
    main()
