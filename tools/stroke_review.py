"""Block the logger in three views, or build the editable Blender armature.

python3 tools/stroke_review.py --out /tmp/stroke.webp
blender -b --factory-startup -noaudio -P tools/stroke_review.py -- --blend /tmp/woodcut.blend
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


def blender(out):
    import bpy
    from mathutils import Vector, Matrix
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.fps = 30
    sc.frame_start,sc.frame_end = 1,30

    def pos(p):
        return Vector(((p[0]-200)*.005,-p[2]*.005,(380-p[1])*.005))

    bpy.ops.object.armature_add(enter_editmode=True)
    arm = bpy.context.object
    arm.name = "Woodcutter | side + front + depth"
    arm.show_in_front = True
    data = arm.data
    data.display_type = "OCTAHEDRAL"
    data.edit_bones.remove(data.edit_bones[0])
    first = solve(0)
    ends = {}
    for name,(a,b) in LINKS.items():
        bone = data.edit_bones.new(name)
        bone.head,bone.tail = pos(first[a]),pos(first[b])
        if a in ends:
            bone.parent = ends[a]
            bone.use_connect = True
        bone.inherit_scale = "NONE"
        ends[b] = bone
    bpy.ops.object.mode_set(mode="POSE")
    previous = {}
    worst = 0.
    for i in range(31):
        sc.frame_set(i+1)
        pose = solve(i)
        for name,(a,b) in LINKS.items():
            bone = arm.pose.bones[name]
            head,tail = pos(pose[a]),pos(pose[b])
            aim = tail-head
            quat = aim.to_track_quat("Y","Z")
            bone.matrix = Matrix.LocRotScale(head,quat,Vector((1,aim.length/bone.bone.length,1)))
            bpy.context.view_layer.update()
            if name in previous:
                bone.rotation_quaternion.make_compatible(previous[name])
            previous[name] = bone.rotation_quaternion.copy()
            for path in ("location","rotation_quaternion","scale"):
                bone.keyframe_insert(data_path=path,group=name,frame=i+1)
        bpy.context.view_layer.update()
        worst = max(worst, max((arm.pose.bones[k].tail-pos(pose[v[1]])).length for k,v in LINKS.items()))
    bpy.ops.object.mode_set(mode="OBJECT")
    sc.timeline_markers.new("load",frame=6)
    sc.timeline_markers.new("drive",frame=11)
    sc.timeline_markers.new("contact",frame=16)
    sc.timeline_markers.new("recover",frame=24)
    for name,location in (("Side",(0,-6,1)),("Front",(-6,0,1)),("Top",(0,0,7))):
        bpy.ops.object.camera_add(location=location)
        cam = bpy.context.object
        cam.name = name
        cam.data.type,cam.data.ortho_scale = "ORTHO",2.65
        cam.rotation_euler = (Vector((0,0,1))-cam.location).to_track_quat("-Z","Y").to_euler()
        if name == "Side":
            sc.camera = cam
    sc.frame_set(16)
    bpy.context.view_layer.objects.active=arm
    arm.select_set(True)
    print(f"Rig check: maximum marker error {worst*1000:.4f} mm")
    if worst > .0001:
        raise RuntimeError("armature differs from the bake")
    bpy.ops.wm.save_as_mainfile(filepath=str(out.resolve()))


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--frames",nargs="+",default=[0,4,8,11,13,15,17,24],type=int)
    parser.add_argument("--views",default="side,front,above")
    fmt=parser.add_mutually_exclusive_group(required=True)
    fmt.add_argument("--out",type=Path)
    fmt.add_argument("--blend",type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else None)
    if args.blend:
        blender(args.blend)
    else:
        sheet(args)
