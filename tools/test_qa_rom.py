"""Anatomical limit checks on small synthetic rigs; no game assets required."""
import json
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from PIL import Image
from petanim.catalog import FAMILY
from petanim.core import Frame, Rig
from petanim.qa_geometry import Snapshot
from petanim.qa_rom import LIMITS, check


def rig_for(species="pigman", view="side"):
    swatch = Image.new("RGBA", (12, 12), "white")
    rig = Rig(species, "test", "test", swatch, {}, 1, view)
    rig.part("body", swatch, (40, 20), x=34, y=14)
    return rig


def part(rig, name, point, parent="body"):
    x, y = point
    rig.part(name, rig.image, point, parent, x=x-6, y=y-6)


def findings(rig, action="idle", *, tilt=0, mirror=False, pose=None):
    f = Frame(rig, action, 0, 12)
    f.set("body", angle=tilt, sx=-1 if mirror else 1)
    if pose:
        pose(f)
    sample = Snapshot(rig, f, f.elements(), cache={})
    check(sample)
    json.dumps(sample.events, allow_nan=False)
    return sample.events


class JointLimits(unittest.TestCase):
    def test_all_families_have_working_limits(self):
        self.assertEqual(set(LIMITS), set(FAMILY.values()))
        for species, bone in (("pigman","head"), ("beefalo","head"), ("hound","head"),
                              ("bee","abdomen"), ("rocky","face"), ("tallbird","head"),
                              ("rabbit","head"), ("grassgekko","head")):
            with self.subTest(species=species):
                rig = rig_for(species)
                part(rig, bone, (33, 11))
                self.assertEqual(findings(rig, tilt=161), [])
                event, = findings(rig, tilt=161, pose=lambda f: f.set(bone, angle=115))
                self.assertEqual(event["part_b"], bone)
                self.assertEqual(event["severity"], "error")
                self.assertAlmostEqual(event["value"], 115)
                self.assertGreater(event["loss"], 0)

    def test_knee_uses_physical_endpoints_not_art_rotation(self):
        rig = rig_for()
        part(rig, "near_thigh", (40, 20))
        part(rig, "near_leg", (30, 40))
        part(rig, "near_foot", (40, 60))
        for tilt in (0, 90, 179, -179):
            for flip in (False, True):
                self.assertEqual(findings(rig, tilt=tilt, mirror=flip), [])
                event, = findings(rig, tilt=tilt, mirror=flip, pose=lambda f: f.set("near_leg", dx=20))
                self.assertEqual(event["kind"], "rom_knee")
                self.assertEqual(event["severity"], "error")
                self.assertAlmostEqual(event["value"], -53.13, places=2)
                self.assertEqual(len(event["evidence"]["points"]), 3)

    def test_elbow_sign_is_not_observable_in_front_and_back(self):
        for view in ("side", "front", "back"):
            rig = rig_for(view=view)
            for name, p in (("near_arm",(40,20)), ("near_wrist",(40,40)), ("near_hand",(60,40))):
                part(rig, name, p)
            events = findings(rig)
            if view == "side":
                self.assertEqual(events[0]["kind"], "rom_elbow")
                self.assertEqual(events[0]["value"], -90)
            else:
                self.assertEqual(events, [])

    def test_anatomical_hinge_sign_depends_on_family(self):
        for species, chain, sign in (("tallbird", ("thigh","shin","foot"), 1),
                                     ("hound", ("fore_l_arm","fore_l_shin","fore_l_paw"), 1),
                                     ("hound", ("hind_l_arm","hind_l_shin","hind_l_paw"), -1),
                                     ("beefalo", ("leg_0_upper","leg_0_shin","leg_0_hoof"), 1),
                                     ("beefalo", ("leg_1_upper","leg_1_shin","leg_1_hoof"), -1),
                                     ("grassgekko", ("thigh0","shin0","paw0"), -1)):
            with self.subTest(chain=chain):
                rig = rig_for(species)
                for name, p in zip(chain, ((40,20),(40+10*sign,40),(40,60))):
                    part(rig, name, p)
                self.assertEqual(findings(rig), [])
                event, = findings(rig, pose=lambda f: f.set(chain[1], dx=-20*sign))
                self.assertEqual(event["kind"], "rom_knee")
                self.assertEqual(event["severity"], "error")

    def test_overrides_warning_and_pose_context(self):
        rig = rig_for()
        part(rig, "head", (40, 8))
        rig.rom = {"neck": (-20, 20), "head": (-33, 44)}
        def turn(n):
            return lambda f: f.set("head", angle=n)
        self.assertEqual(findings(rig, pose=turn(44)), [])
        event, = findings(rig, pose=turn(48))
        self.assertEqual(event["limit"], [-33, 44])
        self.assertEqual(event["severity"], "warning")
        for action in ("death","sleep_pre","sleep_loop","sleep_pst","knockdown"):
            self.assertEqual(findings(rig, action, tilt=110), [])
            event, = findings(rig, action, tilt=110, pose=turn(-70))
            self.assertEqual(event["severity"], "warning")
        rig.rom = {"neck": (60, 20)}
        with self.assertRaises(ValueError):
            findings(rig)

    def test_steep_leg_and_hidden_or_collapsed_segments(self):
        rig = rig_for()
        for n,p in (("near_thigh",(40,20)), ("near_leg",(40,40)), ("near_foot",(40,60))):
            part(rig, n, p)
        def trailing(f):
            f.set("near_leg", dx=50, dy=-18)
            f.set("near_foot", dx=100, dy=-36)
        event, = findings(rig, pose=trailing)
        self.assertEqual(event["kind"], "rom_hip")
        self.assertEqual(event["severity"], "error")
        self.assertEqual(findings(rig, pose=lambda f: f.hide("near_leg")), [])
        self.assertEqual(findings(rig, pose=lambda f: f.set("near_leg", dy=-20)), [])

    def test_wraparound_has_continuous_loss(self):
        rig = rig_for()
        part(rig, "near_arm", (40, 20))
        part(rig, "near_wrist", (40, 40))
        part(rig, "near_hand", (40, 22))
        pos, = findings(rig, pose=lambda f: f.set("near_hand", dx=-.0001))
        neg, = findings(rig, pose=lambda f: f.set("near_hand", dx=.0001))
        self.assertAlmostEqual(pos["loss"], neg["loss"], places=4)
        self.assertLess(neg["loss"], .15)

    def test_buried_head_without_rotation_and_parent_scale(self):
        rig = rig_for()
        part(rig, "head", (20, 20))
        def bury(f):
            f.set("body", angle=125, sx=-.7, sy=1.7)
            f.set("head", dx=20)
        event, = findings(rig, pose=bury)
        self.assertEqual(event["kind"], "rom_neck_fold")
        self.assertEqual(event["severity"], "error")
        self.assertEqual(event["value"], 0)
        event, = findings(rig, action="death", pose=bury)
        self.assertEqual(event["severity"], "warning")


if __name__ == "__main__":
    unittest.main()
