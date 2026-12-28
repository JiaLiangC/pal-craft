#!/usr/bin/env python3
"""Small offline identity sheets for the four Pal-Craft pilot companions.

Only animation poses come from the local game; every texture is a project
asset. The distance ruler samples nominal motion, not recorded world travel.

python3 tools/pilot_preview.py --out /tmp/pc-pilot
python3 tools/pilot_preview.py --only pigman --anim-dir /tmp/pc-stage/anim --out /tmp/pc-review
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from functools import cached_property, lru_cache
from hashlib import sha256
from io import BytesIO
import math
import os
from pathlib import Path
import re
import sys
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFont, ImageOps

from beefalo_plate import BASE_RATIO, CHARGE_RATIO
from build_handdrawn_batch2 import read_animations
from coat_art import master
from layer_cut import cut_source
from native_catalog import HIDDEN
from vanilla_skin import ROOT, DEFAULT_DST, animations, composite, ident, load_build


# Native bank, layout archives, idle, movement, nominal speed, raster oversampling.
PILOTS = {
    "beefalo": ("皮弗娄牛", ("beefalo_basic", "beefalo_actions"), "idle_loop", "walk_loop", 2, .33),
    "pigman": ("猪人", ("ds_pig_basic", "ds_pig_actions", "ds_pig_attacks"), "idle_loop", "walk_loop", 2, .53),
    "hound": ("猎犬", ("hound_basic",), "idle", "run_loop", 4, .45),
    "bee": ("蜜蜂", ("bee",), "idle", "walk_loop", 2, 1.28),
}
EXTRAS = {
    "beefalo": ("商队头牛", "beefalo_caravan", "pc_beefalo_caravan_skin"),
    "pigman": ("林场领班", "pigman_foreman", "pc_pigman_forest_foreman_skin"),
    "hound": ("群猎头犬", "hound_alpha", "pc_hound_alpha_skin"),
    "bee": ("圣蜜医蜂", "bee_medic", "pc_bee_holy_honey_healer_skin"),
}
WIDTH, ROW, HEADER = 960, 173, 52
BOTTOM = 112
SADDLE = ident("swap_saddle")
CHOP = "pc_pigman_chop_anim"
CHOP_CLIPS = ("pc_pigman_chop", "pc_pigman_foreman_chop")
CHARGE = "pc_buddy_beefalo"
BEEFALO_DELTAS = {
    "pc_beefalo_caravan_skin": "商队头牛",
    "pc_beefalo_iron_skin": "铁角护卫",
}
ACCESSORIES = {"pc_prop_cargo_logs", CHARGE, "pc_buddy_bee_holy_honey_healer"}
INK, GOLD, PAPER = "#25352f", "#eac283", "#ded0b0"


@lru_cache(maxsize=8)
def font(size, bold=False):
    suffix = "Bold" if bold else "Regular"
    path = Path("/usr/share/fonts/opentype/noto") / f"NotoSansCJK-{suffix}.ttc"
    return ImageFont.truetype(str(path), size, index=2)


@dataclass
class Tile:
    label: str
    image: Image.Image | None
    # Bounds relative to the actor's root. Masters have no in-game pivot.
    box: tuple[int, int, int, int] | None = None
    accent: bool = False


class Board:
    def __init__(self, kind, dst, folder, aux=None, *, previous_coat=False):
        self.kind = kind
        self.previous_coat = previous_coat
        self.name, self.sources, self.idle, self.walk, self.speed, self.zoom = PILOTS[kind]
        self.folder = folder
        self.aux = aux
        self.skin = f"pc_{kind}_skin"
        self.form, self.art, self.branch = EXTRAS[kind]
        self.dst = dst / "data/anim"
        self.layouts = {}
        self.builds = {}
        self.tracks = {}
        self.missing = set()
        self.zip_sha256 = {}
        self.rows = []
        self.digest = sha256()
        for source in self.sources:
            # animations() reads anim.bin only. No native build or atlas fallback.
            for name, mask, fps, poses in animations(self.dst / (source + ".zip")):
                self.layouts.setdefault(name, []).append((mask, fps, poses))

    def asset(self, name):
        if not name.startswith("pc_"):
            raise ValueError(f"Not a project build: {name}")
        path = self.folder / (name + ".zip")
        if self.aux and name in ACCESSORIES and not path.is_file():
            path = self.aux / path.name
        if not path.is_file():
            self.missing.add(path.name)
            return None
        if name not in self.zip_sha256:
            self.zip_sha256[name] = sha256(path.read_bytes()).hexdigest()
        return path

    def build(self, name):
        if name not in self.builds:
            path = self.asset(name)
            if not path:
                return None
            self.digest.update(bytes.fromhex(self.zip_sha256[name]))
            build, textures = load_build(path)
            if build.name != name:
                raise ValueError(f"{path.name}: wrong build {build.name!r}")
            self.builds[name] = build, textures
        return self.builds[name]

    @cached_property
    def bee_ratio(self):
        # A partial roster can have a different height from the installed
        # catalogue. Use its own local metrics, or measure the loaded ZIP.
        path = self.folder.parent / "scripts/palcraft/native_catalog.lua"
        catalog = path.read_text(encoding="utf-8") if path.is_file() else ""
        match = re.search(r"^    bee = \{(.*?)^    \},", catalog, re.M | re.S)
        height = match and re.search(r"^        height = ([\d.]+)", match[1], re.M)
        if height:
            native = float(height[1])
        else:
            idle = self.pose("原生侧向", self.idle)
            if not idle.image:
                return None
            native = idle.image.height / self.zoom
        source = (ROOT / "scripts/palcraft/native_rig.lua").read_text(encoding="utf-8")
        painted = re.search(r"M\.PaintHeight\s*=\s*\{[^}]*?\bbee\s*=\s*([\d.]+)", source)
        if not painted:
            raise ValueError("Bee support has no registered hand-painted reference height")
        return native / float(painted[1])

    def clip(self, name, facing, pack=None):
        if pack is None:
            for mask, fps, frames in self.layouts.get(name, []):
                if mask & facing:
                    return fps, frames
            raise ValueError(f"Missing native {self.kind}:{name} facing {facing}")
        if pack not in self.tracks:
            path = self.asset(pack)
            if not path:
                return None
            with ZipFile(path) as archive:
                raw = archive.read("anim.bin")
            self.digest.update(sha256(raw).digest())
            self.tracks[pack] = read_animations(raw)
        item = self.tracks[pack].get(name)
        bank = "pigman" if pack == CHOP else pack
        if not item or item["bank"] != ident(bank) or not item["facing"] & facing:
            raise ValueError(f"{pack}: missing {bank}:{name} facing {facing}")
        return item["fps"], item["frames"]

    def pose(self, label, action, frame=0, *, facing=1, skin=None, pack=None, cargo=None, accent=False):
        requested = skin or pack or self.skin
        delta = self.kind == "beefalo" and not pack and requested in BEEFALO_DELTAS
        source = self.build(self.skin if delta else requested)
        track = self.clip(action, facing, pack)
        if not source or not track:
            return Tile(label, None)
        build, textures = source
        _, frames = track
        if not 0 <= frame < len(frames):
            raise ValueError(f"{action}: frame {frame} not present ({len(frames)} frames)")
        _, layers = frames[frame]
        hidden = {ident(k) for k in HIDDEN.get(self.kind, ())} if not pack else set()
        hidden.update(ident(k) for k in ("HEAT", "slot_charge", "slot_impact", "slot_head",
                                         "slot_cargo", "slot_cargo_half", "slot_pack", "slot_gear"))
        if not cargo:
            hidden.add(ident("SADDLE"))
        layers = [r for r in layers if r[2] not in hidden and (cargo or r[0] != SADDLE)]
        overrides = {}
        if delta:
            # SetBuild(base) + AddOverrideBuild(form) replaces whole symbols.
            # Keep each replacement on its own atlas; UVs are not shared.
            replacement = self.build(requested)
            if not replacement:
                return Tile(label, None)
            overrides = {ident(symbol): (*replacement, symbol) for symbol in replacement[0].frames}
        if cargo:
            load = self.build("pc_prop_cargo_logs")
            if not load:
                return Tile(label, None)
            override = "native_cargo_" + cargo
            indices = {r[1] for r in layers if r[0] == SADDLE}
            if not indices or not indices <= {f[0] for f in load[0].frames[override]}:
                raise ValueError(f"{action}/{facing}: no matching {override} saddle socket")
            overrides[SADDLE] = (*load, override)
        if pack == CHOP:
            if not any(r[0] == ident("pc_chop_body") for r in layers) or "pc_chop_body" not in build.frames:
                raise ValueError(f"{build.name}: missing pc_chop_body for {action}")

        scale = self.zoom
        if action == "sig_charge":
            scale *= CHARGE_RATIO
        elif build.name == "pc_beefalo_skin":
            scale *= BASE_RATIO
        if pack == "pc_buddy_bee_holy_honey_healer":
            if not self.bee_ratio:
                return Tile(label, None)
            scale *= self.bee_ratio
        # composite normally recentres each pose. Keep one origin for the
        # whole sheet, so crops cannot disguise a slipping foot or growing arm.
        cx, cy = 320, 390
        bounds = (0, (520-18-cy)/scale, 0, 0)
        canvas = composite(build, textures, (bounds, layers), (cx*2, 520), scale, overrides=overrides)
        box = canvas.getchannel("A").getbbox()
        if not box or min(box[0], box[1], canvas.width-box[2], canvas.height-box[3]) <= 0:
            raise ValueError(f"{requested}:{action}[{frame}] empty or clipped")
        x, y, r, b = box
        return Tile(label, canvas.crop(box), (x-cx, y-cy, r-cx, b-cy), accent)

    def sequence(self, title, action, samples, contact, *, pack=None, skin=None, pre=None):
        track = self.clip(action, 1, pack)
        lead = self.clip(pre, 1) if pre else None
        count = len(lead[1]) if lead else 0
        cells = []
        for n in samples:
            clip, frame = (pre, n) if n < count else (action, n-count)
            marker = "动作标记" if self.kind == "bee" else "接触帧"
            label = f"F{n:02}" + (" · " + marker if n == contact else "")
            cells.append(self.pose(label, clip, frame, pack=pack, skin=skin, accent=n == contact))
        source = pack or self.kind
        tag = (pre + " + " if pre else "") + action
        rate = f"{track[0]:g} fps" if track else "缺包"
        self.rows.append((title, f"{source} / {tag}   {rate}", cells))

    def collect(self):
        front, back = (64, 16) if self.kind == "beefalo" else (8, 2)
        # Some banks share a single physical idle clip between orientations.
        idle = self.clip(self.idle, 1)[1]
        same_front = self.clip(self.idle, front)[1] is idle
        same_back = self.clip(self.idle, back)[1] is idle
        shared = "待机 · 各向共用" if same_back else "待机 · 正侧共用"
        middle = self.pose("原生侧向", self.idle)
        if same_front:
            middle = self.pose("侧向 · 飞行" if self.kind == "bee" else "侧向 · 步态起帧", self.walk)
        self.rows.append(("身份对照", f"{self.skin} / {self.idle}   +   {self.branch}", [
            Tile("基础母版", master(self.kind + "_base")),
            self.pose(shared if same_front else "原生正向", self.idle, facing=front),
            middle,
            self.pose("共用待机 · 末帧", self.idle, len(idle)-1) if same_back else
                self.pose("原生背向", self.idle, facing=back),
            Tile(self.form + " · 母版", master(self.art)),
            self.pose(self.form + " · 侧向", self.idle, skin=self.branch),
        ]))
        fps, frames = self.clip(self.walk, 1)
        walk = []
        for i in range(6):
            distance = i * 4 / 5
            frame = math.floor(distance / self.speed * fps + 1e-6) % len(frames)
            walk.append(self.pose(f"{distance:.1f} · F{frame:02}", self.walk, frame))
        self.rows.append(("飞行" if self.kind == "bee" else "行进",
                          f"{self.walk}   {fps:g} fps   /   4 单位标尺 · 标称速度 {self.speed}，非实测位移", walk))
        if self.kind == "beefalo":
            poses = [("空载", 1, None), ("半载", 1, "half"), ("满载", 1, "full"),
                     ("满载 · 正向", 64, "full"), ("满载 · 背向", 16, "full"), ("卸空", 1, None)]
            self.rows.append(("商队鞍包", "walk_loop F18   /   swap_saddle · pc_prop_cargo_logs   /   挂件示意", [
                self.pose(label, self.walk, 18, skin=self.branch, facing=face, cargo=load)
                for label, face, load in poses]))
            self.sequence("基础牛 · 手绘冲撞", "sig_charge", [0, 6, 13, 16, 18, 31], 16, pack=CHARGE)
        elif self.kind == "pigman":
            for name, clip, skin in zip(("基础猪人", self.form), CHOP_CLIPS, (self.skin, self.branch)):
                self.sequence(name + " · 同库伐木", clip, [0, 7, 14, 15, 16, 29], 15,
                              skin=skin, pack=CHOP)
        elif self.kind == "hound":
            self.sequence("原生普通咬击", "atk", [0, 8, 13, 16, 18, 22], 16, pre="atk_pre")
            self.sequence("群猎扑击 · 原生扑跃", "jump_pst", [0, 5, 8, 9, 12, 19], 9, pre="jump")
        else:
            self.sequence("花圃 · 原生降落", "land", [0, 7, 13, 16, 21, 30], 16)
            medic = "pc_buddy_bee_holy_honey_healer"
            self.sequence("蜂医 · 急救共用姿态", "guard", [0, 5, 11, 12, 15, 23], 12, pack=medic)

    def seams(self):
        last_idle = len(self.clip(self.idle, 1)[1]) - 1
        rows = []
        for label, clip, skin in zip(("基础猪人", self.form), CHOP_CLIPS, (self.skin, self.branch)):
            track = self.clip(clip, 1, CHOP)
            end = len(track[1]) - 1 if track else 29
            cells = [self.pose(f"待机末帧 · F{last_idle:02}", self.idle, last_idle, skin=skin)]
            for name, frame in (("起手", 0), ("接触", 15), ("收招", end)):
                cells.append(self.pose(f"{name} · F{frame:02}", clip, frame, skin=skin, pack=CHOP, accent=frame == 15))
            cells.append(self.pose("恢复待机 · F00", self.idle, skin=skin))
            rows.append((label, f"{self.idle}  →  {clip}  →  {self.idle}   /   {skin}", cells))
        return self.layout(rows, "伐木接缝 · 同倍率同原点")

    def charge_cel(self, frame):
        # A held body occupies more than one game frame. Report the 1-based
        # illustration number from the actual animation, never frame // 2.
        track = self.clip("sig_charge", 1, CHARGE)
        if not track:
            return None
        _, layers = track[1][frame]
        return next(index + 1 for key, index, *_ in layers if key == ident("body"))

    def charge_seam(self):
        _, idle = self.clip(self.idle, 1)
        seam = [self.pose(f"待机末 · F{len(idle)-1:02}", self.idle, len(idle)-1)]
        for n in (0, 3, 16, 31):
            cel = self.charge_cel(n)
            label = f"冲撞 F{n:02}" + (f" · 原画{cel:02}" if cel is not None else "")
            seam.append(self.pose(label, "sig_charge", n, pack=CHARGE, accent=n in (3, 16)))
        seam.append(self.pose("恢复待机 · F00", self.idle))
        return "冲撞接缝", f"{self.skin} / {self.idle}  →  {CHARGE} / sig_charge  →  {self.idle}", seam

    def beefalo_forms(self):
        samples = [
            ("待机", self.idle, 71, 1), ("侧向行走", self.walk, 18, 1),
            ("背向行走", self.walk, 18, 16), ("奔跑", "run_loop", 5, 1),
            ("吃草", "graze_loop", 15, 1), ("普攻", "atk", 11, 1),
        ]
        rows = []
        for skin, title in [(self.skin, "基础牛"), *BEEFALO_DELTAS.items()]:
            source = self.skin if skin == self.skin else f"{self.skin} + {skin}"
            cells = [self.pose(f"{label} · F{n:02}", action, n, facing=face, skin=skin)
                     for label, action, n, face in samples]
            rows.append((title, source, cells))
        return self.layout(rows, "三形态 · 同倍率同原点")

    def beefalo_seams(self):
        idle_fps, idle = self.clip(self.idle, 1)
        pre = len(self.clip("atk_pre", 1)[1])
        attack_contact = 15 - pre
        rows = [self.charge_seam()]

        def pair(action, label, middle=None):
            _, poses = self.clip(action, 1)
            frame = len(poses)-1 if middle is None else middle
            return [self.pose(f"{label} · F{n:02}", action, n) for n in (0, frame)]

        shared = self.clip(self.idle, 64)[1] is idle
        rows.append(("原生六向 · 朝向样本", f"{self.skin} / {self.idle} · {self.walk}   {idle_fps:g} fps", [
            self.pose("正侧共用 · F00" if shared else "侧向待机 · F00", self.idle),
            self.pose("背向待机 · F00", self.idle, facing=16),
            self.pose("行进起步 · F00", self.walk),
        ] + [self.pose(f"{name}行进 · F18", self.walk, 18, facing=mask)
             for name, mask in (("正", 64), ("侧", 1), ("背", 16))]))
        rows.append(("吃草与奔跑", f"{self.skin} / graze_loop · run_loop", [
            self.pose(f"{label} · F{n:02}", clip, n)
            for label, clip, samples in (("吃草", "graze_loop", (0, 15, 27)), ("奔跑", "run_loop", (0, 5, 11)))
            for n in samples]))
        rows.append(("原生普攻", f"{self.skin} / atk_pre + atk    合段 F15 = atk F{attack_contact:02}",
                     pair("atk_pre", "蓄力") + [
                         self.pose(f"atk · F{n:02}", "atk", n, accent=n == attack_contact)
                         for n in (0, attack_contact, attack_contact+3, len(self.clip("atk", 1)[1])-1)]))
        rows.append(("卧倒与醒来", f"{self.skin} / sleep_pre · sleep_loop · sleep_pst",
                     pair("sleep_pre", "卧倒") + pair("sleep_loop", "熟睡", len(self.clip("sleep_loop", 1)[1])//2)
                     + pair("sleep_pst", "醒来")))
        return self.layout(rows, "同倍率同原点 · F 为片段内游戏帧")

    def beefalo_layers(self):
        if self.charge_cel(3) != 2:
            raise ValueError("sig_charge F03 no longer references the second illustration")
        recipe = ROOT / ".agents/skills/pal-craft-art-layers/references/beefalo-f03.json"
        original, parts, _, digest = cut_source(
            ROOT / "art_raw/pets_hd/beefalo_charge.png", recipe, (4, 4), 1)
        labels = {"body": "躯干与背峰", "tail": "尾巴", "feet": "蹄簇",
                  "head": "头部与头鬃", "horn": "近角", "horn_far": "远角"}
        if parts.keys() != labels.keys():
            raise ValueError(f"Unexpected static layer set for {recipe.name}")
        # Composite at source resolution. Every cutout keeps the same crop
        # and scale, including the small far horn and the disconnected hooves.
        joined = Image.new("RGBA", original.size)
        for layer in parts.values():
            joined.alpha_composite(layer)
        box = original.getchannel("A").getbbox()
        cells = [Tile("冲撞原稿", original.crop(box)), Tile("原位静态重组", joined.crop(box))]
        cells.extend(Tile(labels[key], part.crop(box)) for key, part in parts.items())
        samples = [
            ("待机", self.idle, 71), ("行走", self.walk, 18), ("跑步", "run_loop", 5),
            ("普攻", "atk", 9), ("吃草", "graze_loop", 15), ("吼叫", "bellow", 15),
        ]
        poses = [self.pose(f"{title} · F{n:02}", action, n) for title, action, n in samples]
        return self.layout([
            ("侧身低头 · 冲撞 F03", f"beefalo_charge.png  /  第 2 格 · 原有 32 帧手绘未改  /  {digest[:9]}", cells[:4]),
            ("静态可见区 · 六层", "只拆原稿可见像素，未补遮挡。蹄簇不是四条独立的腿。", cells[4:]),
            ("实际装配 · 原生动作", f"{self.skin}  /  日常与低头视角不同，上方静态拆层不等于最终装配。", poses),
        ], "冲撞原稿分层与日常姿势")

    def layout(self, rows, name):
        narrowest = WIDTH // max(len(cells) for _, _, cells in rows)
        image = Image.new("RGB", (WIDTH, HEADER + len(rows)*ROW), PAPER)
        pen = ImageDraw.Draw(image)
        pen.rectangle((0, 0, WIDTH, HEADER-1), fill=INK)
        pen.text((16, 23), self.name + "  /  " + name, font=font(21, True), fill=PAPER, anchor="lm")
        status = "项目 ZIP" if self.folder.resolve() == ROOT / "anim" and not self.aux else "暂存 ZIP"
        if self.missing:
            status = f"未交付 {len(self.missing)} 包"
        pen.text((WIDTH-14, 23), f"离线合成 · 非实机 / 不含 FX 与结算   |   {status}   {self.digest.hexdigest()[:9]}",
                 font=font(14), fill=GOLD, anchor="rm")
        boxes = [tile.box for _, _, cells in rows for tile in cells if tile.box]
        if boxes:
            x, y = min(b[0] for b in boxes), min(b[1] for b in boxes)
            r, b = max(b[2] for b in boxes), max(b[3] for b in boxes)
            ratio = min((narrowest-12)/(r-x), BOTTOM/(b-y))
            oy = (BOTTOM-(y+b)*ratio)/2
        for j, (title, source, cells) in enumerate(rows):
            cell = WIDTH // len(cells)
            if boxes:
                ox = (cell-(x+r)*ratio)/2
            top = HEADER + j * ROW
            pen.rectangle((0, top, WIDTH, top+29), fill="#bcaa84")
            pen.text((14, top+14), title, font=font(15, True), fill=INK, anchor="lm")
            pen.text((WIDTH-14, top+14), source, font=font(13), fill=INK, anchor="rm")
            for i, tile in enumerate(cells):
                left, base = i*cell, top+35
                tone = "#ebe2cb" if (i+j) % 2 else "#dfd2b7"
                if tile.accent:
                    tone = "#f1d395"
                pen.rectangle((left, top+30, left+cell-1, top+ROW-1), fill=tone)
                if tile.image is None:
                    pen.text((left+cell/2, base+BOTTOM/2), "未交付", fill="#8c4936", font=font(17), anchor="mm")
                elif tile.box:
                    a, t, _, _ = tile.box
                    art = tile.image.resize(tuple(max(1, round(n*ratio)) for n in tile.image.size),
                                            Image.Resampling.LANCZOS)
                    px, py = left+round(ox+a*ratio), base+round(oy+t*ratio)
                    foot = base+round(oy)
                    if base <= foot <= base+BOTTOM:
                        pen.line((left+5, foot, left+cell-5, foot), fill="#b4a480")
                        pen.line((left+round(ox),foot-3,left+round(ox),foot+3),fill="#806a47")
                    image.paste(art, (px, py), art)
                else:
                    art = ImageOps.contain(tile.image, (cell-12, BOTTOM), Image.Resampling.LANCZOS)
                    image.paste(art, (left+(cell-art.width)//2, base+(BOTTOM-art.height)//2), art)
                pen.text((left+cell/2, top+ROW-14), tile.label, font=font(13, tile.accent), fill=INK, anchor="mm")
        return image


def save_thumb(image, path):
    for quality in range(86, 30, -6):
        data = BytesIO()
        image.save(data, "WEBP", quality=quality, method=5)
        if data.tell() < 120_000:
            path.write_bytes(data.getvalue())
            return data.tell()
    raise ValueError(f"Could not fit {path.name} under 120 KB")


def export_boards(board, out, *, include_layers=False):
    def emit(name, image):
        path = out / (name + ".webp")
        print(f"{path}: {save_thumb(image, path):,} bytes", flush=True)
        return path

    paths = []
    # Fingerprint the base seam independently of the optional caravan assets.
    if board.kind == "beefalo":
        paths.append(emit("beefalo-seams", board.beefalo_seams()))
        if include_layers:
            paths.append(emit("beefalo-layers", board.beefalo_layers()))
    board.collect()
    paths.append(emit(board.kind, board.layout(board.rows, "身份与动作")))
    if board.kind == "beefalo":
        paths.append(emit("beefalo-forms", board.beefalo_forms()))
    if board.kind == "pigman":
        paths.append(emit("pigman-seams", board.seams()))
    return paths


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--out", type=Path, required=True, help="Output directory for small WebP boards")
    cli.add_argument("--anim-dir", type=Path, default=ROOT / "anim", help="Project ZIP directory (no fallback)")
    cli.add_argument("--aux-dir", type=Path, help="Optional source for existing cargo, charge and bee support packs only")
    cli.add_argument("--dst", type=Path, default=Path(os.environ.get("DST_DIR", DEFAULT_DST)))
    cli.add_argument("--only", nargs="+", choices=tuple(PILOTS), default=list(PILOTS))
    args = cli.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for kind in args.only:
        board = Board(kind, args.dst, args.anim_dir, args.aux_dir)
        export_boards(board, args.out)
        if board.missing:
            print(f"{kind}: 未交付，未使用替代资源: {', '.join(sorted(board.missing))}", file=sys.stderr)


if __name__ == "__main__":
    main()
