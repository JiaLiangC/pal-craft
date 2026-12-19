"""The browser and baker exchange the same centred, pre-quantisation poses."""
import atexit
import json
from pathlib import Path
import subprocess
from threading import Lock

from .catalog import FAMILY, LOOPS, has_contact, speed
from .core import FLOOR, inverse, smooth, transform
from .support import contact_names

_process = None
_mutex = Lock()


@atexit.register
def _close():
    global _process
    if _process is not None:
        _process.stdin.close()
        try:
            _process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            _process.kill()
            _process.wait()
        _process.stdout.close()
        _process = None


def solve(data):
    """Keep one local JS worker alive, never start an interpreter per frame."""
    global _process
    query = json.dumps(data, allow_nan=False, separators=(",", ":"))
    with _mutex:
        if _process is None or _process.poll() is not None:
            try:
                _process = subprocess.Popen(
                    ["node", str(Path(__file__).with_name("runner.js"))],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                    encoding="utf8", bufsize=1)
            except FileNotFoundError as exc:
                raise RuntimeError("Motion authoring requires Node.js 18 or later") from exc
        _process.stdin.write(query + "\n")
        answer = _process.stdout.readline()
    if not answer:
        raise RuntimeError("Motion solver exited while decoding a clip")
    result = json.loads(answer)
    if isinstance(result, dict):
        raise ValueError(result["error"])
    for clip, rows in zip(data["clips"], result, strict=True):
        if len(rows) != len(clip["frames"]):
            raise ValueError(f"{clip['id']}: invalid output duration")
    return result


def describe(rig):
    """Build a parent-first graph, independently of the per-frame draw order."""
    parts = []
    indices = {name:i for i, name in enumerate(rig.parts)}
    feet = contact_names(rig.species)
    for name, p in rig.parts.items():
        owner = indices.get(p.parent, -1)
        role = parts[owner]["role"] if owner >= 0 else "other"
        swing = 0
        if name == "body" or name.startswith("body_strip"):
            role = "body"
        elif name in ("head", "face", "mask"):
            role = "head"
        elif name.startswith(("ear", "other_ear", "tail", "feelers", "wing", "hind_far")) or name in (
                "crest", "beard", "belt", "bell", "ruff", "spire", "sting", "hind"):
            role = "follow"
            if "_tip" not in name and "_strip" not in name:
                swing = 3 if "ear" in name or name == "tail" else 1.5
        grip = rig.species == "pigman" and name in (
            "slot_tool", "slot_sweep", "grip", "brace", "near_arm", "far_arm",
            "near_wrist", "far_wrist")
        # Mesh triangles and rigid tools cannot be rotated independently.
        locked = (name.startswith(("body_strip", "slot_")) or name in (
            "body", "grip", "brace", "pole", "cane_tip", "leader", "line", "float"))
        if name.startswith("tail_strip") or (name == "tail" and "tail_strip1_0" in indices):
            locked, role, swing = True, "body", 0
        proxy = name.split("_tip")[0] if "_tip" in name else None
        parts.append(dict(id=name, center=p.center, pivot=p.pivot, parent=p.parent,
                          owner=owner, role=role, foot=name in feet, locked=locked,
                          swing=swing, grip=grip, proxy=indices.get(proxy, -1),
                          w=p.image.width, h=p.image.height))
    return parts


def data_for(draw, clips):
    rig = draw.rig
    return dict(version=1, actor=dict(id=rig.species, key=rig.key, family=FAMILY[rig.species]),
                floor=FLOOR, presets=draw.director.script.preset, parts=draw.parts, clips=clips)


def source_clip(draw, action):
    """Sample only author poses, before the shared constraint pass and game FX."""
    count, fps = draw.clips[action]
    rig, director = draw.rig, draw.director
    indices = {n:i for i,n in enumerate(rig.parts)}
    records, poses = [], []
    for i in range(count):
        frame = director.frame(action, 0 if action == "idle" else i)
        if action == "idle":
            frame.frame = i
            frame.phase = i / count
        if director.script.take:
            from .take import apply_take
            apply_take(rig, frame, director.script.take, rig.view)
        record = {"bones":[(indices[p.name], *m) for p,m in frame.elements()]}
        if frame.ground_lock or action == "death" or frame.sleep:
            record["settle"] = 1. if frame.ground_lock else (
                smooth((frame.phase-.38)/.62) if action == "death" else smooth(frame.sleep))
            draw.add_hulls()
        records.append(record)
        poses.append(frame)
    force = has_contact(rig.species, action)
    impact = count//2 if force else None
    walking = action in ("walk", "run")
    cfg = director.config[action]
    bridge = action in ("slide_in", "slide_out")
    # The woodcut binding is a physical constraint even without art direction.
    pin = max(cfg.get("lock_frames", 0), 5 if rig.species=="pigman" and action=="chop" else 0)
    clip = dict(id=action, fps=fps, impact=impact, frames=records, bridge=bridge,
                hold=cfg.get("hitstop_frames", 0), pin=pin,
                loop=action in LOOPS,
                originY=252 if rig.species == "pigman" else FLOOR,
                preserveBounce=walking and rig.species == "pigman",
                travel=150*speed(rig.species, action)/(fps*rig.scale) if walking else 0,
                target=poses[impact].markers.get("impact") if force else None)
    return clip, poses


def bake_clip(draw, action):
    clip, poses = source_clip(draw, action)
    frames, = solve(data_for(draw, [clip]))
    # Preserve the solver's exact centred matrices for the encoder. Going back
    # through inverse FK can put a stationary foot on opposite sides of a 1/8
    # pixel rounding tie. FK is still needed for sockets and marker queries.
    tiles = tuple(draw.rig.parts.values())
    display = []
    for f, row in zip(poses, frames, strict=True):
        solved = {i:tuple(m) for i,*m in row}
        display.append([(tiles[i],m) for i,m in solved.items()])
        parts = f.rig.parts
        anchor = None
        if "impact" in f.markers:
            anchor = "slot_tool" if f.visible.get("slot_tool") else "body"
            old = f.matrix(anchor)
            point = transform(inverse(old), f.markers["impact"])
        for i, p in enumerate(parts.values()):
            if i not in solved:
                continue
            a,b,c,d,x,y = solved[i]
            cx,cy = p.center
            f.place(p.name, (a,b,c,d,x-a*cx-c*cy,y-b*cx-d*cy))
        if anchor:
            new = f.point(anchor, point)
            if any(abs(a-b)>1e-8 for a,b in zip(new, f.markers["impact"])):
                f.markers["impact"] = new
    return poses,display
