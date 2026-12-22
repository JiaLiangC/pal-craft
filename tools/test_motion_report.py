"""Numeric contracts and CLI coverage over published animation banks."""
import csv
from io import StringIO
import json
from math import cos, radians, sin
from pathlib import Path
from shutil import copyfile
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import motion_report as report
from petanim import metrics


def sample(angle=None, variant=0):
    return metrics.Sample({} if angle is None else {"arm": (angle, True)}, {"arm": variant})


class Rotations(unittest.TestCase):
    def test_polar_factor_not_first_column(self):
        # R(32) multiplied by a symmetric positive definite stretch.
        c, s = cos(radians(32)), sin(radians(32))
        a, b, x, y = 2*c-.5*s, 2*s+.5*c, .5*c-s, .5*s+c
        for sign in (-1, 1):
            angle, det = metrics.polar((a, b, sign*x, sign*y, 0, 0))
            self.assertAlmostEqual(angle, 32)
            self.assertAlmostEqual(det, 1.75*sign)
        with self.assertRaises(ValueError):
            metrics.polar((0, 0, 0, 0, 0, 0))

    def test_shortest_arc_and_exact_clock(self):
        pair = [sample(179), sample(-179)]
        peak = metrics.rotation_peak(pair, 24, False, set())
        self.assertEqual(peak, metrics.Peak(48, "arm", 0, 1))
        rows = [sample(0), sample(12), sample(26)]
        self.assertEqual(metrics.rotation_peak(rows, 12, True, set()),
                         metrics.Peak(312, "arm", 2, 0))
        self.assertEqual(metrics.rotation_peak(rows, 12, False, set()).value, 168)

    def test_reflection_and_absences_are_not_large_rotations(self):
        right = sample(140)
        right.angles["arm"] = (140, False)
        flags = set()
        self.assertIsNone(metrics.rotation_peak([sample(0), right], 30, False, flags))
        self.assertIn("reflection arm@0>1", flags)
        self.assertIsNone(metrics.rotation_peak([sample(0), sample(), right], 30, False, flags))

    def test_cyclic_reversals_ignore_small_deltas_and_gaps(self):
        for angles, count in (([179, -179, -177, -176.99, -177.01], 2),
                              ([0, .01, -.01, .01], 0), ([0, 2]*3, 6),
                              ([0, None, 2, 3], None)):
            self.assertEqual(metrics.reversals([sample(a) for a in angles]), {"arm": count})
        changed = [sample(0), sample(120, variant=1)]
        self.assertIsNone(metrics.rotation_peak(changed, 30, True, set()))
        self.assertIsNone(metrics.reversals(changed)["arm"])


def output(*args):
    with patch("sys.stdout", new_callable=StringIO) as stdout:
        report.main(list(args))
    return stdout.getvalue()


