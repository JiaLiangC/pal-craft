"""Small contact sheets of bind-space poses. This is not the game renderer."""
import argparse
from functools import lru_cache
import json
from pathlib import Path
from PIL import Image, ImageDraw
from build_pets import KINDS, WIDTH, PET_ASSETS, check_take, motion_arguments, motion_options
from petanim.compiler import PROPS, sampler
from petanim.core import reference, inverse, compose


@lru_cache(maxsize=1)
def sources():
    import art_pipeline as art
    palette = json.loads((art.ROOT / "tools/art/style-bible.json").read_text())["palette_rules"]
    return art.load_assets(art.raw_directory()),palette


def image(key, directory=None):
    if directory:
        return Image.open(directory / (key+".png")).convert("RGBA")
    import art_pipeline as art
    assets,palette = sources()
    spec = assets[key]
    with Image.open(spec.path) as src:
        im = art.outline(art.calibrate(art.normalize(art.clean_alpha(src.convert("RGBA")),spec),palette))
    return reference(im) if key.startswith("pet_") else im.crop(im.getchannel("A").getbbox())


def prepare(key, view="side", directory=None, *, script=None):
    key = PET_ASSETS.get(key,key)
    species = next((s for s in sorted(KINDS,key=len,reverse=True)
                    if key in (PET_ASSETS[s],"pet_"+s+"_shiny") or key.startswith(("pet_evo_"+s+"_", "pet_"+s+"_"))),None)
    if species is None:
        raise ValueError("unknown species for "+key)
    props = {k:image("prop_"+k,directory) for k in PROPS}
    options = {"script": script} if script is not None else {}
    return sampler(species,key,"pc_buddy_"+species,image(key,directory),props,WIDTH[species]/480,view,**options)


def make(key, view="side", directory=None):
    draw = prepare(key, view, directory)
    return draw.rig, draw.pose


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
    cli.add_argument("keys",nargs="*",help="species or pet_... asset id")
    cli.add_argument("--cache",type=Path,help="prepare normalized PNGs in a new directory, then exit")
    cli.add_argument("--inputs",type=Path,help="optional cached normalized PNGs")
    motion_arguments(cli)
    cli.add_argument("--action",help="comma-separated clip names (default: take action or walk)")
    cli.add_argument("--view",default="side",choices=("side","front","back"))
    cli.add_argument("--frames",type=int,default=6)
    cli.add_argument("--size",type=int,default=163)
    cli.add_argument("--cols",type=int,default=0)
    cli.add_argument("--zoom",type=float,default=.95)
    cli.add_argument("--cargo",choices=("empty","half","full"),default="empty")
    cli.add_argument("--out",type=Path)
    a=cli.parse_args()
    if a.cache:
        if a.preset or a.script or a.take:
            cli.error("--cache normalizes source art; it cannot apply motion parameters")
        a.cache.mkdir(parents=True)
        for key in sources()[0]:
            if key.startswith("pet_") or key in {"prop_"+p for p in PROPS}:
                image(key).save(a.cache/(key+".png"))
        return
    if not a.keys or not a.out or a.frames < 1 or a.size < 1 or a.zoom <= 0 or a.cols < 0:
        cli.error("provide keys, --out and positive preview dimensions")
    try:
        options = motion_options(a)
        take = options["script"].take if a.take else None
        clips = (a.action or (take["action"] if take else "walk")).split(",")
        if take:
            check_take(take, a.keys, clips, [a.view])
    except (OSError, ValueError) as error:
        cli.error(str(error))
    col=a.cols or min(a.frames,6)
    n=a.frames*len(a.keys)*len(clips)
    w=a.size
    sheet=Image.new("RGB",(w*col,(w+16)*((n+col-1)//col)),"#191f1c")
    ix=0
    for key in a.keys:
        sample=prepare(key,a.view,a.inputs,**options)
        for action in clips:
            count=sample.clips[action][0]
            for j in range(a.frames):
                frame=min(count-1,j*count//a.frames)
                im=draw(sample(action,frame),(w,w),(w/2,w/2),a.zoom*w/400,a.cargo,True)
                x,y=ix%col*w,ix//col*(w+16)
                sheet.paste(im,(x,y))
                ImageDraw.Draw(sheet).text((x+2,y+w),f"{sample.rig.species} {action} {frame}",fill="#ddd2b7")
                ix+=1
    sheet.thumbnail((1330,910),Image.Resampling.LANCZOS)
    for quality in (84,73,60,50,39,28):
        sheet.save(a.out,"WEBP",quality=quality,method=4)
        if a.out.stat().st_size<98000:
            break
    print(a.out,a.out.stat().st_size)


if __name__=="__main__":
    main()
