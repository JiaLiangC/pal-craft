"""Build the 27 woodcut companion presentation and attachment bundles.

Vanilla banks and StateGraphs remain the source of articulated world motion;
these bundles provide the companion drawing, evolution skins and attachments.
"""
from PIL import Image
from build_world import ROOT, animation

KINDS = ("pigman", "beefalo", "hound", "firehound", "icehound", "bee", "rabbit",
         "grassgekko", "otter", "penguin", "rocky", "rook", "spider_warrior", "tallbird",
         "leif", "lavae", "frostfirehound", "bunnyman", "mole", "crow", "butterfly",
         "lightninggoat", "catcoon", "moonmoth", "saladmander", "shadow_monkey", "cave_bat")
PET_ASSETS = {key: "pet_" + key + "_base" for key in KINDS[:6]}
PET_ASSETS.update({key: "pet_" + ("frostfire_hound" if key == "frostfirehound" else key) for key in KINDS[6:]})
EVOLVED = dict(pigman="foreman", beefalo="caravan", hound="alpha", firehound="chef", icehound="warden", bee="medic")
WIDTH = dict(pigman=397, beefalo=655, hound=387, firehound=387, icehound=387, bee=150,
             moonmoth=150, saladmander=310, shadow_monkey=280, cave_bat=190)


def build(images, pivots, output=ROOT):
    for species in KINDS:
        key = PET_ASSETS[species]
        base = images[key]
        animation("pc_buddy_" + species, {s: base for s in ("idle", "open", "working", "sleep_loop", "hit")},
                  output / "anim" / ("pc_buddy_" + species + ".zip"), pivots[key], WIDTH.get(species, 300))
        if species in EVOLVED:
            for state, asset in (("evolved", f"pet_{species}_{EVOLVED[species]}"), ("shiny", f"pet_{species}_shiny")):
                name = f"pc_buddy_{species}_{state}"
                animation(name, {"idle": images[asset]}, output / "anim" / (name + ".zip"), pivots[asset], WIDTH[species])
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


if __name__ == "__main__":
    from art_pipeline import main
    main()
