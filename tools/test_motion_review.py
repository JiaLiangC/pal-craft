"""Offline diagnostic sheet and review rubric checks using only synthetic art."""
from base64 import b64decode
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
import io
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from PIL import Image

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
import motion_sheet as sheet
import review_motion as review
from petanim.qa_geometry import Ink


class Drawing:
    def __init__(self, x):
        self.x = x
        self.rig = SimpleNamespace(key="pet_pigman_foreman", view="side", species="pigman")
        self.clips = {"hit": (1, 30), "idle": (1, 30), "chop": (1, 30)}

    def __call__(self, action, i):
        head = SimpleNamespace(image=Image.new("RGBA", (50, 54), "#1742ed"), layer="head")
        return [(head, (1, 0, 0, 1, self.x, 315))]


def audit(draw, actions, visit):
    x = draw.x
    masks = {"head": Ink(x-25, 288, Image.new("L", (50, 54), 255), 2700),
             "slot_tool": Ink(x-23, 290, Image.new("L", (20, 18), 255), 360)}
    event = dict(frame=0, severity="error", kind="overlap", loss=1,
                 part_a="slot_tool", part_b="head")
    visit(SimpleNamespace(i=0, action=actions[0], frame=SimpleNamespace(markers={}),
                          mats={"head": (1, 0, 0, 1, x, 315)}, masks=masks, events=[event],
                          com=(x, 330), support=(x-16, x+17)))
    masks.clear()
    return [dict(action=actions[0], count=1, fps=30, errors=1, score=1., events=[event])]


