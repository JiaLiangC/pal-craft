"""Pack six capture spheres, fourteen single-slot gear items and skill books."""
from PIL import Image, ImageDraw
from build_world import ROOT, atlas, animation

SPHERES = ("shadow", "bait", "dusk", "heavy", "void", "brilliant")
GEAR = ("craftsman", "saddlebag", "bell", "shield_collar", "fang_badge", "clover",
        "dragonscale_collar", "beequeen_crown", "scrap_cog", "dreadstone_collar", "void_fang",
        "brightshade_blade", "brilliant_collar", "lunar_cooler_bag")


def build(images, output=ROOT):
    icons = {}
    for key in ["sphere_" + s for s in SPHERES] + ["gear_" + g for g in GEAR] + ["prop_pigking_crate"]:
        tile = images[key].resize((64, 64), Image.Resampling.LANCZOS)
        icons["pc_" + key] = tile
        if key.startswith("sphere_"):
            full = tile.copy()
            ImageDraw.Draw(full).polygon(((43, 4), (46, 12), (55, 14), (47, 18), (43, 26), (39, 18), (31, 14), (39, 12)), fill="#B49A70", outline="#1D1B18")
            icons["pc_" + key + "_full"] = full
        art = images[key].resize((256, 256), Image.Resampling.LANCZOS)
        animation("pc_" + key, {"idle": art}, output / "anim" / ("pc_" + key + ".zip"), (.5, .5), 46)
    for key, image in images.items():
        if key.startswith("skill_"):
            icons["pc_skillbook_" + key[6:]] = image.resize((64, 64), Image.Resampling.LANCZOS)
    atlas(icons, output / "images/inventoryimages/pc_items", 1024)
    return icons


if __name__ == "__main__":
    from art_pipeline import main
    main()
