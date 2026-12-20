"""Review the logger's projected joint markers in a compact Pillow sheet.

python3 tools/stroke_review.py --out /tmp/stroke.webp
"""
import argparse
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from petanim.mechanics import view
from petanim.woodcut import LINKS, solve


def project(p, facing):
    if facing == "above":
        x,y,z = p
        return x,200+z
    return view(p, facing)


def sheet(args):
    from PIL import Image, ImageDraw
    scale = .34 * 3
    frames = args.frames
    views = args.views.split(",")
    w,h = 450,490
    board = Image.new("RGB",(len(frames)*w,len(views)*h),"#19232b")
    for line,look in enumerate(views):
        for index,frame in enumerate(frames):
            panel = Image.new("RGB",(w,h),"#202c35")
            pen = ImageDraw.Draw(panel)
            pose = solve(frame)

            def at(key):
                x,y = project(pose[key],look)
                return (x+36)*scale,(y+63)*scale

            def dot(key, radius, color):
                x,y = at(key)
                pen.ellipse((x-radius,y-radius,x+radius,y+radius),color)
            for j in range(0,450,50):
                pen.line((j,0,j,h),"#2c3b46",1)
            if look != "front":
                pen.line((36,0,36,h),"#95665a",5)
            pen.line((0,452,w,452),"#717878",3)
            dot("skull",66,"#42505b")
            pen.line((at("collar"),at("root")),"#4b545c",67)
            for name,(a,b) in sorted(LINKS.items(),key=lambda row:row[0].startswith("near")):
                color = ("#fba960" if name.startswith("near") else "#52bdd4" if name.startswith("far")
                         else "#def4a5" if name in ("shaft","bit") else "#d9dee6")
                width = 22 if name=="bit" else 11 if name!="shaft" else 7
                pen.line((at(a),at(b)),color,width)
                for key in (a,b):
                    dot(key,10,color)
                    dot(key,4,"#202c35")
            x,y = at("root")
            pen.line((x,y,x,453),"#edf4c1",2)
            board.paste(panel,(index*w,line*h))
    board = board.resize((board.width//3,board.height//3),Image.Resampling.LANCZOS)
    for i,n in enumerate(frames):
        for row,facing in enumerate(views):
            ImageDraw.Draw(board).text((i*w//3+5,row*h//3+3),f"{facing} {n}",fill="#f5f0df")
    board.save(args.out,quality=84)


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--frames",nargs="+",default=[0,4,8,11,13,15,17,24],type=int)
    parser.add_argument("--views",default="side,front,above")
    parser.add_argument("--out",type=Path,required=True)
    sheet(parser.parse_args())
