"""Retarget 4-5 points from an authorized original clip to bind-canvas offsets.

No downloads. The optional video path imports trusted local CoTracker3 source
and reads separately obtained weights. The upstream model is CC BY-NC 4.0.
See https://github.com/facebookresearch/co-tracker and
https://huggingface.co/facebook/cotracker3 for licenses and prerequisites.

--tracks takes {"tracks":{"body":[[x,y,confidence], ...], ...}}.
--points takes {"points":{"body":[x,y], ...}} on frame zero of a local clip.
Coordinates are image pixels, y down. --contact is a zero-based source frame.
"""
import argparse
from bisect import bisect_right
from importlib import import_module
import json
from math import isfinite, pi, sin
from pathlib import Path
from pickle import UnpicklingError
import sys

from petanim.second_order import filter_track
from petanim.take import ACTIONS, LIMIT, check_names, read_json, timing, validate_take


MAX_FRAMES = 240


def _number(value, name, low, high):
    if type(value) not in (int, float) or not low <= value <= high:
        raise ValueError(f"{name}: expected a finite number in [{low}, {high}]")
    return value


def _mix(a, b, u):
    return tuple(x + (y - x) * u for x, y in zip(a, b))


def _observations(rows, name, threshold, contact, max_gap):
    # Entirely unscored pairs are explicit manual observations. In a scored
    # track a missing score is unknown, never an implicit high confidence.
    scored = any(isinstance(row, list) and len(row) == 3 for row in rows)
    samples = []
    for i, row in enumerate(rows):
        key = f"tracks.{name}[{i}]"
        if row is None:
            samples.append(None)
            continue
        if not isinstance(row, list) or len(row) not in (2, 3):
            raise ValueError(f"{key}: expected [x,y], [x,y,confidence] or null")
        score = row[2] if len(row) == 3 else None if scored else 1
        if isinstance(score, bool):
            score = int(score)
        if score is None or _number(score, key + ".confidence", 0, 1) < threshold:
            samples.append(None)
        else:
            samples.append(tuple(_number(row[j], f"{key}[{j}]", -1e7, 1e7) for j in (0, 1)))
    for i in (0, contact, len(rows)-1):
        if samples[i] is None:
            raise ValueError(f"tracks.{name}[{i}]: missing or occluded anchor")
    start = 0
    for i, point in enumerate(samples):
        if point is None:
            continue
        gap = i - start - 1
        if gap > max_gap:
            raise ValueError(f"tracks.{name}[{start+1}:{i}]: occluded for {gap} frames; "
                             "correct the observations or choose another clip")
        for j in range(start+1, i):
            samples[j] = _mix(samples[start], point, (j-start)/(i-start))
        start = i
    return samples


def _retime(samples, contact, frames, impact):
    """Map both intervals independently; integer anchors are copied exactly."""
    for i in range(frames):
        if i <= impact:
            t = contact * i / impact
        else:
            t = contact + (len(samples)-1-contact) * (i-impact) / (frames-1-impact)
        j = int(t)
        yield samples[j] if t == j else _mix(samples[j], samples[j+1], t-j)


def _soften(values, fps, impact, amount):
    if not amount:
        return values
    response = filter_track(values, fps, 5, .85, .35, loop=False)
    result = list(values)
    # Ease the correction in and out on either side of the actual contact.
    for start, stop in ((0, impact), (impact, len(values)-1)):
        for i in range(start+1, stop):
            weight = amount * sin(pi * (i-start)/(stop-start))**2
            result[i] += weight * (response[i] - values[i])
    return result


def _bounds(offsets, name):
    for i, row in enumerate(offsets):
        if any(not isfinite(x) or abs(x) > LIMIT for x in row):
            raise ValueError(f"tracks.{name}[{i}]: offset exceeds {LIMIT} bind units; reduce --scale")


def convert(tracks, *, species, action, contact, scale=1, flip_x=False,
            threshold=.7, max_gap=0, smoothing=.3):
    """Create control offsets; rig existence is checked by the consuming author."""
    frames, fps, impact = timing(species, action)
    check_names(tracks)
    _number(scale, "scale", 1e-6, 1e4)
    _number(threshold, "threshold", 1e-6, 1)
    _number(smoothing, "smoothing", 0, 1)
    if type(flip_x) is not bool:
        raise ValueError("flip_x must be boolean")
    if type(max_gap) is not int or not 0 <= max_gap <= 2:
        raise ValueError("max_gap must be an integer from 0 to 2")
    count = None
    output = {}
    for name, rows in tracks.items():
        if not isinstance(rows, list) or not 3 <= len(rows) <= MAX_FRAMES:
            raise ValueError(f"tracks.{name}: expected 3 to {MAX_FRAMES} source frames")
        if count is not None and count != len(rows):
            raise ValueError(f"tracks.{name}: unequal source lengths")
        count = len(rows)
        if type(contact) is not int or not 0 < contact < count-1:
            raise ValueError(f"contact must be an interior source frame (1..{count-2})")
        source = _observations(rows, name, threshold, contact, max_gap)
        x0, y0 = source[0]
        offsets = [((x-x0)*(-scale if flip_x else scale), (y-y0)*scale) for x,y in source]
        _bounds(offsets, name)
        axes = zip(*_retime(offsets, contact, frames, impact))
        xy = [_soften(axis, fps, impact, smoothing) for axis in axes]
        output[name] = [list(pair) for pair in zip(*xy)]
        output[name][0] = [0, 0]
        _bounds(output[name], name)
    return validate_take(dict(version=1, species=species, action=action, fps=fps,
                              frames=frames, impact=impact, tracks=output))


