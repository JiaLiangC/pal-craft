"""Original, namespaced action inserts for an existing animation bank."""
from hashlib import sha256
import json
from math import isfinite
from pathlib import Path
from statistics import median

from PIL import Image

from build_handdrawn_batch2 import archive_bytes
from build_handdrawn_pet import CHOP_HOLDS, held, opaque_crop, sheet_cells, sole_axis
from build_wave11b_sigs import animation_sections, assemble_animation
from native_catalog import ART, INSERT_BANKS, bank_tracks
from petanim.encoder import _animation

CHOP_SYMBOL = "pc_chop_body"
CHOP_SOURCES = {
    "pc_pigman_skin": ("pigman_base_chop.png", "pc_pigman_chop"),
    "pc_pigman_forest_foreman_skin": ("pigman_foreman_chop.png", "pc_pigman_foreman_chop"),
}


def held_cels(filename, revision):
    source = ART.parent / "pets_hd" / filename
    cels, _ = sheet_cells(source, 16)
    scale_by_cell = [1.] * len(cels)
    if filename != CHOP_SOURCES["pc_pigman_skin"][0]:
        return cels, scale_by_cell
    if revision is None:
        order = json.loads((Path(__file__).parent/"art/pigman-chop-repair.json").read_text(encoding="utf8"))
        patch = order["approved"]
        strip = ART.parent / patch["out"]
        if (order["subject"] != "pigman" or order["form"] != "base" or order["action"] != "chop"
                or order["cells_zero_based"] != [7,8,9] or not 0 < patch["storage_scale"] <= 1
                or sha256(source.read_bytes()).hexdigest() != order["sha256"][0]
                or sha256(strip.read_bytes()).hexdigest() != patch["sha256"]):
            raise ValueError("Invalid or stale approved pigman chop patch")
        with Image.open(strip) as image:
            if image.size != (768,256) or image.mode != "RGBA":
                raise ValueError("Expected three approved RGBA cells")
            for n, i in enumerate(order["cells_zero_based"]):
                cels[i], box = opaque_crop(image.crop((256*n, 0, 256*(n+1), 256)))
                if min(box[0], box[1], 256-box[2], 256-box[3]) < 36:
                    raise ValueError(f"Insufficient margin in chop patch {i}")
                scale_by_cell[i] = patch["storage_scale"]
        return cels, scale_by_cell
    metadata = json.loads((revision/"registration.json").read_text(encoding="utf8"))
    candidate = revision / "review.png"
    if (metadata["id"] != "pigman_chop_follow_through" or metadata["cells"] != [7, 8, 9]
            or sha256(source.read_bytes()).hexdigest() != metadata["source"]
            or sha256(candidate.read_bytes()).hexdigest() != metadata["sha256"]
            or not 0 < metadata["storage_scale"] <= 1 or not isfinite(metadata["storage_scale"])):
        raise ValueError("The chop revision does not belong to this approved base take")
    revised, _ = sheet_cells(candidate, 16)
    for index in metadata["cells"]:
        cels[index] = revised[index]
        scale_by_cell[index] = metadata["storage_scale"]
    return cels, scale_by_cell


def chop_insert(build, bounds, support, revision=None):
    """Fit the entire take once and align at the sole axis, not at the moving axe."""
    filename, clip = CHOP_SOURCES[build]
    cels, storage = held_cels(filename, revision)
    sequence = held(list(range(len(cels))), CHOP_HOLDS)
    contact = sequence.index(10)
    if len(sequence) != 30 or contact != 15:
        raise ValueError(f"{clip}: the authoring exposure and contact clocks disagree")
    scale = bounds["height"] / median(c.height for c in cels[:3])
    axis, floor = support
    poses = []
    left, right, top = float("inf"), -float("inf"), float("inf")
    for i in sequence:
        im = cels[i]
        unit = scale / storage[i]
        x = axis - sole_axis(im) * unit
        w, h = im.width * unit, im.height * unit
        left, right, top = min(left, x-w/2), max(right, x+w/2), min(top, floor-h)
        matrix = (unit, 0, 0, unit, x, floor-h/2)
        poses.append([(CHOP_SYMBOL, i, CHOP_SYMBOL, matrix)])
    images = {CHOP_SYMBOL: cels}
    anim, *_ = _animation("pigman", images, [(clip, 5, 30, poses)], snap_bounds=True)
    spec = dict(name=clip, frames=len(poses), fps=30, impact=contact, facings=2,
                width=right-left, height=floor-top, center=(left+right)/2, bottom=floor)
    return cels, anim, spec


def write_inserts(key, inserts, directory):
    """Only merge authored clips. A changed official bank must never be shadowed."""
    if key != "pigman" or inserts.keys() != CHOP_SOURCES.keys():
        raise ValueError(f"{key}: incomplete or unexpected action set")
    tracks, _ = bank_tracks(key)
    sections, names, routes = {}, None, {}
    for build, (encoded, spec) in sorted(inserts.items()):
        rows, refs = animation_sections(encoded)
        if set(rows) != {spec["name"]} or not spec["name"].startswith("pc_"):
            raise ValueError(f"{build}: invalid insert name")
        if (rows.keys() & (tracks.keys() | sections.keys()) or
                names is not None and names != refs):
            raise ValueError(f"{build}: duplicate action or mismatched layer table")
        names = refs
        sections.update(rows)
        routes[build] = {"chop": spec}
    archive = Path(directory) / (INSERT_BANKS[key] + ".zip")
    archive.write_bytes(archive_bytes([("anim.bin", assemble_animation(sections, names))]))
    return routes
