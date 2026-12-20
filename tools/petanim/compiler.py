"""Turn a family's bind-space choreographer into immutable game tracks.

The same sampler drives contact sheets and the native encoder. It never needs
a Lua installation, the game's art or a running game.
"""
from dataclasses import dataclass
from hashlib import sha256

from PIL import Image

from .catalog import author, FACING, timing
from .core import CX, FLOOR, Part, Rig
from .layers import effect_track
from .playback import bake_clip, describe
from .script import default_script
from .stylize import Director

PROPS = ("work_axe", "work_pickaxe", "work_trowel", "cargo_logs")
ATTACHMENTS = ("slot_gear", "slot_pack", "slot_head")
# A practically invisible texel also works when a tool previews a bare bank
# without running the prefab that hides these layers.
MARKER = Image.new("RGBA", (2, 2), (0, 0, 0, 1))


def _hull(image):
    """Find extreme ink points once, not the transparent corners of the crop."""
    alpha = image.getchannel("A").point(lambda a: 255 if a >= 64 else 0)
    w, h = image.size
    points = []
    for y in range(h):
        row = alpha.crop((0, y, w, y+1)).getbbox()
        if row:
            for x in (row[0]+.5, row[2]-.5):
                points.append((x-w/2, y+.5-h/2))

    def edge(seq):
        chain = []
        for x, y in seq:
            while len(chain) > 1:
                ax, ay = chain[-2]
                bx, by = chain[-1]
                if (bx-ax)*(y-ay) > (by-ay)*(x-ax):
                    break
                chain.pop()
            chain.append((x,y))
        return chain[:-1]

    return edge(points) + edge(reversed(points))


def _sockets(rig):
    # Width in the reference canvas, not pixels of a particular world item.
    body = rig.parts["body"]
    x, y = body.center
    head = next((rig.parts[k] for k in ("head","face","mask","body") if k in rig.parts))
    hx,hy = head.center
    cap = min(120, max(69, head.image.width*.7))
    offset = min(54, body.image.width*.21) if rig.view == "side" else 0
    defaults = {"slot_gear": ("body", (x-offset*.55, y+22), 75),
                "slot_pack": ("body", (x+offset, y-6), 135),
                "slot_head": (head.name, (hx,hy-head.image.height*.475), cap)}
    sockets = []
    for name, anchor in defaults.items():
        parent, point, width = rig.sockets.get(name, anchor)
        part = Part(name, MARKER, point, point, parent, 0, True, name)
        sockets.append((part, width / 128))
    return sockets


class Sampler:
    def __init__(self, rig, pose, script=None):
        self.rig, self.pose = rig, pose
        self.clips = timing(rig.species)
        self.sockets = _sockets(rig)
        self.parts = describe(rig)
        self._action, self._frames, self._display = None, None, None
        self.director = Director(rig,pose,self.clips,script or default_script())

    def invalidate(self):
        """Discard pose-dependent caches when evaluating an isolated trial."""
        self._action, self._frames, self._display = None, None, None
        self.director.heights.clear()

    def add_hulls(self):
        if "hull" not in self.parts[0]:
            for meta,p in zip(self.parts,self.rig.parts.values(),strict=True):
                meta["hull"] = [] if p.layer.startswith("slot_") else _hull(p.image)

    def frame(self,action,number):
        if not 0 <= number < self.clips[action][0]:
            raise ValueError(f"{action}: frame {number} out of range")
        if self._action != action:
            self._frames, self._display = bake_clip(self,action)
            self._action = action
        return self._frames[number]

    def script(self,action):
        return dict(self.director.config[action])

    def __call__(self, action, number, *, attachments=False):
        frame = self.frame(action,number)
        items = self._display[number].copy()
        if attachments:
            for p, scale in self.sockets:
                a,b,c,d,_,_ = frame.matrix(p.parent)
                tx,ty = frame.point(p.parent,p.pivot)
                items.insert(0,(p,(a*scale,b*scale,c*scale,d*scale,tx,ty)))
        effect = effect_track(frame, MARKER if attachments else None)
        if effect:
            items.insert(0,effect)
        return items


def sampler(kind, key, name, ref, props, scale, view, *, script=None):
    rig = Rig(kind, key, name, ref, props, scale, view)
    return Sampler(rig, author(kind).build(rig),script)


@dataclass
class Tracks:
    name: str
    images: dict
    clips: list


def quantize(a,b,c,d,x,y):
    """Binary fractions keep native float32 decoding and compress repeated poses.

    For a 400px cutout: <= .16 world units/axis, well below one screen pixel.
    Never collapse a thin edge as a wing crosses the camera.
    """
    u,v,w,h = (round(value*2048)/2048 for value in (a,b,c,d))
    if (u*h-v*w)*(a*d-b*c) <= 0:
        u,v,w,h = a,b,c,d
    return u,v,w,h,round(x*8)/8,round(y*8)/8


def compile_tracks(kind, key, name, ref, props, scale, *, script=None, audit=None):
    """One bank per appearance. Deduplicate equal views but keep their layer IDs."""
    bank = Tracks(name, {}, [])
    seen = {}
    for view, mask in FACING[author(kind).facings(kind)].items():
        draw = sampler(kind, key, name, ref, props, scale, view,script=script)
        # DST's canonical side bank points right. The authoring canvas faces
        # left. Reflect both bind pixels and the pose (S M S), not vertical views.
        side = view == "side"
        indices = {}
        for action, (count, fps) in draw.clips.items():
            frames = []
            for i in range(count):
                elements = []
                sample = draw(action, i, attachments=True)
                if audit is not None:
                    audit.add(draw.rig, draw.frame(action,i), sample, fps)
                for p, m in sample:
                    if p.name not in indices:
                        stamp = (p.name, side and p.image is not MARKER, p.image.size, sha256(p.image.tobytes()).digest())
                        if stamp not in seen:
                            tiles = bank.images.setdefault(p.name, [])
                            seen[stamp] = len(tiles)
                            tiles.append(p.image.transpose(Image.Transpose.FLIP_LEFT_RIGHT) if side else p.image)
                        indices[p.name] = seen[stamp]
                    a,b,c,d,x,y = m
                    if side:
                        b,c,x = -b,-c,2*CX-x
                    matrix = quantize(a*scale,b*scale,c*scale,d*scale,(x-CX)*scale,(y-FLOOR)*scale)
                    index = indices[p.name]
                    if p.variant:
                        index = p.variant
                        tiles = bank.images[p.name]
                        while len(tiles) <= index:
                            tiles.append(p.image)
                    elements.append((p.name, index, p.layer, matrix))
                frames.append(elements)
            bank.clips.append((action, mask, fps, frames))
    return bank
