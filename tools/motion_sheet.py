"""Tier 2: selected native exposures, contact heat, onion arcs and camera-locked A/B."""
import argparse
from copy import copy
from functools import lru_cache
from itertools import chain
import json
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageFont

from build_pets import PET_ASSETS, motion_arguments, motion_options
from motion_qa import encode, identity, report
from petanim import catalog
from petanim.core import FLOOR
from petanim.qa_audit import audit_view, signature
from petanim.qa_geometry import intersection
from pose_preview import draw as draw_art, prepare


PAPER = "#a79876"
DARK = "#14221f"
IVORY = "#f4e6cd"
COLOURS = dict(head="#fdc674",hand="#faf8e7",blade="#fb8122",near="#8dda8a",far="#bfaaff")
CELL = (262,294)
SCHEMA = 2


@lru_cache(None)
def rules():
    return report([])["rules"]


def checked(key,view,action):
    if (not isinstance(key,str) or not re.fullmatch(r"pet_[a-z][a-z0-9_]{0,127}",key)
            or view not in ("side","front","back")
            or not isinstance(action,str) or not re.fullmatch(r"[a-z][a-z0-9_]{0,63}",action)):
        raise ValueError("unsafe appearance, view or action")
    return key,view,action


def keyframes(action,count,events=()):
    """Sample the same eight exposure numbers on both sides of a comparison."""
    if count<=8:
        return list(range(count))
    chop = action=="chop" and count==30
    ids = [0,6,8,11,13,15,18,25] if chop else [round((count-1)*n/7) for n in range(8)]
    if events:
        event = max(events,key=lambda e:(e["severity"]=="error",e["loss"]))
        worst = event["frame"]
        if worst not in ids and (not chop or event["severity"]=="error"):
            # Keep the preparation, acceleration, contact, hold and return.
            choices = ((1,) if worst<8 else (6,)) if chop else range(1,7)
            ids[min(choices,key=lambda n:abs(ids[n]-worst))] = worst
    return sorted(ids)


def reference_frame(s):
    """Keep only the numerical locations needed by the contact sheet."""
    arcs = {}
    for label,names in (("head",("head","face","mask")),("hand",("grip","near_wrist","claw")),
                        ("near",("near_foot","foot","leg_0_hoof","fore_l_paw","paw0")),
                        ("far",("far_foot","foot_far","leg_1_hoof","fore_r_paw","paw1"))):
        for name in names:
            if name in s.mats:
                arcs[label] = s.mats[name][4:6] if label=="head" else s.pivot(name)
                break
    if "impact" in s.frame.markers:
        arcs["blade"] = s.frame.markers["impact"]
    return dict(arcs=arcs,com=s.com,support=s.support)


def ink_bounds(s):
    boxes = [i.box for i in s.masks.values() if i.area]
    left,top,right,bottom = zip(*boxes)
    return min(left)-18,min(top)-18,max(right)+18,max(FLOOR+18,max(bottom)+18)


