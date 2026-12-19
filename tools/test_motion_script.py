"""Numeric checks for the script-driven authoring layer, without drawing frames."""
import json
import sys
from pathlib import Path
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from petanim.script import DEFAULT, Script, default_script
from petanim.stylize import remap, project
from petanim.core import transform
from pose_preview import prepare


class ScriptTests(unittest.TestCase):
    def test_invalid_configuration(self):
        for path,value in (
            (("defaults","squash_intensity"),1), (("defaults","snap_frames"),2.5),
            (("defaults","overshoot_damping"),0), (("defaults","3d_depth_scale"),float("inf")),
            (("species","pigman","chopp"),{}), (("actions","walk","snap_strength"),1),
            (("poses","fell","keys"),[[0,0,0,0,0],[0,1,1,1,1]]),
            (("species","pigman","chop","pose"),"missing")
        ):
            data = json.loads(DEFAULT.read_text())
            group = data
            for part in path[:-1]:
                group = group[part]
            group[path[-1]] = value
            with self.subTest(path=path), self.assertRaises(ValueError):
                Script(data)

    def test_only_targeted_actors(self):
        book = default_script()
        self.assertTrue(book.resolve("pigman","chop"))
        self.assertFalse(book.resolve("pigman","sleep_loop"))
        self.assertFalse(book.resolve("beefalo","walk"))
        self.assertFalse(book.resolve("butterfly","attack"))

    def test_pins_and_snap(self):
        cfg = default_script().resolve("pigman","chop")
        for strength in (0,.25,1):
            sample = [remap(i,30,.346,dict(cfg,snap_strength=strength)) for i in range(30)]
            self.assertEqual(sorted(sample),sample)
            self.assertEqual(sample[0],0)
            self.assertEqual(sample[15:],list(range(15,30)))
            if strength==1:
                self.assertAlmostEqual(sample[12],.346*30)
                self.assertLess(sample[11],sample[12])
                self.assertLess(sample[12],sample[13])
                self.assertGreater(sample[15]-sample[14],sample[14]-sample[13])
        for action in ("walk","run"):
            cfg = default_script().resolve("pigman",action)
            self.assertEqual(remap(4,18,.35,cfg),4)

    def test_depth_at_hinge(self):
        matrix = project((23,51),1,1.3,0)
        for actual,expected in zip(transform(matrix,(23,51)),(23,51)):
            self.assertAlmostEqual(actual,expected)
        self.assertAlmostEqual(transform(matrix,(33,51))[0],36)

    def test_worker_without_style_and_with_style(self):
        data=json.loads(DEFAULT.read_text())
        data["enabled"] = []
        off=prepare("pet_pigman_foreman",script=Script(data))
        on=prepare("pet_pigman_foreman")
        for action in ("walk","run","chop"):
            displacement = 0
            for i in range(on.clips[action][0]):
                a,b=on.frame(action,i),off.frame(action,i)
                self.assertEqual(a.frame,b.frame)
                for side in ("far_foot","near_foot"):
                    anchor = on.rig.parts[side].pivot
                    if action!="chop":
                        self.assertEqual(a.source_frame,b.source_frame)
                    for x,y in zip(a.point(side,anchor),b.point(side,anchor)):
                        self.assertAlmostEqual(x,y,places=5)
                if action=="chop" and 15<=i<=20:
                    if 15<i<=17:
                        b=off.frame(action,15)
                    self.assertEqual(a.markers["impact"],b.markers["impact"])
                    for bone in ("slot_tool","grip","brace"):
                        for x,y in zip(a.matrix(bone),b.matrix(bone)):
                            self.assertAlmostEqual(x,y,places=6)
                displacement=max(displacement,abs(a.point("head",(120,130))[1]-b.point("head",(120,130))[1]))
            self.assertGreater(displacement,3)


if __name__=="__main__":
    unittest.main()
