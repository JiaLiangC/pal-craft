"""Support geometry: actual sole ink, contact clocks and planted leg poses."""

import json
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image, ImageDraw

from petanim.catalog import FAMILY, timing
from petanim.qa_geometry import Ink, Snapshot
from petanim.qa_support import check
from pose_preview import prepare


def pad(x, bottom=380):
    # The shank is wide but only the central ten pixels reach the floor.
    mask = Image.new("L", (50, 28))
    pen = ImageDraw.Draw(mask)
    pen.rectangle((0, 0, 49, 18), fill=255)
    pen.rectangle((20, 18, 29, 27), fill=255)
    return Ink(x-25, bottom-28, mask, mask.histogram()[255])


def sample(kind, action, parts, *, frame=0, view="side", pivots=None):
    s = Snapshot.__new__(Snapshot)
    s.family, s.i, s.action = FAMILY[kind], frame, action
    s.rig = SimpleNamespace(species=kind, view=view, key="fixture", scale=.8)
    s.frame = SimpleNamespace(count=timing(kind)[action][0])
    s.com, s.events = (200, 240), []
    s.masks, s.mats = parts, dict.fromkeys(pivots or ())
    s.pivot = (pivots or {}).__getitem__
    return s


class Support(unittest.TestCase):
    def test_contact_is_sole_not_bounding_box_or_swinging_hand(self):
        s = sample("shadow_monkey", "idle", {"near_foot": pad(180), "far_foot": pad(220),
                                              "far_fingers": pad(330)})
        check(s)
        self.assertEqual(s.support, (175, 225))
        self.assertFalse(s.events)
        s.com = (318, 240)
        check(s)
        self.assertEqual(s.events[0]["kind"], "support")
        self.assertEqual(s.events[0]["severity"], "error")
        self.assertEqual(s.events[0]["value"], 93)
        json.dumps(s.events, allow_nan=False)

    def test_non_foot_motion_is_not_stance(self):
        for kind, action in (("bee", "idle"), ("crow", "run"), ("penguin", "run"),
                             ("lavae", "walk"), ("butterfly", "run"), ("mole", "death")):
            with self.subTest(kind=kind):
                s = sample(kind, action, {"foot_0": pad(155, 317), "fore": pad(210, 265)})
                check(s)
                self.assertIsNone(s.support)
                self.assertFalse(s.events)

    def test_real_jump_vs_missing_ground(self):
        for i in (2, 0):
            s = sample("mole", "run", {"fore": pad(198, 328), "back_foot": pad(240, 326),
                                       "far": pad(190)}, frame=i)
            check(s)
            self.assertIsNone(s.support)
            self.assertEqual([e["kind"] for e in s.events], [] if i else ["floating"])

    def test_camera_depth_keeps_far_hoof(self):
        s = sample("lightninggoat", "work", {"leg_0_hoof": pad(231), "leg_1_hoof": pad(137, 321),
                                            "leg_2_hoof": pad(277, 368), "leg_3_hoof": pad(211, 343)},
                   frame=16, view="back")
        check(s)
        self.assertEqual(s.support, (206, 282))
        self.assertFalse(s.events)

    def test_diagnose_loaded_strut_and_flexed_alternative(self):
        joints = {"near_thigh": (208, 262), "near_leg": (230, 313), "near_foot": (252, 364)}
        s = sample("pigman", "chop", {"near_foot": pad(252), "far_foot": pad(160)},
                   frame=16, pivots=joints)
        check(s)
        self.assertEqual([(e["kind"], e["part_a"], e["frame"]) for e in s.events],
                         [("strut", "near_leg", 16)])
        joints["near_leg"] = (198, 315)
        s.events.clear()
        check(s)
        self.assertFalse(s.events)

    def test_locked_running_leg_not_bent_stride(self):
        joints = {"near_thigh": (200, 188), "near_leg": (202, 275), "near_foot": (204, 364)}
        s = sample("pigman", "run", {"near_foot": pad(204)}, frame=2, pivots=joints)
        check(s)
        self.assertEqual([(e["kind"], e["severity"]) for e in s.events], [("stiff_run", "error")])
        joints["near_leg"] = (165, 280)
        s.events.clear()
        check(s)
        self.assertFalse(s.events)

    def test_authored_contact_schedules(self):
        for kind, view, action, expected in (("mole", "side", "run", 12),
                                             ("crow", "side", "walk", 6),
                                             ("hound", "front", "run", 12),
                                             ("hound", "back", "run", 12),
                                             ("lightninggoat", "back", "walk", 24)):
            with self.subTest(kind=kind, view=view):
                draw = prepare(kind, view)
                count, _ = draw.clips[action]
                cache, contacts = {}, 0
                for i in range(count):
                    s = Snapshot(draw.rig, draw.frame(action, i), draw(action, i), cache)
                    check(s)
                    contacts += s.support is not None
                    self.assertFalse([e for e in s.events if e["severity"] == "error"])
                self.assertEqual(contacts, expected)


if __name__ == "__main__":
    unittest.main()
