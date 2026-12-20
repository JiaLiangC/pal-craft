"""Numerical contract for the unskinned motion. Run with python3 -S."""
from copy import deepcopy
from hashlib import sha256
import json
from math import dist
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from petanim import woodcut


class WoodcutScript(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = woodcut.SCRIPT_PATH.read_text(encoding="utf-8")
        cls.original = json.loads(cls.source)

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "take.json"

    def load(self, value):
        text = value if isinstance(value, str) else json.dumps(value)
        self.path.write_text(text, encoding="utf-8")
        return woodcut.load_script(self.path)

    def reject(self, value, *paths):
        with self.assertRaises(ValueError) as raised:
            self.load(value)
        message = str(raised.exception)
        self.assertIn(str(self.path), message)
        for path in paths:
            self.assertIn(path, message)

    def test_original_poses(self):
        # Fingerprints of the original Python controls before extraction. Only
        # round libm noise; cover every joint plus the scalar skinning channels.
        def rounded(value):
            if isinstance(value, tuple):
                return [round(v, 8) for v in value]
            return round(value, 8)

        def fingerprint(times, solve=woodcut.solve):
            rows = [{k: rounded(v) for k, v in solve(t).items()} for t in times]
            return sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()

        # Replay the pre-search author controls as a separate calibration take.
        # Only the five approved keys may differ from the original extraction.
        data = deepcopy(self.original)
        keys = data["tracks"]
        keys["pelvis"]["keys"][3][1] = 222
        keys["chest"]["keys"][3][1] = 11
        keys["handle"]["keys"][6][1:3] = [152,84]
        keys["handle"]["keys"][8][1] = 192
        keys["handle"]["keys"][10][1] = 106
        original = woodcut.Stroke(data)
        self.assertEqual(fingerprint(range(30), original.solve),
                         "7979215de9598e4b581fa41aa97b950d2a27efa9a1a04513ac443bfbdaff24cf")
        self.assertEqual(fingerprint((i / 8 for i in range(-15, 256)), original.solve),
                         "0b8ab337f99436826c22325a83f122c1d8a146c6f6989724165532f501f7ca8b")
        self.assertEqual(fingerprint(range(30)),
                         "70836ec59b2f399fff30e325cbe64dfb6de2a5504c25c2c54798cb41b809f57a")
        self.assertEqual(fingerprint(i / 8 for i in range(-15, 256)),
                         "6d57168f6f2aca38ddab247afabfa4c91fc841f674fdf644d87be2d3aee8a044")
        self.assertEqual(woodcut.solve(0), woodcut.solve(30))
        self.assertEqual(woodcut.CONTACT, 15)

    def test_independent_editable_take(self):
        data = deepcopy(self.original)
        data["tracks"]["handle"]["keys"][0][1] += 2
        data["tracks"]["handle"]["keys"][0][6] = .35
        data["model"]["feet"]["near"][0] += 3
        data["model"]["arm_lengths"][1] += 1
        data["contact"]["point"][0] -= 1
        before = woodcut.solve(0)
        take = self.load(data)
        self.assertEqual(take.version, 1)
        pose = take.solve(0)
        self.assertEqual(pose["grip"][0], before["grip"][0] + 2)
        self.assertEqual(pose["shaft"][2], .35)
        self.assertEqual(pose["near_foot"][0], woodcut.FEET["near"][0] + 3)
        self.assertAlmostEqual(dist(pose["near_elbow"], pose["near_hand"]), 82)
        for frame in (15, 15.25, 16.5, 19, 20):
            self.assertLess(dist(take.solve(frame)["blade"], data["contact"]["point"]), 1e-8)
        self.assertEqual(woodcut.solve(0), before)
        self.assertEqual(woodcut.load_script().blocking(0)["near_foot"], before["near_foot"])

    def test_document_errors(self):
        self.reject('{"version":', "line 1", "column")
        self.reject('{"model":{"axe":{"edge_offset":71,"edge_offset":72}}}',
                    "$.model.axe.edge_offset", "duplicate")
        self.reject([], "$", "object")
        for key, value in (("version", True), ("version", 2), ("description", "  ")):
            with self.subTest(key=key, value=value):
                self.reject(dict(self.original, **{key: value}), "$." + key)
        data = deepcopy(self.original)
        del data["tracks"]["near_elbow"]
        self.reject(data, "$.tracks.near_elbow")
        data = deepcopy(self.original)
        data["model"]["axe"]["length"] = 52
        self.reject(data, "$.model.axe.length")

    def test_channels_and_clock(self):
        for name in self.original["tracks"]:
            with self.subTest(name=name):
                data = deepcopy(self.original)
                keys = data["tracks"][name]["keys"]
                keys[1].pop()
                self.reject(data, f"$.tracks.{name}.keys[1]", "columns")
        for row, frame in ((0, 1), (1, 0), (2, .25), (-1, 30), (3, True)):
            with self.subTest(row=row, frame=frame):
                data = deepcopy(self.original)
                keys = data["tracks"]["pelvis"]["keys"]
                keys[row][0] = frame
                self.reject(data, f"$.tracks.pelvis.keys[{row % len(keys)}][0]", "frame")
        data = deepcopy(self.original)
        data["tracks"]["chest"]["channels"].reverse()
        self.reject(data, "$.tracks.chest.channels")
        for key, value in (("frame", 14), ("frame", 15.0), ("hold_until", 14), ("hold_until", 30)):
            data = deepcopy(self.original)
            data["contact"][key] = value
            self.reject(data, "$.contact." + key)

    def test_numeric_limits_and_anchors(self):
        for value in (None, True, "0.2", 1, -1, float("inf"), float("nan")):
            with self.subTest(value=value):
                data = deepcopy(self.original)
                data["tracks"]["handle"]["keys"][8][6] = value
                self.reject(data, "$.tracks.handle.keys[8][6]", "shaft_depth")
        data = deepcopy(self.original)
        data["model"]["feet"]["far"][1] -= 1
        self.reject(data, "$.model.feet", "ground plane")
        data = deepcopy(self.original)
        data["contact"]["point"] = [-100, 240, 50]
        self.reject(data, "$.contact.point", "$.tracks.handle.keys[12]", "correction")
        data = deepcopy(self.original)
        data["tracks"]["handle"]["keys"][7][5] = 127
        self.reject(data, "$.tracks.handle.keys[7][5]", "hand_spacing")
        data = deepcopy(self.original)
        data["model"]["leg_lengths"] = [60]
        self.reject(data, "$.model.leg_lengths", "coordinates")

    def test_reach_including_subframes_and_bad_poles(self):
        # All authored knots fit two 74-unit arm bones. The actual reach peaks
        # between frames 7 and 8.
        data = deepcopy(self.original)
        data["model"]["arm_lengths"] = [74, 74]
        self.reject(data, "$.model.arm_lengths", "near arm at frame 7.", "$.tracks.handle")
        data = deepcopy(self.original)
        data["model"]["leg_lengths"] = [35, 35]
        self.reject(data, "$.model.leg_lengths", "$.model.feet.", "leg at frame")
        data = deepcopy(self.original)
        data["tracks"]["near_elbow"]["keys"][0][1:] = woodcut.solve(0)["near_hand"]
        self.reject(data, "$.tracks.near_elbow.keys[0]", "degenerate pole")


if __name__ == "__main__":
    unittest.main()
