"""Pigman leg constraints in the camera plane."""
from math import hypot


_GROUNDED = {"idle", "walk", "run", "chop", "haul", "work", "pick", "attack",
             "cast", "guard", "frozen"}


def reseat(f):
    """Close the skin between a warped knee and the independently pinned hoof."""
    if f.rig.species != "pigman" or f.action not in _GROUNDED:
        return
    parts = f.rig.parts
    for side in ("near", "far"):
        thigh, shin, hoof = (side+"_"+n for n in ("thigh", "leg", "foot"))
        if thigh not in parts or not f.visible.get(thigh, parts[thigh].visible):
            continue
        root, end = parts[shin].pivot, parts[hoof].pivot
        at, to = f.point(shin, root), f.point(hoof, end)
        # The hoof may be parented to the shin: preserve its full world pose.
        fixed = f.matrix(hoof)
        f.fit(shin, root, end, at, to, hypot(*f.matrix(shin)[:2]))
        f.place(hoof, fixed)
