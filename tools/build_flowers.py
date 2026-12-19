"""Pack individual ground plants. Sway is anchored at the stem, not the sprite centre."""
from math import sin, tau

from build_world import ROOT, animation


def build(images, pivots, output=ROOT):
    keys = sorted(key for key in images if key.startswith("flower_"))
    if len(keys) != 18:
        raise ValueError(f"Expected eighteen individual garden plants, got {len(keys)}")
    for key in keys:
        name = "pc_" + key
        rare = key in ("flower_moonflower", "flower_starflower")
        sway = 3 if rare else 1.2
        idle = [("idle", 1, 1 + .01 * sin(tau * i / 8), sway * sin(tau * i / 16), 0, 0)
                for i in range(16)]
        animation(name, {"idle": images[key]}, output / "anim" / (name + ".zip"),
                  pivots[key], world_width=132, clips={"idle": (6 if rare else 4, idle)})
