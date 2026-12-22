"""Compare actual silhouettes independently of position and camera scale."""
from PIL import Image

_SIZE = 48


def signature(inks):
    """A 288-byte silhouette; align bounding centres, retaining aspect ratio."""
    left = min(ink.x for ink in inks)
    top = min(ink.y for ink in inks)
    right = max(ink.box[2] for ink in inks)
    bottom = max(ink.box[3] for ink in inks)
    w, h = right-left, bottom-top
    # Rasterize the union before shrinking. Tiny occluded strips must not
    # count as independent silhouette changes when they move under the torso.
    image = Image.new("L", (w, h))
    for ink in inks:
        image.paste(255, (ink.x-left, ink.y-top), ink.mask)
    scale = _SIZE/max(w, h)
    size = max(1, round(w*scale)), max(1, round(h*scale))
    normalized = Image.new("1", (_SIZE, _SIZE))
    small = image.resize(size, Image.Resampling.BOX)
    normalized.paste(small.point([0]*96 + [255]*160, "1"),
                     ((_SIZE-size[0])//2, (_SIZE-size[1])//2))
    return int.from_bytes(normalized.tobytes(), "little")


def distance(a, b):
    return (a ^ b).bit_count() / max(1, (a | b).bit_count())