def _local(value):
    if "://" in str(value) or str(value).startswith(("//", "\\\\")):
        raise ValueError("only local file paths are supported")
    return Path(value).expanduser().resolve()


def _read(path, key):
    data = read_json(_local(path))
    if not isinstance(data, dict) or key not in data:
        raise ValueError(f"{path}: expected an object containing {key!r}")
    check_names(data[key])
    return data[key]


def _queries(points, width, height):
    check_names(points)
    if width < 2 or height < 2:
        raise ValueError("invalid image size")
    result = []
    for name, xy in points.items():
        if not isinstance(xy, list) or len(xy) != 2:
            raise ValueError(f"points.{name}: expected a first-frame [x,y] pair")
        result.append([0, _number(xy[0], name + ".x", 0, width-1),
                       _number(xy[1], name + ".y", 0, height-1)])
    return result


def _contact_frame(number, seconds, times):
    """Use presentation timestamps, not an assumed 30 fps or a rounded duration."""
    if number is None:
        if seconds is None:
            raise ValueError("supply --contact or export contact_seconds with the point picker")
        if (len(times)<3 or any(t is None or not isfinite(t) for t in times)
                or any(a>=b for a,b in zip(times,times[1:]))):
            raise ValueError("missing or inconsistent presentation times; specify --contact")
        stamp = _number(seconds, "contact_seconds", 0, times[-1]-times[0])
        number = bisect_right(times,times[0]+stamp+1e-9)-1
    if type(number) is not int or not 0 < number < len(times)-1:
        raise ValueError("contact must be an interior source frame")
    return number


def _point_file(path, species, action):
    data = read_json(_local(path))
    if not isinstance(data,dict) or "points" not in data:
        raise ValueError(f"{path}: expected an object containing 'points'")
    check_names(data["points"])
    if data.get("species",species)!=species or data.get("action",action)!=action:
        raise ValueError("point file species or action does not match the requested take")
    return data


def _predictions(names, positions, visible):
    """Normalize offline predictor layouts [T,N] and [T,N,1] after batch selection."""
    if len(positions) != len(visible):
        raise ValueError("CoTracker position/visibility lengths differ")
    tracks = {name: [] for name in names}
    for points, mask in zip(positions, visible):
        if len(points) != len(tracks) or len(mask) != len(tracks):
            raise ValueError("CoTracker point count does not match the queries")
        for name, point, score in zip(tracks, points, mask):
            if isinstance(score, list) and len(score) == 1:
                score = score[0]
            if len(point) != 2:
                raise ValueError("CoTracker must return xy pairs")
            tracks[name].append([*point, score])
    return tracks


def _predictor(root):
    # Import only an explicitly selected, complete, trusted checkout. Avoid
    # torch.hub entirely: neither hub code nor default weights may be fetched.
    files = ("cotracker/__init__.py", "cotracker/predictor.py",
             "cotracker/models/build_cotracker.py",
             "cotracker/models/core/cotracker/cotracker3_offline.py")
    for name in files:
        path = (root / name).resolve()
        if not path.is_relative_to(root) or not path.is_file():
            raise ValueError(f"incomplete CoTracker3 source: {name}")
    previous = sys.modules.get("cotracker")
    if previous and Path(previous.__file__).resolve() != root / files[0]:
        raise ValueError("a different CoTracker checkout is already loaded")
    sys.path.insert(0, str(root))
    try:
        module = import_module("cotracker.predictor")
        if Path(module.__file__).resolve() != root / files[1]:
            raise ValueError("predictor resolved outside the selected checkout")
        return module.CoTrackerPredictor
    finally:
        sys.path.pop(0)


