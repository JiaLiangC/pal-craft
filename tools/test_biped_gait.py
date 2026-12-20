"""Pigman hoof, knee and support regressions on baked camera-space poses."""

from math import dist
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image
from build_pets import WIDTH
from petanim.biped_gait import reseat
from petanim.compiler import PROPS, sampler
from petanim.core import Frame, Rig
from petanim.qa_geometry import Snapshot, sockets
from petanim.qa_support import check
from petanim.support import SupportAudit
from pose_preview import image


class Ankle(unittest.TestCase):
    def pose(self, kind="pigman", action="run", visible=True):
        tile = Image.new("RGBA", (18, 38), "white")
        rig = Rig(kind, "test", "test", tile, {}, 1)
        rig.part("near_thigh", tile, (9, 0), visible=visible)
        rig.part("near_leg", tile, (9, 0))
        rig.part("near_foot", tile, (9, 34), "near_leg")
        frame = Frame(rig, action, 1, 18)
        frame.set("near_leg", dx=30, dy=140, angle=26, sy=.92)
        frame.set("near_foot", dx=8, dy=10, angle=-18)
        return frame

    def test_hoof_world_pose_is_invariant(self):
        f = self.pose()
        fixed = f.matrix("near_foot")
        start = f.point("near_leg", (9, 0))
        reseat(f)
        self.assertLess(dist(start, f.point("near_leg", (9, 0))), 1e-8)
        self.assertLess(dist(fixed, f.matrix("near_foot")), 1e-8)
        self.assertLess(dist(f.point("near_leg", (9, 34)), f.point("near_foot", (9, 34))), 1e-8)

    def test_skip_hidden_folded_and_other_species(self):
        for f in (self.pose(visible=False), self.pose("bunnyman"), self.pose(action="sleep_loop"),
                  self.pose(action="death"), self.pose(action="hit")):
            before = f.local.copy()
            reseat(f)
            self.assertEqual(f.local, before)


class PlantedPig(unittest.TestCase):
    def test_all_forms_and_facings(self):
        props = {name: image("prop_"+name) for name in PROPS}
        for key in ("pet_pigman_base", "pet_pigman_foreman", "pet_pigman_shiny", "pet_evo_pigman_moon_pig"):
            ref = image(key)
            for view in ("side", "front", "back"):
                draw = sampler("pigman", key, "test", ref, props, WIDTH["pigman"]/480, view)
                cache = {}
                for action in ("walk", "run", "chop"):
                    with self.subTest(key=key, view=view, action=action):
                        count, fps = draw.clips[action]
                        self.assertEqual(fps, 30)
                        audit = SupportAudit()
                        for i in range(count):
                            f = draw.frame(action, i)
                            entries = f.elements()
                            audit.add(draw.rig, f, entries, fps)
                            s = Snapshot(draw.rig, f, entries, cache)
                            sockets(s)
                            check(s)
                            faults = [e for e in s.events if e["kind"] in ("strut", "stiff_run")
                                      or e["severity"] == "error" and (
                                          e["kind"] in ("support", "floating") or
                                          e["part_a"].endswith(("_thigh", "_leg", "_foot")))]
                            self.assertFalse(faults)
                            if action == "chop" and 15 <= i <= 20:
                                self.assertIsNotNone(s.support)
                                self.assertIn("impact", f.markers)
                        if action != "chop" and view == "side":
                            report = audit.report()
                            self.assertEqual(report["pairs"], 10 if action == "run" else 24)
                            self.assertLess(report["max_px"], 1e-6)


if __name__ == "__main__":
    unittest.main()
