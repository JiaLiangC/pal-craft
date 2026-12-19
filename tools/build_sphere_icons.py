"""Pack capture spheres, gear, supplies and skill books."""
from PIL import Image, ImageDraw
from struct import unpack_from
from zipfile import ZipFile
from build_world import ROOT, atlas, animation

SPHERES = ("shadow", "bait", "dusk", "heavy", "void", "brilliant")
GEAR = ("craftsman", "saddlebag", "bell", "shield_collar", "fang_badge", "clover",
        "dragonscale_collar", "beequeen_crown", "scrap_cog", "dreadstone_collar", "void_fang",
        "brightshade_blade", "brilliant_collar", "lunar_cooler_bag")


def build(images, output=ROOT):
    icons = {"pc_skillbook": images["book"].resize((64, 64), Image.Resampling.LANCZOS)}
    keys = ["sphere_" + s for s in SPHERES] + ["gear_" + g for g in GEAR] + ["prop_pigking_crate"]
    # Flower selectors reuse the exact planted artwork, not the skill seals.
    keys.extend(key for key in images if key.startswith(("supply_", "flower_")))
    for key in keys:
        name = "pc_" + key.removeprefix("supply_")
        tile = images[key].resize((64, 64), Image.Resampling.LANCZOS)
        icons[name] = tile
        if not key.startswith(("sphere_", "supply_")):
            continue  # Other builders own the attachment tracks and flowers.
        if key.startswith("sphere_"):
            full = tile.copy()
            ImageDraw.Draw(full).polygon(((43, 4), (46, 12), (55, 14), (47, 18), (43, 26), (39, 18), (31, 14), (39, 12)), fill="#B49A70", outline="#1D1B18")
            icons["pc_" + key + "_full"] = full
        art = images[key].resize((256, 256), Image.Resampling.LANCZOS)
        states = {"idle": art}
        if key.startswith("sphere_"):
            loaded = art.copy()
            ImageDraw.Draw(loaded).polygon(((172, 16), (184, 48), (220, 56), (188, 72), (172, 104), (156, 72), (124, 56), (156, 48)), fill="#B49A70", outline="#1D1B18")
            states["filled"] = loaded
        animation(name, states, output / "anim" / (name + ".zip"), (.5, .5), 46)
    # Growth and tutor-only skills have a card icon, but no inventory book.
    no_book = {"flower_sow", "flower_maintain", "flower_design", "farm_care",
               "instinct_strike", "echo_strike"}
    for key, image in images.items():
        if key.startswith("skill_") and key[6:] not in no_book:
            icons["pc_skillbook_" + key[6:]] = image.resize((64, 64), Image.Resampling.LANCZOS)
    icons["pc_pal_supply_crate"] = icons["pc_prop_pigking_crate"]
    atlas(icons, output / "images/inventoryimages/pc_items", 1024)
    return icons


def animation_names(path):
    """Read ANIM metadata only; never decode or print texture data."""
    with ZipFile(path) as archive:
        data = archive.read("anim.bin")
    magic, version, _, _, _, count = unpack_from("<4sIIIII", data)
    if magic != b"ANIM" or version != 4 or count > 1000:
        raise ValueError(f"Invalid ANIM header: {path.name}")
    names, offset = set(), 24
    for _ in range(count):
        length, = unpack_from("<I", data, offset)
        offset += 4
        names.add(data[offset:offset + length].decode("utf-8"))
        offset += length
        _, _, _, frames = unpack_from("<BIfI", data, offset)
        offset += 13
        for _ in range(frames):
            _, _, _, _, events, elements = unpack_from("<4fII", data, offset)
            if events:
                raise ValueError(f"Unexpected animation events: {path.name}")
            offset += 24 + elements * 40
            if offset > len(data):
                raise ValueError(f"Truncated ANIM: {path.name}")
    return names


def validate(output):
    for kind in SPHERES:
        path = output / "anim" / f"pc_sphere_{kind}.zip"
        if not {"idle", "filled"}.issubset(animation_names(path)):
            raise ValueError(f"Sphere animations missing idle/filled: {kind}")


if __name__ == "__main__":
    from art_pipeline import main
    main()