def paint(s,elements,arcs,folder):
    x,y,r,b = box = s.bounds
    im = draw_art(elements,(r-x,b-y),(200-x,200-y),1.)
    im.save(folder/f"{s.i}.png")
    d = ImageDraw.Draw(im,"RGBA")
    for e in s.events:
        if e["kind"]!="overlap":
            continue
        overlap = intersection(s.masks[e["part_a"]],s.masks[e["part_b"]])
        if overlap:
            im.paste("#f01928",(overlap.x-x,overlap.y-y,*[t-o for t,o in zip(overlap.box[2:],(x,y))]),
                     overlap.mask.point([0]*255+[208]))
    for e in s.events:
        if e["kind"] in ("dislocation","socket","collapse"):
            ev = e["evidence"]
            u,v = ev["anchor"]
            u -= x
            v -= y
            h = ev["radius"]+3
            d.ellipse((u-h,v-h,u+h,v+h),outline="#332211",width=7)
            d.ellipse((u-h+1,v-h+1,u+h-1,v+h-1),outline="#ffdf30",width=4)
    for key,color in COLOURS.items():
        start = max(0,s.i-5)
        prev = None
        for f in range(start,s.i+1):
            point = arcs[f]["arcs"].get(key)
            if not point:
                prev = None
                continue
            at = (point[0]-x,point[1]-y)
            if prev:
                d.line((prev,at),fill=color,width=3)
            radius = 5 if f==s.i else 2
            u,v = at
            d.ellipse((u-radius,v-radius,u+radius,v+radius),fill=color,outline="#49382b",width=1)
            prev = at
    cx,cy = s.com[0]-x,s.com[1]-y
    cyan = "#17e3f4"
    d.line((cx,cy,cx,FLOOR-y),fill="#123c43",width=5)
    d.line((cx,cy,cx,FLOOR-y),fill=cyan,width=2)
    d.ellipse((cx-6,cy-6,cx+6,cy+6),fill=cyan,outline="#123c43",width=2)
    if s.support is not None:
        lo,hi = s.support
        d.line((lo-x,FLOOR-y,hi-x,FLOOR-y),fill=cyan,width=5)
        for px in (lo,hi):
            d.line((px-x,FLOOR-y-8,px-x,FLOOR-y+8),fill=cyan,width=4)
    im.save(folder/f"{s.i}-qa.png")
    return box


def collect(draw,actions,context=False):
    """Keep selected art while audit_view has its clip cached; never bake it again."""
    selected = {action:([],[]) for action in actions}
    def visit(s):
        if s.action not in selected:
            return
        arcs,samples = selected[s.action]
        arcs.append(reference_frame(s))
        # The audit releases masks and finishes cross-clip events after the visit.
        # Share its event list, retaining masks only for actual overlap highlights.
        tmp = copy(s)
        tmp.bounds = ink_bounds(s)
        tmp.frame = None
        tmp.masks = {e[k]:s.masks[e[k]] for e in s.events if e["kind"]=="overlap"
                     for k in ("part_a","part_b")}
        samples.append((tmp,draw(s.action,s.i)))
    rows = audit_view(draw,None if context else list(actions),visit)
    return {row["action"]:(row,*selected[row["action"]]) for row in rows if row["action"] in selected}


def capture(draw,action,folder,frames=None,*,context=False,sample=None,reference=None):
    """Raw cells are local artifacts. Published images contain no source paths."""
    clip,arcs,samples = sample or collect(draw,[action],context)[action]
    if frames is None:
        frames = keyframes(action,clip["count"],clip["events"])
    if (not frames or any(type(i) is not int or not 0<=i<len(samples) for i in frames)
            or frames!=sorted(set(frames))):
        raise ValueError("different A/B frame count")
    folder.mkdir(exist_ok=True,parents=True)
    boxes = [paint(*samples[i],arcs,folder) for i in frames]
    data = dict(schema=SCHEMA,rules=rules(),context=context,
                key=draw.rig.key,view=draw.rig.view,action=action,fps=clip["fps"],count=clip["count"],
                frames=frames,boxes=boxes,locations=arcs,errors=clip["errors"],score=clip["score"],
                events=clip["events"])
    if reference is not None:
        old = {(e["frame"],signature(e)) for e in reference["events"] if e["severity"]=="error"}
        data["new_unshown_hard"] = sorted({e["frame"] for e in clip["events"]
            if e["severity"]=="error" and e["frame"] not in frames and (e["frame"],signature(e)) not in old})
    (folder/"sample.json").write_text(encode(data),encoding="utf8")
    return data


@lru_cache(None)
def font(size):
    try:
        return ImageFont.truetype("DejaVuSans.ttf",size)
    except OSError:
        return ImageFont.load_default()