class ArchiveReports(unittest.TestCase):
    def test_published_subjects_follow_real_bank_list(self):
        subjects = report.subjects([], "all")
        self.assertEqual(len(subjects), 79)
        self.assertEqual(len(set(subjects)), len(subjects))
        self.assertNotIn("hound", {kind for kind, _ in subjects})
        self.assertIn(("pigman", "pet_pigman_foreman"), subjects)
        self.assertIn(("beefalo", "pet_beefalo_caravan"), subjects)

    def test_signature_only_pack_reports_its_own_clock_without_requesting_a_walk(self):
        with TemporaryDirectory() as temp:
            path = Path(temp)/"pc_buddy_beefalo.zip"
            copyfile(report.ROOT/"anim"/path.name, path)
            original = path.read_bytes()
            with patch("sys.stdout", new_callable=StringIO) as output:
                report.main(["beefalo", "--inputs", temp])
            self.assertIn("sig_charge 32@40", output.getvalue())
            self.assertIn("Body cels | Repeated f | Impact frame", output.getvalue())
            self.assertIn("| 16 | 16 | @16 (timing only)", output.getvalue())
            self.assertNotIn("Slip wu/f", output.getvalue())
            self.assertEqual(path.read_bytes(), original)
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_packed_reports_expose_measured_centres_and_unknown_physics(self):
        with patch("sys.stdout", new_callable=StringIO) as output:
            report.main(["pet_pigman_base", "--action", "walk,sig_cleave", "--format", "json"])
        clips = {row["action"]: row for row in json.loads(output.getvalue())["clips"]}
        self.assertEqual(set(clips), {"walk", "sig_cleave"})
        self.assertIsNone(clips["walk"]["impact_frame"])
        self.assertEqual(clips["sig_cleave"]["impact_frame"], 16)
        for row in clips.values():
            self.assertEqual(row["bank"], "pc_buddy_pigman")
            self.assertEqual(len(row["centroid_y"]), row["count"])
            self.assertNotIn(None, row["centroid_y"])
            self.assertEqual(len(row["body_variants"]), row["count"])
            self.assertEqual(row["body_cels"], len(set(row["body_variants"])))
            self.assertFalse({"support", "hitstop_frames", "endpoint_xy"} & row.keys())
        self.assertEqual((clips["walk"]["count"], clips["walk"]["fps"]), (24, 30))
        self.assertEqual((clips["sig_cleave"]["count"], clips["sig_cleave"]["fps"]), (32, 40))

    def test_cli_narrows_native_view_and_writes_markdown(self):
        with TemporaryDirectory() as temp:
            path = Path(temp)/"report.md"
            report.main(["--species", "pigman", "--appearance", "pc_buddy_pigman",
                         "--action", "chop,chop", "--view", "side", "--out", str(path)])
            text = path.read_text(encoding="utf-8")
        self.assertEqual(text.count("pet_pigman_base/side"), 1)
        self.assertIn("chop 30@30", text)
        self.assertNotIn("sig_cleave", text)

    def test_csv_exposures_match_json_across_different_clocks(self):
        args = ("pigman", "--action", "walk,sig_cleave", "--format")
        clips = json.loads(output(*args, "json"))["clips"]
        rows = list(csv.DictReader(StringIO(output(*args, "csv"))))
        self.assertEqual(len(rows), sum(clip["count"] for clip in clips))
        for clip in clips:
            frames = [r for r in rows if r["action"] == clip["action"]]
            self.assertEqual([int(r["frame"]) for r in frames], list(range(clip["count"])))
            self.assertEqual({float(r["fps"]) for r in frames}, {clip["fps"]})
            self.assertEqual([int(r["body_variant"]) for r in frames], clip["body_variants"])
            self.assertEqual([int(r["frame"]) for r in frames if r["repeated"] == "1"], clip["repeated_frames"])
            if clip["impact_frame"] is None:
                self.assertEqual({r["impact"] for r in frames}, {"null"})
            else:
                self.assertEqual([int(r["frame"]) for r in frames if r["impact"] == "1"], [clip["impact_frame"]])

    def test_summary_keeps_representatives_and_is_bounded(self):
        text = output("beefalo", "--format", "summary")
        self.assertIn("1 clips / 32 frames", text)
        self.assertIn("sig_charge: 32@40", text)
        draw = report.prepare("pet_pigman_base")
        walk = metrics.measure_clip(draw, "walk")
        idle = metrics.measure_clip(draw, "idle")
        rows = [dict(walk, warnings=["turn"])] * 50 + [idle]
        text = report.summary(rows)
        self.assertIn("/walk:", text)
        self.assertIn("/idle:", text)
        self.assertLessEqual(len(text.splitlines()), 30)

    def test_invalid_selection_or_input_does_not_write_a_partial_report(self):
        with TemporaryDirectory() as temp:
            path = Path(temp)/"report.json"
            for args in (["--inputs", temp], ["--view", "front"], ["--action", "walk,absent"]):
                with self.subTest(args=args), patch("sys.stderr", new_callable=StringIO), self.assertRaises(SystemExit):
                    report.main(["pigman", "--format", "json", "--out", str(path), *args])
                self.assertFalse(path.exists())

    def test_output_cannot_overwrite_an_archive_or_live_asset(self):
        with TemporaryDirectory() as temp:
            archive = Path(temp)/"pc_buddy_pigman.zip"
            link = Path(temp)/"report.md"
            link.symlink_to(archive)
            for path in (archive, link, report.ROOT/"anim"/"report.md", report.ROOT/"art_raw"/"report.csv"):
                with self.subTest(path=path), patch("sys.stderr", new_callable=StringIO), \
                        patch.object(Path, "write_text") as write, self.assertRaises(SystemExit):
                    report.main(["pigman", "--out", str(path)])
                write.assert_not_called()


if __name__ == "__main__":
    unittest.main()
