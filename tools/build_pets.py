"""Grounded woodcut poses and ANIM tracks for all companion bodies."""
from math import cos, radians, sin
from PIL import Image, ImageOps
from build_world import ROOT, animation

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


def poses(image, size):
    # Keep the feet fixed across key drawings. The engine applies secondary
    # motion to these same high-resolution poses without repeated resampling.
    body = ImageOps.contain(image.crop(image.getbbox()), (size * 3 // 2,) * 2, Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size * 2,) * 2)
    foot = size + body.height // 2
    canvas.paste(body, (size - body.width // 2, foot - body.height))
    frames = {}
    for name, sx, sy, shear in (("stand", 1, 1, 0), ("brace", 1.05, .90, -.055),
                                ("reach", .97, 1.04, .075), ("curl", 1.10, .72, .035)):
        matrix = (1/sx, shear, size - size/sx - shear*foot, 0, 1/sy, foot - foot/sy)
        pose = canvas.transform(canvas.size, Image.Transform.AFFINE, matrix, Image.Resampling.BICUBIC)
        tile = pose.resize((size, size), Image.Resampling.LANCZOS)
        left, top, right, bottom = tile.getbbox()
        if min(left, top, size-right, size-bottom) < 1:
            raise ValueError(f"Clipped woodcut pose: {name}")
        frames[name] = tile
    return frames, (.5, foot / (size * 2))


def tracks(species, frames, pivot):
    # Project the lowest ink in each column to find the ground after rotation.
    # This also seats a tall or narrow animal correctly on its side at death.
    feet = {}
    for name, tile in frames.items():
        alpha = tile.getchannel("A").point(lambda n: 255 if n >= 32 else 0)
        feet[name] = []
        for x in range(tile.width):
            bounds = alpha.crop((x, 0, x+1, tile.height)).getbbox()
            if bounds:
                feet[name].append(((x+.5)/tile.width - pivot[0], bounds[3]/tile.height - pivot[1]))

    hover = .25 if species in ("bee", "butterfly", "moonmoth", "cave_bat") else 0

    def frame(sy=1, tilt=0, lift=0, dx=0, pose="stand"):
        sx = 1 + (1 - sy) * .48
        b, d = sx*sin(radians(tilt)), sy*cos(radians(tilt))
        contact = max(b*x + d*y for x, y in feet[pose])
        return pose, sx, sy, tilt, dx, lift + contact

    breath = (0, .8, 1, .15, -.8, -1)
    idle = [frame(1+.025*t, t, hover*(1+.21*t)) for t in breath]
    down = [frame(lift=hover), frame(.97, 2, hover*.6), frame(1, 4, hover*.2, pose="brace"),
            frame(.91, 3, pose="brace"), frame(.96, 1, pose="curl"), frame(pose="curl")]
    clips = {
        "idle": (4, idle),
        "work": (9, [frame(), frame(.96, -6), frame(1.02, -12, pose="brace"),
                     frame(1, 13, .02, .05, "reach"), frame(.91, 8, pose="brace"), frame(.97, 3)]),
        "attack": (11, [frame(), frame(.94, -8, 0, -.04, "brace"), frame(1.06, 6, .09, .08),
                        frame(1, 15, .04, .18, "reach"), frame(.96, 7, 0, .09, "brace"), frame()]),
        "sleep_pre": (8, down), "sleep_pst": (9, down[::-1]),
        "sleep_loop": (3, [frame(1+.038*t, t, pose="curl") for t in breath]),
        "hit": (12, [frame(.95, -6), frame(1, -15, .04, -.09), frame(1, -5, pose="brace"), frame()]),
        "death": (7, [frame(.96, -8), frame(1, -28, .05, pose="brace"),
                      frame(.92, -62, .02, pose="curl"), frame(.9, -86, pose="curl")]),
        "frozen": (1, [frame(lift=hover)]),
    }
    for name, speed, stride in (("walk", 10, 1), ("run", 15, 1.65)):
        clips[name] = (speed, [frame(1+b*stride, a*stride, hover+h*stride)
                               for b, a, h in ((-.06, 3, 0), (.04, 6, .025), (.025, 5, .062),
                                               (-.01, 3, .05), (0, 1, .018), (-.04, 2, 0))])
    clips["open"], clips["working"] = clips["idle"], clips["work"]
    return clips


def build(images, pivots, output=ROOT):
    for species in KINDS:
        prefix = "pet_evo_" + species
        variants = {key[len(prefix):]: key for key in images if key.startswith(prefix + "_")}
        variants.update({"": PET_ASSETS[species], "_shiny": f"pet_{species}_shiny"})
        if species in PRIMARY:
            form, alias = PRIMARY[species]
            variants["_" + form] = f"pet_{species}_{alias}"
        for suffix, key in variants.items():
            name = "pc_buddy_" + species + suffix
            frames, pivot = poses(images[key], 512 if WIDTH[species] >= 350 else 256)
            animation(name, frames, output / "anim" / (name + ".zip"), pivot, WIDTH[species], clips=tracks(species, frames, pivot))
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


if __name__ == "__main__":
    from art_pipeline import main
    main()