def compose_board(entries,dest,heat):
    """Both rows share a bind-space crop; never zoom in to hide shrinking limbs."""
    source = entries[-1][1]
    for _,data in entries:
        if any(data[key]!=source[key] for key in ("key","view","action","frames","fps","count")):
            raise ValueError("A/B requires matching appearance, view, exposure ids and clock")
        if any(data.get(key)!=source.get(key) for key in ("schema","rules","context")):
            raise ValueError("A/B requires matching schema, rules and context")
    xs,ys,rs,bs = zip(*chain.from_iterable(data["boxes"] for _,data in entries))
    w,h = max(rs)-min(xs),max(bs)-min(ys)
    cw,ch = CELL
    if len(source["frames"])==1:
        cw = 540 if len(entries)>1 else 960
    scale = min((cw-6)/w,(ch-7)/h)
    ox = (cw-w*scale)/2-min(xs)*scale
    oy = (ch-h*scale)/2-min(ys)*scale
    cols = min(4 if len(entries)>1 else 8,len(source["frames"]))
    nrows = (len(source["frames"])+cols-1)//cols
    pane = cols*cw+8
    width = pane*len(entries)
    board = Image.new("RGB",(width,85+nrows*(ch+30)+34),DARK)
    pen = ImageDraw.Draw(board)
    title = f"{source['key']}   /   {source['view']}   /   {source['action']}   /   {source['fps']} fps"
    pen.text((12,10),title,font=font(20),fill=IVORY)
    for k,(folder,data) in enumerate(entries):
        x0 = pane*k+4
        side = ("A  ·  BEFORE" if k==0 else "B  ·  AFTER") if len(entries)==2 else "KEY POSES"
        color = "#ffba8c" if k==0 and len(entries)==2 else "#92dfb6"
        pen.text((x0+8,47),f"{side}     {data['errors']} hard   /   {data['score']:.3f} loss",
                 font=font(19),fill=color)
        if k and data.get("new_unshown_hard"):
            missing = data["new_unshown_hard"]
            ids = ", ".join(f"F{i:02d}" for i in missing[:8])
            if len(missing)>8:
                ids += f" +{len(missing)-8}"
            pen.text((x0+8,12),"B: NEW HARD OUTSIDE SHEET   "+ids,font=font(18),fill="#ff9f86")
        for j,(i,box) in enumerate(zip(data["frames"],data["boxes"],strict=True)):
            x = x0+cw*(j%cols)
            y = 82+(ch+30)*(j//cols)
            pen.rectangle((x+1,y,x+cw-2,y+ch-1),fill=PAPER)
            with Image.open(folder/f"{i}{'-qa' if heat else ''}.png") as im:
                cell = im.resize((max(1,round(im.width*scale)),max(1,round(im.height*scale))),Image.Resampling.LANCZOS)
            board.paste(cell,(x+round(ox+scale*box[0]),y+round(oy+scale*box[1])))
            flags = [e for e in data["events"] if e["frame"]==i]
            caption = f"F{i:02d}"
            if heat and flags:
                caption += "   "+max(flags,key=lambda e:(e["severity"]=="error",e["loss"]))["kind"]
            pen.text((x+8,y+ch+3),caption,font=font(15),
                     fill="#ff9f86" if heat and any(e["severity"]=="error" for e in flags) else IVORY)
    if heat:
        pen.text((12,board.height-27),"RED: head overlap    YELLOW: socket    CYAN: centre / ground    TRAILS: last 5 frames",
                 font=font(16),fill="#bbe8dc")
    board.save(dest,"WEBP",quality=93,method=4)
    return board


def write_board(draw,action,out,before=None,*,context=False,sample=None):
    tag = "--".join(checked(draw.rig.key,draw.rig.view,action))
    folder = out/"samples"/tag
    images = out/"boards"
    images.mkdir(parents=True,exist_ok=True)
    items = []
    reference = None
    if before:
        ref = before/"samples"/tag
        if ref.resolve()==folder.resolve():
            raise ValueError("cannot overwrite the reference sheet")
        reference = json.loads((ref/"sample.json").read_text(encoding="utf8"))
        if (reference.get("schema")!=SCHEMA or reference.get("rules")!=rules()
                or reference.get("context") is not context):
            raise ValueError(f"{tag}: incompatible reference schema, rules or context; rescan A")
        items.append((ref,reference))
    data = capture(draw,action,folder,reference["frames"] if before else None,
                   context=context,sample=sample,reference=reference)
    items.append((folder,data))
    result = {k:data[k] for k in ("schema","rules","context","key","view","action","frames","errors","score")}
    if before:
        result.update(previous_errors=reference["errors"],previous_score=reference["score"],
                      new_unshown_hard=data["new_unshown_hard"])
    for heat,suffix in ((False,"clean"),(True,"heat")):
        name = f"{tag}-{suffix}.webp"
        board = compose_board(items,images/name,heat)
        result[suffix] = name
        if heat:
            board.thumbnail((760,380),Image.Resampling.LANCZOS)
            result["thumb"] = tag+"-thumb.webp"
            board.save(images/result["thumb"],"WEBP",quality=85)
    return result


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("keys",nargs="*")
    cli.add_argument("--view",default="side")
    cli.add_argument("--action",default="chop",help="comma separated or all")
    cli.add_argument("--report",type=Path)
    cli.add_argument("--top",type=int,default=5)
    cli.add_argument("--inputs",type=Path)
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--before",type=Path)
    cli.add_argument("--context",action="store_true",
                     help="audit all actions once per appearance/view, export only requested clips")
    motion_arguments(cli)
    args = cli.parse_args()
    try:
        options = motion_options(args)
        work = []
        if args.report:
            rows = json.loads(args.report.read_text(encoding="utf8"))["ranked"]
            work.extend(checked(*identity(r)) for r in rows[:args.top])
        for key in args.keys:
            key = PET_ASSETS.get(key,key)
            checked(key,"side","idle")
            kind = next((k for k in sorted(catalog.FAMILY,key=len,reverse=True)
                         if key==PET_ASSETS[k] or key.startswith((f"pet_{k}_",f"pet_evo_{k}_"))),None)
            if kind is None:
                raise ValueError(f"unknown appearance: {key}")
            views = catalog.FACING[catalog.author(kind).facings(kind)]
            for view in views if args.view=="all" else args.view.split(","):
                if view not in views:
                    raise ValueError(f"{key}: unknown facing {view}")
                for action in catalog.timing(kind) if args.action=="all" else args.action.split(","):
                    work.append(checked(key,view,action))
        if args.top<1 or not work:
            raise ValueError("provide an appearance or --report and a positive --top")
        groups = {}
        for key,view,action in dict.fromkeys(work):
            groups.setdefault((key,view),[]).append(action)
        results = {}
        for (key,view),actions in groups.items():
            draw = prepare(key,view,directory=args.inputs,**options)
            kind = draw.rig.species
            if view not in catalog.FACING[catalog.author(kind).facings(kind)]:
                raise ValueError(f"{key}: unknown facing {view}")
            for action in actions:
                if action not in draw.clips:
                    raise ValueError(f"{key}: unknown action {action}")
            samples = collect(draw,actions,True) if args.context else {}
            for action in actions:
                row = write_board(draw,action,args.out,args.before,context=args.context,
                                  sample=samples[action] if args.context else None)
                results[key,view,action] = row
                print(key,view,action,"hard",row["errors"],flush=True)
                if row.get("new_unshown_hard"):
                    print("WARNING: B new hard frames outside sheet:",row["new_unshown_hard"],flush=True)
        result = [results[k] for k in dict.fromkeys(work)]
        (args.out/"boards/index.json").write_text(encode(result)+"\n",encoding="utf8")
    except (ValueError,OSError,KeyError,TypeError) as error:
        cli.error(str(error))


if __name__=="__main__":
    main()
