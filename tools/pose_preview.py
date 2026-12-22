"""Read-only inspection of published companion ANIM/BILD frames and their own textures."""
import argparse
from dataclasses import dataclass
from functools import cache
from pathlib import Path
from zipfile import BadZipFile, ZipFile

from PIL import Image, ImageDraw

from art_pipeline import companion_banks
from build_pets import HANDDRAWN_PACKS, PET_ASSETS, WIDTH
from build_sig_anims import read_animation
from build_world import ROOT
from check_pet_banks import read_build
from petanim import catalog
from petanim.core import CX, FLOOR, Part, compose, inverse
from vanilla_skin import load_build


@cache
def _banks():
    return {key: (kind, name) for kind, key, name in companion_banks()}


def subjects(selectors, species=None):
    choices = {key: pair for key, pair in _banks().items()
               if species in (None, "all", pair[0])}
    if not selectors and species and choices:
        return [(kind, key) for key, (kind, _) in choices.items()]
    if not selectors:
        raise ValueError("select a published appearance or --species")
    result = []
    for selector in selectors:
        key = PET_ASSETS.get(selector, selector)
        if key not in choices:
            key = next((k for k, (_, name) in choices.items() if name == selector), None)
        if key is None:
            raise ValueError(f"No companion ZIP for {selector}; native skins use their own preview tools")
        result.append((choices[key][0], key))
    return list(dict.fromkeys(result))


def views_for(key):
    (kind, key), = subjects([key])
    _, name = _banks()[key]
    return catalog.FACING[2 if name in HANDDRAWN_PACKS else catalog.variant_facings(kind)]


@dataclass
class Bank:
    species: str
    key: str
    name: str
    view: str
    scale: float
    painted: bool
    impacts: dict


@dataclass
class Exposure:
    action: str
    frame: int
    count: int
    layers: list
    markers: dict

    def elements(self):
        return self.layers


class BankView:
    def __init__(self, kind, key, name, view, build, textures, clips):
        self.bank = Bank(kind, key, name, view, WIDTH[kind]/480, name in HANDDRAWN_PACKS, {})
        self.clips, self.frames = {}, {}
        tiles = {}
        scale = self.bank.scale
        mask = views_for(key)[view]
        for action, facing, fps, poses in clips:
            if facing != mask:
                continue
            frames = []
            for i, pose in enumerate(poses):
                elements, markers = [], {}
                for symbol, index, layer, matrix in pose:
                    tile = (symbol, index, layer)
                    if tile not in tiles:
                        rect = build.frames[symbol][index]
                        image = build.sprite(rect, textures)
                        # BILD stores sprite rectangles, not the artist's skeleton or pivots.
                        part = Part(symbol, image, layer, index)
                        tiles[tile] = part, rect[4]/image.width, rect[5]/image.height
                    part, sx, sy = tiles[tile]
                    a, b, c, d, x, y = matrix
                    mapped = (a*sx/scale, b*sx/scale, c*sy/scale, d*sy/scale,
                              CX+x/scale, FLOOR+y/scale)
                    elements.append((part, mapped))
                    if layer in ("slot_impact", "slot_charge"):
                        markers[layer[5:]] = mapped[4:]
                frames.append(Exposure(action, i, len(poses), elements, markers))
            self.clips[action] = len(frames), fps
            self.frames[action] = frames
            spec = catalog.SIGNATURES.get(kind)
            contacts = [f.frame for f in frames if "impact" in f.markers]
            if spec and action == spec["clip"]:
                self.bank.impacts[action] = next(tick for tick, event in spec["markers"] if event == "impact")
            elif contacts and len(contacts) < len(frames):
                self.bank.impacts[action] = contacts[0]
        if not self.clips:
            raise ValueError(f"{name}: missing {view} clips")

    def frame(self, action, number):
        if action not in self.frames or not 0 <= number < len(self.frames[action]):
            raise ValueError(f"{self.bank.key}: invalid exposure {action}[{number}]")
        return self.frames[action][number]

    def __call__(self, action, number, *, attachments=False):
        elements = self.frame(action, number).elements()
        if attachments:
            return elements
        return [(p, m) for p, m in elements if not p.layer.startswith("slot_")
                or p.layer in ("slot_tool", "slot_cargo", "slot_cargo_half")]


