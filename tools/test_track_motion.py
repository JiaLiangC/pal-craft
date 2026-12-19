"""Synthetic point tests only. No movie, model, game data or optional modules."""
import json
from math import isfinite
from pathlib import Path
from subprocess import run
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest

import track_motion as track
from petanim.take import apply_take, load_take, validate_take


NAMES = ("body", "head", "near_wrist", "far_wrist", "belt")


def points(count=4):
    # Constant velocity along x, quadratic along y, independent bind positions.
    return {name: [[100 + j*20 + 3*t, 10+j+t*t, .9] for t in range(9)]
            for j, name in enumerate(NAMES[:count])}


def convert(rows, **kwargs):
    options = dict(species="pigman", action="cast", contact=3)
    options.update(kwargs)
    return track.convert(rows, **options)


class Retarget(unittest.TestCase):
    def test_timestamped_picker_respects_nonuniform_source_time(self):
        times = [1.8,1.83,1.9,1.931,1.965,2.0]
        self.assertEqual(track._contact_frame(None,.10,times),2)
        self.assertEqual(track._contact_frame(None,.130,times),2)
        self.assertEqual(track._contact_frame(1,.130,times),1)
        for ts in (None,.001,.20,.24,-1,True):
            with self.assertRaises(ValueError):
                track._contact_frame(None,ts,times)
        with self.assertRaisesRegex(ValueError,"presentation times"):
            track._contact_frame(None,.1,[0,.05,None,.2])

    def test_piecewise_clock_and_anchors(self):
        result = convert(points(5), scale=2, flip_x=True, smoothing=0)
        self.assertEqual(set(result), {"version","species","action","fps","frames","impact","tracks"})
        self.assertEqual((result["version"], result["species"], result["action"]), (1,"pigman","cast"))
        self.assertEqual((result["fps"], result["frames"], result["impact"]), (30,24,12))
        for rows in result["tracks"].values():
            self.assertEqual(len(rows), 24)
            self.assertEqual(rows[0], [0,0])
            self.assertEqual(rows[6], [-9,5])  # halfway between source frames 1 and 2
            self.assertEqual(rows[12], [-18,18])
            self.assertEqual(rows[-1], [-48,128])
        self.assertEqual(result["tracks"]["head"], result["tracks"]["body"])

    def test_smoothing_preserves_origin_contact_and_end(self):
        raw = convert(points(), smoothing=0)["tracks"]["head"]
        soft = convert(points())["tracks"]["head"]
        self.assertNotEqual(raw, soft)
        for frame in (0, 12, 23):
            self.assertEqual(soft[frame], raw[frame])
        self.assertTrue(all(isfinite(v) and abs(v) <= 160 for row in soft for v in row))

    def test_only_supported_special_actions(self):
        for species, action, n in (("pigman","guard",24), ("beefalo","haul",30),
                                   ("bee","cast",24), ("shadow_monkey","haul",30)):
            result = convert(points(), species=species, action=action)
            self.assertEqual((result["frames"],result["impact"]), (n,n//2))
            self.assertEqual(result["tracks"]["body"][n//2], [9,9])
        for species, action in (("pigman","run"),("pigman","attack"),("pigman","chop"),
                                ("rabbit","haul"),("butterfly","guard"),("unknown","cast")):
            with self.subTest(species=species, action=action), self.assertRaises(ValueError):
                convert(points(), species=species, action=action)

    def test_no_extrapolation_or_invented_contact(self):
        for i in (0,3,8):
            for missing in (None, [123,42,False], [1,2,None], [1,2], [1,2,.69]):
                data = points()
                data["head"][i] = missing
                with self.subTest(i=i, missing=missing), self.assertRaisesRegex(ValueError,"anchor"):
                    convert(data, max_gap=2)
        data = points()
        data["body"][4:7] = [None]*3
        with self.assertRaisesRegex(ValueError,"occluded for 3"):
            convert(data, max_gap=2)

    def test_short_gap_is_explicit_and_bounded(self):
        rows = points()
        rows["body"][1] = None
        rows["body"][2] = [9999,9999,.25]
        for maximum in (0,1):
            with self.assertRaisesRegex(ValueError, "occluded"):
                convert(rows, max_gap=maximum)
        result = convert(rows, max_gap=2, smoothing=0)
        self.assertEqual(result["tracks"]["body"][4], [3,3])
        self.assertEqual(result["tracks"]["body"][8], [6,6])
        self.assertEqual(result["tracks"]["body"][12], [9,9])

    def test_input_shape_and_numeric_limits(self):
        bad = [points(3), dict(points(5), extra=points()["body"])]
        for name in ("Slot", "slot_head", "bad.key", "two words", ""):
            data = points()
            data[name] = data.pop("body")
            bad.append(data)
        for row in ([True, 2, .9], [1,2,1.3], [1,2,float("nan")], [float("inf"),2,.9],
                    [1], "bad", [1,2,3,4], [None,2,.95]):
            data = points()
            data["body"][0] = row
            bad.append(data)
        bad.append(dict(points(), body=[[0,0]]*5))
        for i, data in enumerate(bad):
            with self.subTest(i=i), self.assertRaises(ValueError):
                convert(data)
        for opts in (dict(contact=0),dict(contact=8),dict(contact=3.5),dict(max_gap=3),
                     dict(threshold=0),dict(scale=float("inf")),dict(scale=0),dict(smoothing=1.5)):
            with self.subTest(options=opts), self.assertRaises(ValueError):
                convert(points(), **opts)

    def test_outliers_rejected_before_downsampling(self):
        data = {name: [[10,10] for _ in range(121)] for name in NAMES}
        data["body"][1] = [171,10]
        with self.assertRaisesRegex(ValueError, "160 bind units"):
            convert(data, contact=60)
        data["body"][1] = [170,10]
        self.assertEqual(convert(data, contact=60)["frames"], 24)

    def test_predictor_query_order_and_visibility_shapes(self):
        seeds = {name:[j*5,j*3] for j,name in enumerate(NAMES)}
        queries = track._queries(seeds,21,13)
        self.assertEqual(queries, [[0,*pair] for pair in seeds.values()])
        with self.assertRaisesRegex(ValueError, "belt.x"):
            track._queries(seeds,20,13)
        positions = [[[x+i,y-i] for _,x,y in queries] for i in range(9)]
        visible = [[True]*5 for _ in positions]
        nested = [[[v] for v in row] for row in visible]
        direct = track._predictions(seeds, positions, visible)
        self.assertEqual(direct, track._predictions(seeds, positions, nested))
        self.assertEqual(convert(direct)["tracks"]["belt"][12], [3,-3])
        visible[3][1] = False
        with self.assertRaisesRegex(ValueError, "anchor"):
            convert(track._predictions(seeds, positions, visible))
        with self.assertRaisesRegex(ValueError, "lengths differ"):
            track._predictions(seeds, positions, visible[:-1])


def pose():
    # Numerical bind data only. The body has scale, rotation and shear; an
    # untracked shoulder sits between the two tracked levels of the hierarchy.
    parts = {}
    for name, parent in (("body",None), ("body_strip1_0",None), ("head","body"),
                         ("lid","head"), ("shoulder","body"), ("near_wrist","shoulder"),
                         ("far_wrist","body")):
        parts[name] = SimpleNamespace(layer=name, parent=parent, visible=True,
                                      image=SimpleNamespace(size=(80,60)))
    rig = SimpleNamespace(parts=parts, key="test", view="side", species="pigman", sockets={})
    frame = SimpleNamespace(rig=rig, count=24, action="cast", frame=12, visible={}, local={
        "body": (0,2,-3,.25,180,214), "shoulder": (.8,.25,0,1,2,6),
        "head": (1,0,.1,.95,0,-4), "lid": (1,0,0,1,3,8),
    })

    def matrix(name):
        if name is None:
            return 1,0,0,1,0,0
        a,b,c,d,x,y = matrix(parts[name].parent)
        u,v,w,z,tx,ty = frame.local.get(name,(1,0,0,1,0,0))
        return a*u+c*v, b*u+d*v, a*w+c*z, b*w+d*z, a*tx+c*ty+x, b*tx+d*ty+y

    frame.matrix = matrix
    return rig,frame


class Take(unittest.TestCase):
    def test_clock_origin_and_shape(self):
        self.assertIsNone(load_take(None))
        for name,value in (("version",True), ("action","walk"), ("species","imaginary"),
                           ("fps",30.0), ("frames",25), ("impact",13), ("extra",None)):
            with self.subTest(name=name), self.assertRaises(ValueError):
                validate_take(dict(convert(points()), **{name:value}))
        for value in ([0,1], [0,0,0], [True,0], [float("nan"),0], [0,float("inf")]):
            data = convert(points())
            data["tracks"]["body"][0] = value
            with self.assertRaisesRegex(ValueError, "tracks.body"):
                validate_take(data)
        data = convert(points())
        data["tracks"]["body"][12] = [-160,160]
        self.assertIs(validate_take(data), data)
        data["tracks"]["head"][1] = [160.01,0]
        with self.assertRaisesRegex(ValueError, "160"):
            validate_take(data)
        data = convert(points())
        data["tracks"]["head"].pop()
        with self.assertRaisesRegex(ValueError, "24 frames"):
            validate_take(data)

    def test_world_offsets_once_across_nested_transforms_and_mesh(self):
        rig, f = pose()
        data = convert(points())
        data["tracks"]["near_wrist"][12] = [-4,2]
        data["tracks"]["head"][12] = [3,-6]
        data["tracks"]["far_wrist"][12] = [0,0]
        data["tracks"] = dict(reversed(list(data["tracks"].items())))
        before = {name:f.matrix(name) for name in rig.parts}
        self.assertTrue(apply_take(rig,f,data,"side"))
        for name, shift in (("body",(9,9)), ("body_strip1_0",(9,9)), ("head",(3,-6)),
                            ("lid",(3,-6)), ("shoulder",(9,9)), ("near_wrist",(-4,2)),
                            ("far_wrist",(0,0))):
            after = f.matrix(name)
            self.assertEqual(after[:4], before[name][:4])
            for j in (0,1):
                self.assertAlmostEqual(after[4+j] - before[name][4+j], shift[j])

    def test_nonmatches_and_first_frame_are_unchanged(self):
        rig, f = pose()
        data = convert(points())
        before = f.local.copy()
        self.assertFalse(apply_take(rig,f,None,"side"))
        for view in ("front","back"):
            self.assertFalse(apply_take(rig,f,data,view))
        for attr, value in (("species","bee"),("action","guard")):
            self.assertFalse(apply_take(rig,f,dict(data,**{attr:value}),"side"))
        f.frame = 0
        self.assertTrue(apply_take(rig,f,data,"side"))
        self.assertEqual(f.local,before)

    def test_bad_bone_hidden_slot_or_torn_pose_rejected_atomically(self):
        for case in ("missing","hidden","slot","strip","stretch","singular"):
            rig, f = pose()
            data = convert(points())
            tracks = data["tracks"]
            if case=="missing":
                tracks["mistyped"] = tracks.pop("far_wrist")
            elif case=="hidden":
                f.visible["far_wrist"] = False
            elif case=="slot":
                rig.parts["far_wrist"].layer = "slot_tool"
            elif case=="strip":
                tracks["body_strip1_0"] = tracks.pop("far_wrist")
            elif case=="stretch":
                tracks["far_wrist"][12] = [150,150]
            else:
                f.local["shoulder"] = (1,1,1,1,1,1)
                tracks["near_wrist"][12] = [4,3]
            before = f.local.copy()
            with self.subTest(case=case), self.assertRaises(ValueError) as raised:
                apply_take(rig,f,data,"side")
            if case=="hidden":
                self.assertIn("far_wrist[12]", str(raised.exception))
                self.assertIn("hidden", str(raised.exception))
            self.assertEqual(f.local,before)


class CommandLine(unittest.TestCase):
    def test_picker_action_mismatch(self):
        data = {"species":"pigman","action":"guard","points":{k:[40,50] for k in NAMES}}
        self.input.write_text(json.dumps(data))
        self.assertEqual(track._point_file(self.input,"pigman","guard"),data)
        with self.assertRaisesRegex(ValueError,"does not match"):
            track._point_file(self.input,"pigman","cast")

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.input = self.root / "in.json"
        self.output = self.root / "out.json"

    def invoke(self, *args):
        cmd = [sys.executable, "-B", "-S", str(Path(track.__file__).resolve()),
               "--species", "pigman", "--action", "cast", "--contact", "3",
               "--out", str(self.output), *map(str,args)]
        return run(cmd, cwd=self.root, capture_output=True, text=True, timeout=10)

    def test_without_site_packages(self):
        self.input.write_text(json.dumps({"tracks":points()}), encoding="utf-8")
        result = self.invoke("--tracks",self.input,"--flip-x","--scale","0.5")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(load_take(self.output), convert(points(), flip_x=True, scale=.5))

    def test_invalid_json_never_overwrites_existing_take(self):
        self.output.write_text("existing", encoding="utf-8")
        for content, reason in (('{"tracks":{"body":[],"body":[]}}',"duplicate"),
                                ('{"tracks":{"bad":NaN}}',"nonfinite")):
            self.input.write_text(content, encoding="utf-8")
            result = self.invoke("--tracks",self.input)
            self.assertNotEqual(result.returncode,0)
            self.assertIn(reason,result.stderr)
            self.assertEqual(self.output.read_text(encoding="utf-8"),"existing")

    def test_no_network_or_implicit_model(self):
        for args, reason in ((["--video","missing.mp4"],"--confirm-rights"),
                             (["--tracks","https://example.invalid/data.json"],"local file"),
                             (["--video","missing.mp4","--points","missing.json","--confirm-rights",
                               "--source","https://example.invalid/repo","--checkpoint","x.pth"],"local file")):
            result = self.invoke(*args)
            self.assertNotEqual(result.returncode,0)
            self.assertIn(reason,result.stderr)
            self.assertFalse(self.output.exists())
        with self.assertRaisesRegex(ValueError, "incomplete CoTracker3"):
            track._predictor(self.root)


if __name__ == "__main__":
    unittest.main()
