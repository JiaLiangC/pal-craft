"""Compile companion banks and the existing prop/gear presentation assets."""
import argparse
from pathlib import Path
from shutil import copyfile

from PIL import Image
from build_world import ROOT, animation
from petanim import catalog
from petanim.compiler import compile_tracks, PROPS
from petanim.core import reference
from petanim.encoder import encode
from petanim.effects import sprites
from petanim.metrics import Audit
from petanim.catalog import NATIVE_HOUNDS

KINDS = ("pigman", "beefalo", "hound", "firehound", "icehound", "bee", "rabbit",
         "grassgekko", "otter", "penguin", "rocky", "rook", "spider_warrior", "tallbird",
         "leif", "lavae", "frostfirehound", "bunnyman", "mole", "crow", "butterfly",
         "lightninggoat", "catcoon", "moonmoth", "saladmander", "shadow_monkey", "cave_bat")
PET_ASSETS = {key: "pet_" + key + "_base" for key in KINDS[:6]}
PET_ASSETS.update({key: "pet_" + ("frostfire_hound" if key == "frostfirehound" else key) for key in KINDS[6:]})
PRIMARY = {
    "pigman": ("forest_foreman", "foreman"), "beefalo": ("caravan_leader", "caravan"),
    "hound": ("pack_leader", "alpha"), "firehound": ("hearth_chef", "chef"),
    "icehound": ("frost_inspector", "warden"), "bee": ("holy_honey_healer", "medic"),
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
    views = catalog.author(kind).facings(kind) > 2
    if WIDTH[kind] >= 350:
        return 512 * (1024 if views else 512)
    if kind in ("butterfly", "moonmoth") or views:
        return 512 * 512
    return 512 * 256 if WIDTH[kind] >= 225 else 256 * 256


def resolution(kind):
    # Preserve detail in the two enlarged wing silhouettes. Other actors retain
    # 284-317 reference texels on their long side before the packing budget.
    if kind in ("butterfly", "moonmoth"):
        return 1.
    return .88 if WIDTH[kind] >= 350 else .79


def motion_arguments(parser, *, metrics_help=None):
    parser.add_argument("--script", type=Path, help="motion direction JSON")
    parser.add_argument("--preset", type=Path, help="motion preset JSON")
    parser.add_argument("--woodcut", type=Path, help="independent two-handed stroke JSON")
    parser.add_argument("--take", type=Path, help="recorded motion take")
    parser.add_argument("--force-legacy", action="store_true",
                        help="explicitly allow legacy rebuilds of protected hand-drawn companion and building packs")
    if metrics_help:
        parser.add_argument("--metrics-dir", type=Path, help=metrics_help)


def motion_options(args):
    """Use the compiler's cached defaults unless the caller selected a direction."""
    path = getattr(args, "script", None)
    options = {"force_legacy": True} if getattr(args, "force_legacy", False) else {}
    overrides = {k: getattr(args, k) for k in ("preset", "take", "woodcut") if getattr(args, k, None)}
    if not path and not overrides:
        return options
    from petanim.script import load_script
    script = load_script(path, **overrides) if path else load_script(**overrides)
    options["script"] = script
    return options


def check_take(take, subjects, actions=None, views=None):
    """A take affects exactly one species/action in side view. Reject no-op requests."""
    kind, action = take["species"], take["action"]
    prefix = ("pet_"+kind+"_", "pet_evo_"+kind+"_")
    if not any(k in (kind, PET_ASSETS[kind]) or k.startswith(prefix) for k in subjects):
        raise ValueError(f"--take requires {kind} in the selected pets")
    if actions is not None and action not in actions and "all" not in actions:
        raise ValueError(f"--take requires {action} in the selected actions")
    if views is not None and "side" not in views and "all" not in views:
        raise ValueError("--take requires the side view")


def production_metrics(output, requested=None):
    """Keep diagnostics out of both the source mod and any export tree."""
    root, destination = ROOT.resolve(), Path(output).resolve()
    folder = (Path(requested) if requested else ROOT / ".tmp/pet-motion").resolve()
    if folder.is_relative_to(root) and not folder.is_relative_to(root / ".tmp"):
        raise ValueError("motion metrics inside the mod must be under .tmp/")
    if destination != root and folder.is_relative_to(destination):
        raise ValueError("motion metrics must be outside the publish directory")
    return folder


def preserve_handdrawn(name, output):
    """Keep approved bytes, including when the art pipeline builds in a fresh stage."""
    source = ROOT / "anim" / (name + ".zip")
    destination = output / "anim" / source.name
    compiler = HANDDRAWN_PACKS[name]
    if not source.is_file():
        raise ValueError(f"Protected hand-drawn pack missing: {source}; "
                         f"build it with tools/{compiler}. Legacy fallback requires --force-legacy.")
    if source.resolve() != destination.resolve():
        destination.parent.mkdir(parents=True, exist_ok=True)
        copyfile(source, destination)
    print(f"SKIP legacy {name}: preserved hand-drawn pack; rebuild with tools/{compiler}")
    return {"handdrawn": True, "bytes": destination.stat().st_size}


def build_banks(keys, fetch, output, kinds=KINDS, *, script=None, metrics_dir=None, force_legacy=False):
    folder = Path(metrics_dir) if metrics_dir is not None else output / "reports"
    kinds = tuple(kinds)
    if getattr(script, "take", None) is not None:
        check_take(script.take, kinds)
    if folder.exists() and not folder.is_dir():
        raise ValueError(f"expected a metrics directory: {folder}")
    if any(folder.resolve().is_relative_to((base/subdir).resolve())
           for base in (output, ROOT) for subdir in ("anim", "scripts", "images")):
        raise ValueError("motion metrics cannot be written into mod asset directories")
    audit = Audit(actions=None)
    options = {"audit": audit}
    if script is not None:
        options["script"] = script
    # The library is shared by all appearances via AnimState:OverrideSymbol.
    fx = {name: [im.transpose(Image.Transpose.FLIP_LEFT_RIGHT) for im in frames]
          for name,frames in sprites().items()}
    poses = [[(k, i, k, (1,0,0,1,0,0))] for k in sorted(fx) for i in range(len(fx[k]))]
    encode("pc_motion_fx", fx, [("idle",255,24,poses)], output / "anim/pc_motion_fx.zip",
           texture_scale=52/128, atlas_pixels=512*512)
    props = {k: fetch("prop_" + k) for k in PROPS}
    skins = {}
    for kind, key, name in appearances(keys, kinds):
        if name in HANDDRAWN_PACKS and (not force_legacy or kind == "beefalo"):
            yield name, preserve_handdrawn(name, output)
            continue
        bank = compile_tracks(kind, key, name, fetch(key), props, WIDTH[kind]/480, **options)
        if key == PET_ASSETS[kind]:
            skins[kind] = tuple(bank.images)
        result = encode(name, bank.images, bank.clips, output / "anim" / (name + ".zip"),
                        texture_scale=resolution(kind), atlas_pixels=atlas_pixels(kind), snap_bounds=True)
        yield name, result
    if set(skins) == set(KINDS):
        target = output / "scripts/palcraft/motion_skin.lua"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(catalog.render_skin(skins))
    audit.write(folder)
    print(audit.summary())


def build(images, pivots, output=ROOT, *, script=None, metrics_dir=None, force_legacy=False):
    if set(catalog.FAMILY) != set(KINDS):
        raise ValueError("Every companion species needs a motion family")
    catalog.verify(catalog.directions())

    def fetch(key):
        im = images[key]
        return reference(im) if key.startswith("pet_") else im.crop(im.getchannel("A").getbbox())

    options = {"script": script} if script is not None else {}
    for _ in build_banks(images, fetch, output, metrics_dir=production_metrics(output, metrics_dir),
                         force_legacy=force_legacy, **options):
        pass
    animation("pc_skillbook", {"idle": images["book"]}, output / "anim/pc_skillbook.zip", (.5, .9), 62)
    for key, image in images.items():
        if key.startswith("gear_") or key.startswith("prop_"):
            symbol = "slot_gear" if key.startswith("gear_") else "slot_cargo" if "cargo" in key or "crate" in key else "slot_tool"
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
            if name == "pc_prop_cargo_logs":
                from vanilla_skin import cargo_bytes
                path = output / "anim" / (name+".zip")
                path.write_bytes(cargo_bytes(path.read_bytes()))


def preview_banks():
    """Fast iteration from normalized inputs; production always runs art_pipeline."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", type=Path, required=True, help="normalized poses from pose_preview")
    parser.add_argument("--output", type=Path, required=True, help="new staging directory")
    parser.add_argument("--species", nargs="+", choices=KINDS, default=KINDS)
    motion_arguments(parser, metrics_help="diagnostics directory (default: OUTPUT/reports)")
    args = parser.parse_args()
    if not args.inputs.is_dir():
        parser.error("--inputs must be a normalized PNG directory")
    keys = [p.stem for p in args.inputs.glob("pet_*.png")]

    def fetch(key):
        with Image.open(args.inputs / (key + ".png")) as im:
            return im.convert("RGBA")

    try:
        options = motion_options(args)
        if args.metrics_dir:
            options["metrics_dir"] = args.metrics_dir
        for _ in build_banks(keys, fetch, args.output, args.species, **options):
            pass
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    import sys
    if any(arg == "--inputs" or arg.startswith("--inputs=") for arg in sys.argv[1:]):
        preview_banks()
    else:
        from art_pipeline import main
        main()
