"""Stage published companion banks unchanged; build only shared FX and props."""
from PIL import Image
from build_world import ROOT, animation, stage_archives
from petanim import catalog
from petanim.encoder import encode
from petanim.effects import sprites
from petanim.catalog import NATIVE_HOUNDS

KINDS = ("pigman", "beefalo", "hound", "firehound", "icehound", "bee", "rabbit",
         "grassgekko", "otter", "penguin", "rocky", "rook", "spider_warrior", "tallbird",
         "leif", "lavae", "frostfirehound", "bunnyman", "mole", "crow", "butterfly",
         "lightninggoat", "catcoon", "moonmoth", "saladmander", "shadow_monkey", "cave_bat")
PET_ASSETS = {key: "pet_" + key + "_base" for key in KINDS[:6]}
PET_ASSETS.update({key: "pet_" + ("frostfire_hound" if key == "frostfirehound" else key) for key in KINDS[6:]})
PRIMARY = {
    "pigman": ("forest_foreman", "foreman"), "bee": ("holy_honey_healer", "medic"),
}
WIDTH = dict(pigman=380, beefalo=625, hound=370, firehound=380, icehound=380, bee=146,
             rabbit=165, grassgekko=236, otter=275, penguin=280, rocky=445, rook=492,
             spider_warrior=262, tallbird=415, leif=655, lavae=210, frostfirehound=402,
             bunnyman=396, mole=158, crow=175, butterfly=124, lightninggoat=380, catcoon=244,
             moonmoth=142, saladmander=310, shadow_monkey=280, cave_bat=190)
HANDDRAWN_PACKS = {
    "pc_buddy_" + kind: compiler
    for compiler, kinds in {
        "build_handdrawn_pet.py": "pigman pigman_forest_foreman",
        "build_beefalo_signatures.py": "beefalo beefalo_caravan_leader",
        "build_handdrawn_batch2.py": "bunnyman shadow_monkey bee lightninggoat",
        "build_handdrawn_batch3.py": "spider_warrior leif moonmoth",
        "build_handdrawn_batch4.py": "catcoon otter butterfly grassgekko rook",
        "build_handdrawn_batch5.py": "rocky tallbird penguin rabbit mole",
        "build_handdrawn_batch6.py": "crow lavae saladmander cave_bat",
        "build_handdrawn_evolved_flagships.py": (
            "bee_holy_honey_healer"
        ),
    }.items()
    for kind in kinds.split()
}


def appearances(keys, kinds=KINDS):
    for species in kinds:
        if species in NATIVE_HOUNDS:
            continue
        if species == "beefalo":
            for suffix in ("", "_caravan_leader"):
                yield species, PET_ASSETS[species] if not suffix else "pet_beefalo_caravan", "pc_buddy_beefalo" + suffix
            continue
        prefix = "pet_evo_" + species
        variants = {"": PET_ASSETS[species], "_shiny": f"pet_{species}_shiny"}
        if species in PRIMARY:
            form, alias = PRIMARY[species]
            variants["_" + form] = f"pet_{species}_{alias}"
        variants.update({k[len(prefix):]: k for k in sorted(keys) if k.startswith(prefix + "_")})
        for suffix, key in variants.items():
            yield species, key, "pc_buddy_" + species + suffix


def atlas_pixels(kind):
    # Larger four/six-facing actors need three views; small flyers only need one.
    views = catalog.variant_facings(kind) > 2
    if WIDTH[kind] >= 350:
        return 512 * (1024 if views else 512)
    if kind in ("butterfly", "moonmoth") or views:
        return 512 * 512
    return 512 * 256 if WIDTH[kind] >= 225 else 256 * 256


def stage_banks(roster, output):
    """Treat every companion ZIP as an input, never regenerate a missing appearance."""
    banks = {bank: HANDDRAWN_PACKS.get(bank) for _, _, bank in roster}
    missing = sorted(HANDDRAWN_PACKS.keys() - banks.keys())
    if missing:
        raise ValueError(f"Approved companion packs missing from the art manifest: {missing}")
    stage_archives(banks, ROOT / "anim", output / "anim")


def build(images, roster, output=ROOT):
    if set(catalog.FAMILY) != set(KINDS):
        raise ValueError("Every companion species needs a motion family")
    catalog.verify(catalog.directions())
    stage_banks(roster, output)
    # Keep the historical archive inventory intact without rebaking retired
    # work tools or the old cattle cargo build into every art revision.
    archived = {"prop_work_axe", "prop_work_pickaxe", "prop_work_trowel", "prop_cargo_logs"}
    stage_archives({"pc_"+key: None for key in archived}, ROOT/"anim", output/"anim")
    # The library is shared by all appearances via AnimState:OverrideSymbol.
    fx = {name: [im.transpose(Image.Transpose.FLIP_LEFT_RIGHT) for im in frames]
          for name,frames in sprites().items()}
    poses = [[(k, i, k, (1,0,0,1,0,0))] for k in sorted(fx) for i in range(len(fx[k]))]
    encode("pc_motion_fx", fx, [("idle",255,24,poses)], output / "anim/pc_motion_fx.zip",
           texture_scale=52/128, atlas_pixels=512*512)
    animation("pc_skillbook", {"idle": images["book"]}, output / "anim/pc_skillbook.zip", (.5, .9), 62)
    for key, image in images.items():
        if key.startswith("gear_") or key == "prop_pigking_crate":
            symbol = "slot_gear" if key.startswith("gear_") else "slot_cargo"
            name = "pc_" + key
            # Presentation assets stay intact; attachment frames use their own pivot.
            tile = image.resize((128, 128), Image.Resampling.LANCZOS)
            frames = {"idle": tile}
            if symbol == "slot_cargo":
                frames = {"empty": Image.new("RGBA", (128, 128)), "half": tile.copy(), "full": tile, "idle": tile}
                half = tile.resize((96, 96), Image.Resampling.LANCZOS)
                frames["half"] = Image.new("RGBA", (128, 128))
                frames["half"].alpha_composite(half, (16, 32))
            animation(name, frames, output / "anim" / (name + ".zip"), (.5, .5), 64, symbol)


if __name__ == "__main__":
    from art_pipeline import main
    main()
