"""Geometry-only regression fixtures for the semantic audit."""

import json
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
import weakref

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image

from petanim.core import compose, joint
from petanim.qa_geometry import Snapshot
from petanim.qa_semantic import Semantics


_SHAPE = {
    "body": ((84, 112), (120, 192)),
    "head": ((94, 90), (120, 102)),
    "near_arm": ((25, 81), (174, 190)),
    "near_leg": ((24, 112), (147, 300)),
    "far_leg": ((24, 112), (93, 300)),
    "ear": ((23, 42), (153, 51)),
    "slot_tool": ((22, 106), (198, 197)),
}


class Fixture:
    def __init__(self, species="pigman", names=tuple(_SHAPE)):
        parts = {}
        for name in names:
            size, centre = _SHAPE[name]
            parts[name] = SimpleNamespace(name=name, layer=name, center=centre, pivot=centre,
                                          image=Image.new("RGBA", size, (0, 0, 0, 255)))
        self.rig = SimpleNamespace(species=species, key="pet_"+species, view="side", parts=parts)
        self.audit = Semantics(self.rig)
        self.frames, self.cache = [], {}

    def add(self, action, index=0, count=1, *, angle=0, dx=0, dy=0, sy=1, changes=None):
        global_pose = joint((120, 192), dx, dy, angle, 1, sy)
        layers = []
        for name, part in self.rig.parts.items():
            x, y = part.center
            matrix = (1, 0, 0, 1, x, y)
            if changes and name in changes:
                matrix = compose(joint((x, y), *changes[name], 1, 1), matrix)
            layers.append((part, compose(global_pose, matrix)))
        frame = SimpleNamespace(action=action, frame=index, count=count)
        snap = Snapshot(self.rig, frame, layers, self.cache)
        self.audit.add(snap)
        self.frames.append(snap)
        ink = weakref.ref(snap.masks["body"].mask)
        snap.masks.clear()
        snap.frame = None
        return ink

    def finish(self):
        self.audit.finish()
        events = [event for frame in self.frames for event in frame.events]
        json.dumps(events, allow_nan=False)
        return events


class PoseEnvelope(unittest.TestCase):
    def test_rigid_roll_is_bad_even_when_flat_with_an_ear_twitch(self):
        rig = Fixture()
        rig.add("idle")
        rig.add("death", 0, 2)
        ink = rig.add("death", 1, 2, angle=90, dy=105, changes={"ear": (4, 4, 70)})
        self.assertIsNone(ink())
        events = rig.finish()
        error = next(e for e in events if e["kind"] == "semantic_rigid_fall")
        self.assertEqual((error["action"], error["frame"], error["severity"]), ("death", 1, "error"))
        self.assertAlmostEqual(error["evidence"]["body_turn_deg"], 90)
        self.assertAlmostEqual(error["evidence"]["joint_turn_deg"], 0)
        self.assertLess(error["evidence"]["height_ratio"], .6)
        self.assertGreater(error["loss"], 0)

    def test_knockdown_only_uses_its_own_first_pose(self):
        rig = Fixture()
        rig.add("knockdown", 0, 2)
        rig.add("knockdown", 1, 2, angle=-90)
        self.assertIn("semantic_rigid_fall", {e["kind"] for e in rig.finish()})

    def test_moving_arm_and_bowed_head_do_not_excuse_standing_sleep(self):
        rig = Fixture()
        rig.add("sleep_loop", changes={"near_arm": (0, -20, -70), "head": (-12, 22, -39)})
        rig.add("idle")
        events = rig.finish()
        self.assertIn("semantic_standing_sleep", {e["kind"] for e in events})
        self.assertTrue(all(e["action"] == "sleep_loop" for e in events))

    def test_root_squash_does_not_count_as_joint_folding(self):
        rig = Fixture()
        rig.add("idle")
        rig.add("sleep", sy=.48)
        self.assertIn("semantic_missing_fold", {e["kind"] for e in rig.finish()})

    def test_sleep_loop_can_drift_back_to_standing(self):
        rig = Fixture()
        rig.add("idle")
        rig.add("sleep_loop", 0, 2, sy=.65, changes={"near_leg": (10, -35, 52)})
        rig.add("sleep_loop", 1, 2)
        events = rig.finish()
        self.assertTrue(any(e["kind"] == "semantic_standing_sleep" and e["frame"] == 1
                            for e in events))

    def test_real_leg_fold_can_pass_with_flat_silhouette(self):
        rig = Fixture()
        rig.add("idle")
        rig.add("death", 0, 2)
        rig.add("death", 1, 2, angle=90, dy=121,
                changes={"near_leg": (-14, -49, 61), "far_leg": (9, -47, 34)})
        self.assertEqual(rig.finish(), [])

    def test_flyer_landing_and_soft_body_compression_are_not_upright(self):
        for species, rest in (("bee", {"dy": 72}), ("lavae", {"sy": .62})):
            rig = Fixture(species, ("body", "head"))
            rig.add("idle")
            rig.add("sleep_loop", **rest)
            self.assertEqual(rig.finish(), [])


class Silhouettes(unittest.TestCase):
    def test_rigid_translation_and_moving_slot_do_not_change_character_ink(self):
        rig = Fixture()
        for i in range(16):
            rig.add("run", i, 16, dx=i*20-180, dy=i*2, changes={"slot_tool": (i*5, 0, i*7)})
        event, = rig.finish()
        self.assertEqual((event["kind"], event["action"], event["value"]),
                         ("silhouette_static", "run", 0))

    def test_matching_animation_across_clocks_is_flagged_once(self):
        rig = Fixture()
        for name, count in (("walk", 16), ("run", 24)):
            for i in range(count):
                step = (i*8//count) % 4
                rig.add(name, i, count, changes={"near_arm": (step*17, 0, 14*step)})
        event, = rig.finish()
        self.assertEqual(event["kind"], "silhouette_duplicate")
        self.assertEqual({event["action"], event["evidence"]["other_action"]}, {"walk", "run"})
        self.assertEqual(event["severity"], "warning")

    def test_distinct_motion_and_frozen_hold(self):
        rig = Fixture()
        for i in range(16):
            rig.add("walk", i, 16, changes={"near_arm": (i*5, 0, 7*i)})
            rig.add("attack", i, 16, changes={"head": (-i*7, i*6, -12)})
            rig.add("frozen", i, 16)
        self.assertEqual(rig.finish(), [])


if __name__ == "__main__":
    unittest.main()
