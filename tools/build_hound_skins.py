#!/usr/bin/env python3
"""Print the thirteen Pal-Craft hound coats on the four-facing hound rig."""
import argparse
import os
from pathlib import Path

from coat_art import master, print_override
from hound_plate import HoundPlate
from vanilla_skin import ROOT, DEFAULT_DST, clip, composite, load_build, sheet, write_skin


# Native build name is the first field for asset_contracts. The actual printing
# templates are project-side build_only archives, never game sprite sheets.
SKINS = {
    "pc_hound_skin": ("hound", "hound_base.png", "base"),
    "pc_firehound_skin": ("hound_red", "firehound_base.png", "fire"),
    "pc_icehound_skin": ("hound_ice", "icehound_base.png", "ice"),
    "pc_frostfirehound_skin": ("hound", "frostfire_hound_base.png", "split"),
    "pc_hound_alpha_skin": ("hound", "hound_alpha.png", "alpha"),
    "pc_firehound_chef_skin": ("hound_red", "firehound_chef.png", "chef"),
    "pc_icehound_warden_skin": ("hound_ice", "icehound_warden.png", "warden"),
    "pc_hound_flame_wolf_skin": ("hound", "evo_hound_flame_wolf.png", "flame"),
    "pc_hound_lunar_wolf_skin": ("hound", "evo_hound_lunar_wolf.png", "lunar"),
    "pc_hound_shadow_hound_skin": ("hound", "evo_hound_shadow_hound.png", "shadow"),
    "pc_firehound_ash_hound_skin": ("hound_red", "evo_firehound_ash_hound.png", "ash"),
    "pc_icehound_frost_fang_skin": ("hound_ice", "evo_icehound_frost_fang.png", "fang"),
    "pc_frostfirehound_dual_temperature_keeper_skin":
        ("hound", "evo_frostfirehound_dual_temperature_keeper.png", "keeper"),
}
TEMPLATES = {
    "flame": "pc_hound_skin", "lunar": "pc_hound_skin", "shadow": "pc_hound_skin",
    "ash": "pc_firehound_skin", "fang": "pc_icehound_skin", "keeper": "pc_frostfirehound_skin",
}


def preview(dst, output, skins):
    bank = dst / "data/anim/hound_basic.zip"
    poses = [(f"{action} {face}", clip(bank, action, face, frame))
             for action, face, frame in (("idle", 1, 0), ("idle", 8, 0), ("idle", 2, 0),
                                         ("run_loop", 1, 5), ("atk", 1, 6), ("howl", 1, 12))]
    rows = []
    for name, (_, art, style) in skins.items():
        build, textures = load_build(ROOT / "anim" / (name + ".zip"))
        row = [(style, master(art).copy())]
        for label, pose in poses:
            scale = min(.43, 197 / pose[0][2], 176 / pose[0][3])
            row.append((label, composite(build, textures, pose, (210, 196), scale)))
        rows.append(row)
    sheet(rows, output, width=210, height=221)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst", type=Path, default=os.environ.get("DST_DIR", DEFAULT_DST),
                        help="Game installation for optional pose previews only")
    parser.add_argument("--preview", type=Path)
    parser.add_argument("--twice", action="store_true")
    parser.add_argument("--skin", action="append", choices=SKINS)
    args = parser.parse_args()
    skins = {k: SKINS[k] for k in args.skin} if args.skin else SKINS
    for name, (_, art, style) in skins.items():
        template = TEMPLATES.get(style, name)
        painter = HoundPlate(style, master(art))
        encoded = print_override(template, name, painter)
        if args.twice and encoded != print_override(template, name, painter):
            raise ValueError(f"{name}: independent builds differ")
        write_skin(name, encoded, args.twice)
    if args.preview:
        preview(args.dst, args.preview, skins)


if __name__ == "__main__":
    main()