def prepare(key, view="side", directory=None):
    (kind, key), = subjects([key])
    _, name = _banks()[key]
    if view not in views_for(key):
        raise ValueError(f"{name}: unavailable direction {view}")
    path = (Path(directory) if directory is not None else ROOT / "anim") / (name + ".zip")
    try:
        build, textures = load_build(path)
        symbols, names = read_build(build.data, name)
        with ZipFile(path) as archive:
            clips = read_animation(archive.read("anim.bin"), name, symbols, names)
        return BankView(kind, key, name, view, build, textures, clips)
    except (KeyError, IndexError, BadZipFile, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error


def draw(elements, size, center, scale, cargo="empty", guides=False):
    im = Image.new("RGBA",size,"#a79876")
    if guides:
        y = center[1] + 180*scale
        ImageDraw.Draw(im).line((0,y,size[0],y),fill="#543b32",width=1)
    for part,mat in reversed(elements):
        if part.layer in ("slot_cargo","slot_cargo_half") and part.layer != {"half":"slot_cargo_half","full":"slot_cargo"}.get(cargo):
            continue
        sprite = part.image
        s = (scale,0,0,scale,center[0]-200*scale,center[1]-200*scale)
        a,b,c,d,x,y = inverse(compose(s,mat))
        affine = (a,c,x+sprite.width/2,b,d,y+sprite.height/2)
        im.alpha_composite(sprite.transform(size,Image.Transform.AFFINE,affine,Image.Resampling.BILINEAR))
    return im.convert("RGB")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("keys",nargs="+",help="species or published appearance")
    cli.add_argument("--inputs",type=Path,help="directory containing pc_buddy_*.zip")
    cli.add_argument("--action",default="walk",help="comma-separated clip names")
    cli.add_argument("--view",default="side",choices=("side","front","back"))
    cli.add_argument("--frames",type=int,default=6)
    cli.add_argument("--size",type=int,default=163)
    cli.add_argument("--cols",type=int,default=0)
    cli.add_argument("--zoom",type=float,default=.95)
    cli.add_argument("--cargo",choices=("empty","half","full"),default="empty")
    cli.add_argument("--out",type=Path)
    a=cli.parse_args()
    if not a.out or a.frames < 1 or a.size < 1 or a.zoom <= 0 or a.cols < 0:
        cli.error("provide --out and positive preview dimensions")
    clips = a.action.split(",")
    col=a.cols or min(a.frames,6)
    n=a.frames*len(a.keys)*len(clips)
    w=a.size
    sheet=Image.new("RGB",(w*col,(w+16)*((n+col-1)//col)),"#191f1c")
    ix=0
    for key in a.keys:
        sample=prepare(key,a.view,a.inputs)
        for action in clips:
            if action not in sample.clips:
                cli.error(f"{key}: no clip {action}")
            count=sample.clips[action][0]
            for j in range(a.frames):
                frame=min(count-1,j*count//a.frames)
                im=draw(sample(action,frame),(w,w),(w/2,w/2),a.zoom*w/400,a.cargo,True)
                x,y=ix%col*w,ix//col*(w+16)
                sheet.paste(im,(x,y))
                ImageDraw.Draw(sheet).text((x+2,y+w),f"{sample.bank.species} {action} {frame}",fill="#ddd2b7")
                ix+=1
    sheet.thumbnail((1330,910),Image.Resampling.LANCZOS)
    for quality in (84,73,60,50,39,28):
        sheet.save(a.out,"WEBP",quality=quality,method=4)
        if a.out.stat().st_size<98000:
            break
    print(a.out,a.out.stat().st_size)


if __name__=="__main__":
    main()
