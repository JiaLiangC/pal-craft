"""Optional offline integration test with a generated, known-motion calibration clip."""
import argparse
import json
from math import dist, sin, pi
from pathlib import Path
from statistics import mean
from tempfile import TemporaryDirectory

from petanim.take import load_take
import track_motion


POINTS = {"body":[143,142], "head":[111,55], "near_arm":[69,102], "far_arm":[220,97]}


def fixture(folder, browser_file=None):
    import av
    import numpy as np
    rng = np.random.default_rng(2081)
    background = rng.integers(28,62,(192,288,3),dtype=np.uint8)
    sample = rng.integers(80,247,(4,10,10,3),dtype=np.uint8)
    patches = sample.repeat(4,axis=1).repeat(4,axis=2)
    path = browser_file or folder/"motion.mkv"
    prompts = folder/"points.json"
    prompts.write_text(json.dumps({"points":POINTS,"species":"pigman","action":"cast",
                                   "width":288,"height":192,"contact_seconds":.404}))
    reference = {k:[] for k in POINTS}
    with av.open(str(path), "w") as output:
        stream = output.add_stream("libx264" if browser_file else "ffv1", rate=30)
        codec = stream.cctx if hasattr(stream, "cctx") else stream.codec_context
        codec.width, codec.height = 288,192
        codec.pix_fmt = "yuv420p" if browser_file else "bgr0"
        if browser_file:
            codec.options = {"crf":"12"}
        for i in range(24):
            image = background.copy()
            u = sin(pi*i/23)
            for j,(name,(x,y)) in enumerate(POINTS.items()):
                dx = round(-u*(9+j))
                dy = round(u*(6-j)+sin(2*pi*i/23)*j)
                reference[name].append([dx,dy])
                x, y = x+dx, y+dy
                image[y-20:y+20,x-20:x+20] = patches[j]
            frame = av.VideoFrame.from_ndarray(image,format="rgb24")
            frame.pts = i
            for packet in stream.encode(frame):
                output.mux(packet)
        for packet in stream.encode():
            output.mux(packet)
    return path, prompts, reference


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--source",required=True)
    cli.add_argument("--checkpoint",required=True)
    cli.add_argument("--device",default="cpu",choices=("cpu","cuda","mps"))
    cli.add_argument("--out",type=Path,help="optional retained test take, not a production motion")
    cli.add_argument("--browser-fixture",type=Path,help="new MP4 for the tuner's MOTION_TEST_VIDEO")
    args = cli.parse_args()
    with TemporaryDirectory(prefix="pc-tracking-") as tmp:
        folder = Path(tmp)
        if args.browser_fixture and (args.browser_fixture.suffix != ".mp4" or args.browser_fixture.exists()):
            cli.error("--browser-fixture requires a new .mp4 path")
        video, prompts, reference = fixture(folder,args.browser_fixture)
        dest = folder/"take.json"
        # No smoothing on the reference measurement: measure the tracker,
        # not the deliberate lag introduced by the animation filters.
        track_motion.main(["--source",args.source,"--checkpoint",args.checkpoint,
                           "--video",str(video),"--points",str(prompts),"--device",args.device,
                           "--confirm-rights","--species","pigman","--action","cast",
                           "--smoothing","0","--out",str(dest)])
        result = load_take(dest)
        errors = [dist(expected,actual) for name, rows in reference.items()
                  for expected,actual in zip(rows,result["tracks"][name],strict=True)]
        print(f"{len(errors)} predicted positions: mean {mean(errors):.3f} px, max {max(errors):.3f} px")
        if result["impact"] != 12 or mean(errors) > 2 or max(errors) > 5:
            raise AssertionError("tracker lost a calibration point or changed the contact clock")
        if args.out:
            with args.out.open("x",encoding="utf8") as stream:
                stream.write(dest.read_text(encoding="utf8"))


if __name__ == "__main__":
    main()
