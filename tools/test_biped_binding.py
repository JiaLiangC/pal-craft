"""Landmark, post-filter attachment and inherited sampling regressions."""
from copy import deepcopy
from math import dist
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from petanim import woodcut
from check_pet_banks import Motion
from petanim.biped_rig import Binding, manifest
from petanim.metrics import polar
from petanim.script import default_script
from pose_preview import prepare


class Bindings(unittest.TestCase):
    def test_reflected_tool_does_not_jump_when_scale_crosses_one(self):
        tracker = Motion("run")
        for scale in (.97,1.03):
            tracker.turns({"axe":polar((1,0,0,-scale,0,0))})
        with self.assertRaisesRegex(ValueError,"parity"):
            tracker.turns({"axe":polar((1,0,0,1,0,0))})
        with self.assertRaisesRegex(ValueError,"jumps"):
            tracker.turns({"axe":polar((0,1,1,0,0,0))})

    def test_chart_is_resolution_independent(self):
        data = deepcopy(manifest())
        before = Binding("pigman","pet_pigman_foreman","front",data)
        data["basis"] *= 2
        for k, v in data["skins"]["pigman"]["default"].items():
            data["skins"]["pigman"]["default"][k] = [2*x for x in v] if type(v)==list else 2*v
        after = Binding("pigman","pet_pigman_foreman","front",data)
        self.assertEqual(before.origin,after.origin)
        self.assertEqual(before.drop,after.drop)
        self.assertEqual(before.anchors,after.anchors)
        self.assertEqual(before.lengths,after.lengths)
        self.assertAlmostEqual(after.segment("forearm"),dist(after.point("elbow"),after.point("hand")))

    def test_rejects_collapsed_bones_and_invalid_rom(self):
        data = deepcopy(manifest())
        skin = data["skins"]["bunnyman"]["default"]
        skin["hand"] = skin["elbow"]
        with self.assertRaisesRegex(ValueError,"degenerate"):
            Binding("bunnyman","pet_bunnyman","side",data)
        data = deepcopy(manifest())
        data["rom"]["knee"] = [160,40]
        with self.assertRaisesRegex(ValueError,"range"):
            Binding("shadow_monkey","pet_shadow_monkey","side",data)

    def test_ankle_after_dynamics(self):
        draw = prepare("pet_pigman_foreman")
        for action in ("idle","chop","walk","run"):
            for i in range(draw.clips[action][0]):
                f = draw.frame(action,i)
                for side in ("near","far"):
                    part = draw.rig.parts[side+"_foot"]
                    shin = f.point(side+"_leg",part.pivot)
                    self.assertLess(dist(shin,f.point(part.name,part.pivot)),1e-7,(action,i,side))

    def test_trial_cannot_contaminate_production(self):
        script = deepcopy(default_script())
        draw = prepare("pet_pigman_foreman",script=script)
        def blade():
            return draw.frame("chop",8).markers["impact"]
        start = blade()
        import json
        data = json.loads(woodcut.SCRIPT_PATH.read_text())
        data["tracks"]["handle"]["keys"][6][1] -= 2
        script.stroke = woodcut.Stroke(data)
        draw.invalidate()
        self.assertGreater(dist(start,blade()),.5)
        script.stroke = None
        draw.invalidate()
        self.assertEqual(start,blade())
        self.assertIsNone(default_script().stroke)


if __name__=="__main__":
    unittest.main()