def _video(args):
    if not (args.confirm_rights and args.source and args.checkpoint and args.points):
        raise ValueError("--video requires --confirm-rights, --points, --source and --checkpoint")
    path, root, weights = map(_local, (args.video, args.source, args.checkpoint))
    if not path.is_file() or not weights.is_file() or not root.is_dir():
        raise ValueError("expected a local clip, complete CoTracker3 source directory and checkpoint file")
    selection = _point_file(args.points, args.species, args.action)
    points = selection["points"]
    try:
        import av
        import torch
        factory = _predictor(root)
    except ImportError as error:
        raise ValueError(f"missing optional video dependency: {error}; install PyAV, PyTorch and "
                         "the local CoTracker3 requirements, or use --tracks") from error

    images, times = [], []
    with path.open("rb") as stream, av.open(stream, options={"protocol_whitelist": "pipe"}) as clip:
        for frame in clip.decode(video=0):
            if not images:
                w, h = frame.width, frame.height
                if (selection.get("width", w), selection.get("height", h)) != (w,h):
                    raise ValueError("point file dimensions do not match video; check rotation or scaling")
                prompts = _queries(points, w, h)
            if (frame.width, frame.height) != (w, h):
                raise ValueError("clip changes resolution")
            if len(images) >= MAX_FRAMES or w*h*(len(images)+1) > 64_000_000:
                raise ValueError("trim or downscale the clip (240 frames, 64 million pixels total)")
            images.append(torch.from_numpy(frame.to_ndarray(format="rgb24")))
            times.append(frame.time)
    contact = _contact_frame(args.contact, selection.get("contact_seconds"), times)
    model = factory(checkpoint=None, offline=True, v2=False, window_len=60)
    state = torch.load(weights, map_location="cpu", weights_only=True)
    if not isinstance(state, dict):
        raise ValueError("CoTracker3 checkpoint does not contain a state dictionary")
    model.model.load_state_dict(state.get("model", state))
    model.to(args.device).eval()
    video = torch.stack(images).permute(0,3,1,2).unsqueeze(0).to(args.device, dtype=torch.float32)
    queries = torch.tensor([prompts], device=args.device, dtype=torch.float32)
    with torch.inference_mode():
        positions, visible = model(video, queries=queries)
    return _predictions(points, positions[0].cpu().tolist(), visible[0].cpu().tolist()), contact


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    source = cli.add_mutually_exclusive_group(required=True)
    source.add_argument("--tracks", help="local tracked-point JSON (standard library only)")
    source.add_argument("--video", help="local constant-rate clip you own or have permission to adapt")
    cli.add_argument("--confirm-rights", action="store_true", help="confirm authorization for this clip")
    cli.add_argument("--points", help="first-frame point JSON for --video")
    cli.add_argument("--source", help="trusted local CoTracker3 checkout, not a URL")
    cli.add_argument("--checkpoint", help="local scaled_offline.pth or baseline_offline.pth")
    cli.add_argument("--device", choices=("cpu","cuda","mps"), default="cpu")
    cli.add_argument("--species", required=True)
    cli.add_argument("--action", choices=ACTIONS, required=True)
    cli.add_argument("--contact", type=int, help="source frame (0-based), overrides point-picker time")
    cli.add_argument("--scale", type=float, default=1, help="bind units per pixel")
    cli.add_argument("--flip-x", action="store_true", help="mirror right-facing source motion")
    cli.add_argument("--threshold", type=float, default=.7, help="minimum visibility, default 0.7")
    cli.add_argument("--max-gap", type=int, choices=(0,1,2), default=0,
                     help="opt into interpolation of short, bounded, non-contact gaps")
    cli.add_argument("--smoothing", type=float, default=.3, help="secondary motion mix, 0 to 1")
    cli.add_argument("--out", required=True, help="output control JSON")
    args = cli.parse_args(argv)
    try:
        timing(args.species, args.action)
        dest = _local(args.out)
        if dest.suffix.lower() != ".json" or any(dest == _local(p) for p in
                (args.tracks, args.video, args.points, args.checkpoint) if p):
            raise ValueError("--out must be a separate local JSON file")
        if args.tracks and any((args.video, args.points, args.checkpoint, args.source)):
            raise ValueError("--tracks cannot be combined with model or prompt options")
        if args.tracks:
            if args.contact is None:
                raise ValueError("--tracks requires a zero-based --contact frame")
            rows, contact = _read(args.tracks, "tracks"), args.contact
        else:
            rows, contact = _video(args)
        result = convert(rows, species=args.species, action=args.action, contact=contact,
                         scale=args.scale, flip_x=args.flip_x, threshold=args.threshold,
                         max_gap=args.max_gap, smoothing=args.smoothing)
        text = json.dumps(result, allow_nan=False, separators=(",", ":"))
        dest.write_text(text+"\n", encoding="utf-8")
        print(f"{dest}: {len(rows)} points, source {contact} -> {args.action} frame {result['impact']}")
    except (ValueError, RuntimeError, OSError, IndexError, TypeError, UnpicklingError) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