class MotionReview(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.board = dict(key="pet_pigman_foreman", view="side", action="chop",
                          frames=[0, 6, 8, 11, 13, 15, 18, 25], previous_errors=1)
        self.row = dict(key=self.board["key"], species="pigman", view="side", action="chop",
                        before=dict.fromkeys(review.AXES, 4), after=dict.fromkeys(review.AXES, 4),
                        observations=[dict(side="after", axis="grip", frame=15, part="grip",
                                           reason="Palm remains on the haft")])

    def test_fixed_exposures_and_priority(self):
        events = [dict(severity="warning", loss=7, frame=1), dict(severity="error", loss=1, frame=3)]
        self.assertEqual(sheet.keyframes("chop", 30), self.board["frames"])
        self.assertEqual(sheet.keyframes("chop", 30, events), [0, 3, 8, 11, 13, 15, 18, 25])
        held = sheet.keyframes("chop",30,[dict(severity="error",loss=6,frame=14)])
        self.assertTrue({6,8,11,13,14,15}<=set(held))
        self.assertEqual(sheet.keyframes("hit", 4), [0, 1, 2, 3])
        frames = sheet.keyframes("run", 30, events)
        self.assertIn(3, frames)
        self.assertEqual(frames, sorted(set(frames)))
        self.assertEqual((frames[0], frames[-1], len(frames)), (0, 29, 8))

    def test_context_audits_entire_view_once_but_exports_only_selection(self):
        def full(draw, actions, visit):
            self.assertIsNone(actions)
            rows = [audit(draw, [action], visit)[0] for action in draw.clips]
            rows[0].update(errors=4, score=7.25)
            return rows

        out = self.root/"context"
        args = ["motion_sheet.py", "pet_pigman_foreman", "--context", "--out", str(out),
                "--action", "idle,hit"]
        with patch.object(sys, "argv", args), redirect_stdout(io.StringIO()), \
             patch.object(sheet, "prepare", return_value=Drawing(90)) as prepare, \
             patch.object(sheet, "audit_view", side_effect=full) as run:
            sheet.main()
        prepare.assert_called_once()
        run.assert_called_once()
        index = json.loads((out/"boards/index.json").read_text())
        self.assertEqual([b["action"] for b in index], ["idle", "hit"])
        self.assertEqual((index[1]["errors"], index[1]["score"]), (4, 7.25))
        self.assertTrue(all(b["rules"] == sheet.rules() and b["context"] for b in index))
        self.assertFalse((out/"samples/pet_pigman_foreman--side--chop").exists())

    def test_ab_does_not_silently_drop_new_hard_frames(self):
        event = dict(frame=9, severity="error", kind="socket", loss=.6,
                     part_a="near_arm", part_b="near_wrist")
        previous = dict(event, frame=12)
        clip = dict(count=30, fps=30, errors=3, score=2., events=[event, previous, dict(event, frame=15)])
        sample = (clip, [], [(None, None)]*30)
        with patch.object(sheet, "paint", return_value=(0, 0, 100, 100)):
            b = sheet.capture(Drawing(100), "chop", self.root, self.board["frames"],
                              sample=sample, reference={"events": [previous]})
        self.assertEqual(b["frames"], self.board["frames"])
        self.assertEqual(b["new_unshown_hard"], [9])
        self.assertEqual(json.loads((self.root/"sample.json").read_text())["new_unshown_hard"], [9])

    def test_reference_requires_same_schema_rules_and_context(self):
        a, b = self.root/"a", self.root/"b"
        with patch.object(sheet, "audit_view", audit):
            sheet.write_board(Drawing(100), "hit", a)
        sample = a/"samples/pet_pigman_foreman--side--hit/sample.json"
        data = json.loads(sample.read_text())
        for change in (dict(schema=-1), dict(context=True), dict(rules="changed")):
            sample.write_text(json.dumps({**data, **change}))
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, "reference"):
                sheet.write_board(Drawing(100), "hit", b, before=a)

    def test_unsafe_report_paths_rejected_before_preparing_art(self):
        report = self.root/"ranked.json"
        args = ["motion_sheet.py", "--report", str(report), "--out", str(self.root/"out")]
        for change in (dict(key="pet_pigman_../../bad"), dict(view="../back"), dict(action="a/b")):
            report.write_text(json.dumps({"ranked": [{**self.board, **change}]}))
            with self.subTest(change=change), patch.object(sys, "argv", args), \
                 patch.object(sheet, "prepare") as prepare, redirect_stderr(io.StringIO()), \
                 self.assertRaises(SystemExit):
                sheet.main()
            prepare.assert_not_called()

    def test_schema_and_required_evidence(self):
        self.assertEqual(set(review.AXES), {"anatomy", "grip", "semantics", "balance"})
        self.assertEqual(review.evaluate([self.board], [self.row]), [])
        self.row["after"]["grip"] = 3
        self.assertEqual(review.validate(self.row, self.board), ["grip"])
        self.assertEqual(review.evaluate([self.board], [self.row])[0]["regressed"], ["grip"])
        self.row["after"]["balance"] = 3
        with self.assertRaisesRegex(ValueError, "regression"):
            review.validate(self.row, self.board)
        for field, value in (("side", "before"), ("frame", 9), ("part", " "), ("reason", "")):
            bad = deepcopy(self.row)
            bad["after"]["balance"] = 4
            bad["observations"][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                review.validate(bad, self.board)
        for score in (0, 6, 3.5, True):
            bad = deepcopy(self.row)
            bad["before"]["grip"] = score
            with self.assertRaisesRegex(ValueError, "integer"):
                review.validate(bad, self.board)

    def test_board_identity_and_completeness(self):
        for rows in ([], [self.row, self.row], [dict(self.row, view="front")],
                     [dict(self.row, species="rabbit")], [dict(self.row, extra=True)]):
            with self.assertRaises(ValueError):
                review.evaluate([self.board], rows)
        self.row["before"]["grip"] = self.row["after"]["grip"] = 2
        self.assertEqual(review.evaluate([self.board], [self.row])[0]["low"], 2)

    def test_mismatched_comparisons_rejected_before_rendering(self):
        base = dict(self.board, count=30, fps=30)
        for change in (dict(key="pet_pigman_base"), dict(view="back"), dict(action="attack"),
                       dict(fps=24), dict(count=29), dict(frames=list(reversed(base["frames"])))):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, "matching"):
                sheet.compose_board([(self.root, base), (self.root, {**base, **change})],
                                    self.root/"invalid.webp", False)

    def test_shared_scale_clean_heat_and_thumbnail(self):
        a, b = self.root/"a", self.root/"b"
        with patch.object(sheet, "audit_view", audit):
            sheet.write_board(Drawing(100), "hit", a)
            result = sheet.write_board(Drawing(160), "hit", b, before=a)
            with self.assertRaisesRegex(ValueError, "overwrite"):
                sheet.write_board(Drawing(160), "hit", a, before=a)
        self.assertEqual(result["frames"], [0])
        self.assertEqual(result["previous_errors"], 1)
        for layer in ("clean", "heat", "thumb"):
            self.assertTrue((b/"boards"/result[layer]).is_file())
        with Image.open(b/"boards"/result["clean"]) as clean, \
             Image.open(b/"boards"/result["heat"]) as heat, \
             Image.open(b/"boards"/result["thumb"]) as thumb:
            self.assertEqual(clean.size, heat.size)
            self.assertLessEqual(thumb.width, 760)
            self.assertLessEqual(thumb.height, 380)
            self.assertLess(thumb.width, heat.width)
            self.assertNotEqual(clean.tobytes(), heat.tobytes())
            # The blue sprite has identical local crops. Independent zooming
            # would wrongly centre both and hide the 60-pixel world offset.
            pane = clean.width//2
            xs = [[], []]
            for y in range(90, 300):
                for x in range(clean.width):
                    r, g, blue = clean.getpixel((x, y))
                    if blue > 160 and r < 90:
                        xs[x//pane].append(x % pane)
            self.assertGreater(min(xs[1])-min(xs[0]), 70)
            self.assertAlmostEqual(max(xs[0])-min(xs[0]), max(xs[1])-min(xs[1]), delta=3)
            for image, expected in ((clean, False), (heat, True), (thumb, True)):
                self.assertEqual(any(r > 165 and g < 70 and blue < 95
                                     for r, g, blue in image.getdata()), expected)

    def test_local_vision_batch_only(self):
        self.board.update(clean="clean.webp", heat="heat.webp")
        for name in ("clean", "heat"):
            Image.new("RGB", (16, 12), "red" if name == "heat" else "blue").save(
                self.root/self.board[name])
        (self.root/"index.json").write_text(json.dumps([self.board]), encoding="utf8")
        output = self.root/"batch.jsonl"
        args = ["review_motion.py", str(self.root), "--batch", str(output), "--model", "test-only"]
        with patch.object(sys, "argv", args), patch("socket.socket", side_effect=AssertionError("network")):
            self.assertEqual(review.main(), 0)
        request, = map(json.loads, output.read_text(encoding="utf8").splitlines())
        body = request["body"]
        self.assertEqual(body["model"], "test-only")
        self.assertEqual(body["response_format"]["json_schema"]["schema"], review.SCHEMA)
        prompt, *images = body["messages"][0]["content"]
        self.assertIn(self.board["key"], prompt["text"])
        self.assertEqual(len(images), 2)
        for name, image in zip(("clean", "heat"), images):
            marker, data = image["image_url"]["url"].split(",", 1)
            self.assertEqual(marker, "data:image/webp;base64")
            self.assertEqual(b64decode(data), (self.root/self.board[name]).read_bytes())
        with self.assertRaises(ValueError):
            review.request(self.root, dict(self.board, clean="../other.webp"), "test-only")


if __name__ == "__main__":
    unittest.main()
