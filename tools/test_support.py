"""Numeric checks for foot contact measurement; never render a frame."""

from math import atan2, degrees
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image
from build_pets import PET_ASSETS, WIDTH
from petanim.catalog import FAMILY, speed
from petanim.compiler import PROPS, _hull, sampler
from petanim.core import Frame, Rig, joint
from petanim.support import SupportAudit
from pose_preview import image


class Slip(unittest.TestCase):
    def setUp(self):
        tile = Image.new("RGBA", (12, 12), "white")
        self.rig = Rig("pigman", "test", "test", tile, {}, .5)
        for part in ("near_foot", "far_foot"):
            self.rig.part(part, tile, (5, 4))

    def measure(self, slip=0, speed=10, fps=60):
        audit = SupportAudit()
        for i in range(8):
            frame = Frame(self.rig, "walk", i, 8)
            for name, lag in (("near_foot", 0), ("far_foot", 2)):
                # Flat support for three exposures, then a large swing. The
                # ankle turns about the sole; the centre is not a contact point.
                phase = (i + lag) % 4
                x = phase*speed if phase < 3 else 400
                if i == 0 and lag:
                    x += slip
                frame.place(name, joint((5, 18), x, 0, 13*i, 1, 1))
            audit.add(self.rig, frame, frame.elements(), fps)
        return audit.report()

    def test_correct_camera_velocity_and_fixed_sole(self):
        report = self.measure()
        self.assertEqual(report["expected_px"], 10)
        self.assertEqual(report["pairs"], 8)
        self.assertEqual(report["ground_frames"], 8)
        self.assertEqual(report["contacts"]["near_foot"], [0, 1, 2, 4, 5, 6])
        self.assertAlmostEqual(report["total_px"], 0)
        self.assertAlmostEqual(self.measure(speed=20, fps=30)["total_px"], 0)

    def test_unfiltered_seam_slip_and_units(self):
        result = self.measure(slip=-37)
        self.assertEqual((result["foot"], result["start"], result["end"]), ("far_foot", 7, 0))
        self.assertAlmostEqual(result["total_px"], 37)
        self.assertAlmostEqual(result["max_px"], 37)
        self.assertAlmostEqual(result["max_world"], 37*.5/150)
        self.assertAlmostEqual(result["mean_px"], 37/8)
        # A completely stationary foot in camera space slips by one full step.
        self.assertAlmostEqual(self.measure(speed=0)["total_px"], 80)

    def test_non_locomotion_and_other_views(self):
        for view, action in (("side", "idle"), ("front", "walk"), ("back", "run")):
            self.rig.view = view
            audit = SupportAudit()
            audit.add(self.rig, Frame(self.rig, action, 0, 1), [], 30)
            self.assertIsNone(audit.report())

    def test_isolated_contacts_have_no_measurable_pair(self):
        # A deliberately undersampled hop still has contacts, but no slip estimate.
        self.rig.species = "bunnyman"
        audit = SupportAudit()
        for i in range(4):
            frame = Frame(self.rig, "run", i, 4)
            audit.add(self.rig, frame, frame.elements(), 30)
        result = audit.report()
        self.assertEqual((result["ground_frames"], result["pairs"]), (2, 0))
        for field in ("max_px", "total_px", "foot", "start", "end", "max_world"):
            self.assertIsNone(result[field])

    def test_missing_data_is_not_flight(self):
        frame = Frame(self.rig, "walk", 0, 8)
        with self.assertRaisesRegex(ValueError, "missing support"):
            SupportAudit().add(self.rig, frame, [], 30)
        audit = SupportAudit()
        audit.add(self.rig, frame, frame.elements(), 30)
        with self.assertRaisesRegex(ValueError, "Missing exposure"):
            audit.report()
        with self.assertRaisesRegex(ValueError, "Duplicate exposure"):
            audit.add(self.rig, frame, frame.elements(), 30)


class AuthoredClips(unittest.TestCase):
    def test_mole_diagonal_run(self):
        self.assertEqual(speed("mole", "run"), 6)
        for key in ("pet_mole", "pet_mole_shiny", "pet_evo_mole_vein_seeker"):
            with self.subTest(key=key):
                draw = sampler("mole", key, "test", image(key), {}, WIDTH["mole"]/480, "side")
                self.assertEqual(draw.clips["run"], (18, 30))
                hulls = {p.name: _hull(p.image) for p in draw.rig.parts.values()}
                contacts = {name: [] for name in ("fore", "far", "rear", "back_foot")}
                audit = SupportAudit()
                angles = []
                for i in range(18):
                    frame = draw.frame("run", i)
                    parts = frame.elements()
                    audit.add(draw.rig, frame, parts, 30)
                    turns, bottoms = {}, {}
                    for part, (a, b, c, d, _, y) in parts:
                        turns[part.name] = degrees(atan2(b-c, a+d))
                        bottoms[part.name] = max(b*u + d*v + y for u, v in hulls[part.name])
                    angles.append(turns)
                    # Test the ink, independently of the gait schedule in the auditor.
                    if i % 3 == 2:
                        self.assertLess(max(bottoms.values()), 376)
                    else:
                        self.assertLessEqual(max(bottoms.values()), 380)
                        pair = ("fore", "back_foot") if i % 6 < 2 else ("far", "rear")
                        for name in pair:
                            self.assertGreater(bottoms[name], 377)
                            contacts[name].append(i)
                result = audit.report()
                self.assertEqual(result["contacts"], contacts)
                self.assertEqual((result["ground_frames"], result["airborne_frames"]), (12, 6))
                self.assertEqual(result["pairs"], 12)
                self.assertLess(result["max_px"], 1e-6)
                for first, last in zip(angles, angles[1:] + angles[:1]):
                    for name in first.keys() & last.keys():
                        self.assertLess(abs((last[name]-first[name]+180) % 360 - 180), 27, name)

    def test_all_base_species(self):
        props = {k: image("prop_" + k) for k in PROPS}
        reports = {}
        for kind, key in PET_ASSETS.items():
            draw = sampler(kind, key, "test", image(key), props, WIDTH[kind]/480, "side")
            for action in ("walk", "run"):
                with self.subTest(species=kind, action=action):
                    audit = SupportAudit()
                    count, fps = draw.clips[action]
                    for i in range(count):
                        frame = draw.frame(action, i)
                        audit.add(draw.rig, frame, frame.elements(), fps)
                    result = reports[kind, action] = audit.report()
                    if kind in ("bee", "butterfly", "moonmoth", "cave_bat", "lavae") or (
                            action == "run" and kind in ("penguin", "crow")):
                        self.assertIsNone(result)
                        continue
                    self.assertEqual(result["airborne_frames"] + result["ground_frames"], count)
                    self.assertGreater(result["pairs"], 0)
                    self.assertLess(result["max_px"], 1e-6)
        self.assertEqual(set(PET_ASSETS), set(FAMILY))
        self.assertEqual(reports["crow", "walk"]["ground_frames"], 6)
        self.assertEqual(reports["rabbit", "run"]["airborne_frames"], 12)
        self.assertEqual(reports["spider_warrior", "run"]["pairs"], 48)
        self.assertEqual(len(reports["shadow_monkey", "run"]["contacts"]), 4)


if __name__ == "__main__":
    unittest.main()
