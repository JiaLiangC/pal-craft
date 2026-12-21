"""Numerical fixtures for motion_report. No frame renderer or game required."""

import csv
from io import StringIO
import json
from math import cos, radians, sin
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image

import motion_report as report
import build_pets
from petanim.metrics import Audit, endpoint, reversals


def sample(angle=None, foot=None, mass=120., marker=None):
    angles = {"arm": (angle, True)} if angle is not None else {}
    feet = {}
    if foot is not None:
        x, y = foot
        feet["paw"] = y, (1, 0, 0, 1, x, y)
    return report.Sample(angles, feet, 0., mass, marker)


def part(name, size=1):
    ink = Image.new("RGBA", (size, size), (0, 0, 0, 255))
    return SimpleNamespace(name=name, layer=name, image=ink, pivot=(10, 20), center=(10, 10))


class Sampler:
    """Known alpha moments and a marker followed by a final vertical settle."""

    def __init__(self):
        self.clips = {"chop": (6, 20)}
        self.body = part("body", 2)
        self.body.image.putalpha(Image.frombytes("L", (2, 2), bytes((0, 255, 0, 0))))
        self.extra = part("ear")
        self.tool = part("slot_tool")
        self.fx = part("slot_impact")
        self.rig = SimpleNamespace(species="pigman", view="side", scale=1, name="pc_buddy_pigman",
                                   key="pet_pigman_base", parts={"body": self.body})

    def __call__(self, action, number, *, attachments=False):
        if not attachments:
            raise AssertionError("must use the raw attachment-inclusive sampler")
        theta = radians(20*number)
        return [
            (self.body, (1, 0, 0, 1, 0, 100+number)),
            (self.extra, (2, 0, 0, 1, 0, 130+number)),
            (self.tool, (cos(theta), sin(theta), -sin(theta), cos(theta), 0, 900)),
            (self.fx, (0, 0, 0, 0, 0, 500)),
        ]

    def frame(self, action, number):
        x = (2, 3, 5, 8, 7, 6)[number]
        return SimpleNamespace(action=action, frame=number, count=self.clips[action][0],
                               markers={"impact": (x, 100-number)},
                               point=lambda name, point: (0, 100))

    def script(self, action):
        return {"timing_power": 1.2}


class Rotations(unittest.TestCase):
    def test_polar_factor_not_first_column(self):
        # R(32) multiplied by a symmetric positive definite stretch.
        c, s = cos(radians(32)), sin(radians(32))
        a, b, x, y = 2*c-.5*s, 2*s+.5*c, .5*c-s, .5*s+c
        for sign in (-1, 1):
            angle, det = report.polar((a, b, sign*x, sign*y, 0, 0))
            self.assertAlmostEqual(angle, 32)
            self.assertAlmostEqual(det, 1.75*sign)
        with self.assertRaises(ValueError):
            report.polar((0, 0, 0, 0, 0, 0))

    def test_shortest_arc_and_exact_clock(self):
        pair = [sample(179), sample(-179)]
        peak = report.rotation_peak(pair, 24, False, set())
        self.assertEqual(peak, report.Peak(48, "arm", 0, 1))
        rows = [sample(0), sample(12), sample(26)]
        self.assertEqual(report.rotation_peak(rows, 12, True, set()),
                         report.Peak(312, "arm", 2, 0))
        self.assertEqual(report.rotation_peak(rows, 12, False, set()).value, 168)

    def test_reflection_and_absences_are_not_large_rotations(self):
        right = sample(140)
        right.angles["arm"] = (140, False)
        flags = set()
        self.assertIsNone(report.rotation_peak([sample(0), right], 30, False, flags))
        self.assertIn("reflection arm@0>1", flags)
        self.assertIsNone(report.rotation_peak([sample(0), sample(), right], 30, False, flags))


class Contacts(unittest.TestCase):
    hull = {"paw": [(-1, 0), (1, 0)]}

    def test_stance_across_loop_and_deliberate_skid(self):
        # At scale 1.5 a 10-pixel step exactly cancels 0.1 world units.
        rows = [sample(foot=(10, 368), mass=126), sample(foot=(20, 367), mass=131),
                sample(foot=(12, 354)), sample(foot=(9, 350)), sample(foot=(0, 368), mass=122)]
        frames, slip, steady, dip = report.support(rows, self.hull, True, 1.5, .1)
        self.assertEqual(frames, 3)
        self.assertAlmostEqual(slip.value, 0)
        self.assertEqual(slip, steady)
        self.assertEqual(dip, report.Peak(9, "paw", 4, 1))
        rows[1] = sample(foot=(35, 367))
        _, slip, steady, _ = report.support(rows, self.hull, True, 1.5, .1)
        self.assertAlmostEqual(slip.value, .15)
        self.assertEqual(slip, steady)
        self.assertEqual((slip.start, slip.end), (0, 1))

    def test_rolling_edge_reports_both_peaks(self):
        rows = [sample(foot=(0, 378.2)), sample(foot=(17, 380)), sample(foot=(27, 380))]
        _, slip, steady, _ = report.support(rows, self.hull, False, 1.5, .1)
        self.assertAlmostEqual(slip.value, .07)
        self.assertAlmostEqual(steady.value, 0)

    def test_tracks_same_point_not_changing_extreme(self):
        rows = [sample(), sample()]
        # The extreme changes from the right end to the left end. The
        # originally loaded point stays fixed in X even as the sole tilts.
        rows[0].feet["paw"] = (380, (1, .4, 0, 1, 10, 378))
        rows[1].feet["paw"] = (379, (.6, -.4, 0, 1, 12, 377))
        _, slip, _, _ = report.support(rows, {"paw": [(-5, 0), (5, 0)]}, False, 1, 0)
        self.assertAlmostEqual(slip.value, 0)

    def test_no_synthesized_landing_or_skid(self):
        rows = [sample(foot=(0, 380)), sample(), sample(foot=(90, 379))]
        self.assertEqual(report.support(rows, self.hull, False, 1, .2), (2, None, None, None))
        rows = [sample(foot=(0, 320)), sample(foot=(0, 322))]
        self.assertEqual(report.support(rows, self.hull, False, 1, .2), (None,)*4)
        for species, action, view in (("bee", "walk", "side"), ("penguin", "run", "side"),
                                      ("crow", "run", "side"), ("pigman", "walk", "front")):
            rig = SimpleNamespace(species=species, view=view)
            self.assertFalse(report.support_possible(rig, action))

    def test_recoil_uses_signed_projection(self):
        trace = [sample(marker=p) for p in [(0, 0), (3, 4), (7, 1), (0, 0), (3, 4), (-9, -9)]]
        self.assertEqual(report.contact(trace, 1, 30), (1, 150., 150., 5.))
        trace[0] = trace[1]
        self.assertIsNone(report.contact(trace, 1, 30)[3])
        trace[0] = sample()
        self.assertIsNone(report.contact(trace, 1, 30))


class Table(unittest.TestCase):
    def test_sampler_moments_effects_and_settled_marker(self):
        result = report.measure(Sampler(), "chop")
        self.assertEqual(result.body, ((110, 0), (115, 5)))
        # A single opaque texel at Y=-.5, plus a 2x stretched ear; no slots.
        self.assertAlmostEqual(result.ink[0][0], (99.5+2*130)/3)
        self.assertAlmostEqual(result.ink[1][0], (104.5+2*135)/3)
        self.assertEqual(result.turn.part, "slot_tool")
        self.assertAlmostEqual(result.turn.value, 2000.)
        self.assertEqual(result.impact, (3, 60., 20., 2.))
        self.assertEqual(result.warnings, ["turn"])

    def test_carried_tool_and_butterfly_dodge_are_not_hits(self):
        draw = Sampler()
        draw.clips = {"idle": (6, 12), "attack": (6, 30)}
        self.assertIsNone(report.measure(draw, "idle").impact)
        draw.rig.species = "butterfly"
        self.assertIsNone(report.measure(draw, "attack").impact)

    def test_cli_narrows_native_view_and_writes_markdown(self):
        with patch.object(report, "prepare", return_value=Sampler()) as prepare, \
                patch.object(Path, "write_text") as write:
            report.main(["--species", "pigman", "--appearance", "pc_buddy_pigman",
                         "--action", "chop", "--view", "side", "--out", "report.md"])
            prepare.assert_called_once_with("pet_pigman_base", "side", directory=None)
            text = write.call_args.args[0]
        self.assertIn("pet_pigman_base/side", text)
        self.assertIn("chop 6@20", text)
        self.assertIn("N/A", text)
        self.assertIn("slot_tool@5>0", text)

    def test_script_reaches_sampler_and_resolved_settings_are_reported(self):
        with patch("petanim.script.load_script") as load, \
                patch.object(report, "prepare", return_value=Sampler()) as prepare, \
                patch.object(Path, "write_text") as write:
            report.main(["pet_pigman_base", "--inputs", "normalized", "--action", "chop",
                         "--script", "trial.json", "--out", "report.md"])
        load.assert_called_once_with(Path("trial.json"))
        prepare.assert_called_once_with("pet_pigman_base", "side", directory=Path("normalized"),
                                        script=load.return_value)
        self.assertIn('"timing_power":1.2', write.call_args.args[0])


class OfflineBuild(unittest.TestCase):
    def test_optional_loader_arguments_do_not_override_defaults(self):
        with patch("petanim.script.load_script") as load:
            self.assertEqual(build_pets.motion_options(SimpleNamespace()), {})
            load.assert_not_called()
            args = SimpleNamespace(script=None, preset=Path("profile.json"), take=Path("grip.json"))
            self.assertIs(build_pets.motion_options(args)["script"], load.return_value)
            load.assert_called_once_with(preset=args.preset, take=args.take)

    def test_take_must_match_a_side_action(self):
        take = {"species": "pigman", "action": "cast"}
        build_pets.check_take(take, ["pet_evo_pigman_moon_pig"], ["cast"], ["side"])
        for keys, actions, views in ((["pet_crow"], ["cast"], ["side"]),
                                     (["pigman"], ["walk"], ["side"]),
                                     (["pigman"], ["cast"], ["back"])):
            with self.assertRaises(ValueError):
                build_pets.check_take(take, keys, actions, views)

    def test_published_assets_never_contain_reports(self):
        with TemporaryDirectory() as temp:
            root, export = Path(temp).resolve()/"mod", Path(temp).resolve()/"publish"
            root.mkdir()
            export.mkdir()
            (root/".tmp").mkdir()
            (root/".tmp"/"redirect").symlink_to(export, target_is_directory=True)
            with patch.object(build_pets, "ROOT", root):
                self.assertEqual(build_pets.production_metrics(root), root/".tmp/pet-motion")
                self.assertEqual(build_pets.production_metrics(export), root/".tmp/pet-motion")
                for folder in (root, root/"anim", export, export/"reports", root/".tmp/redirect"):
                    with self.assertRaises(ValueError):
                        build_pets.production_metrics(export, folder)

    def test_staging_defaults_to_reports_and_one_summary(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        output = Path(temporary.name)
        with patch.object(build_pets, "sprites", return_value={}), \
                patch.object(build_pets, "encode", return_value={}), \
                patch.object(build_pets, "compile_tracks") as compile_bank, \
                patch.object(build_pets, "Audit") as audit, \
                patch("builtins.print") as emit:
            list(build_pets.build_banks([], lambda key: None, output, ["crow"]))
            audit.assert_called_once_with(actions=None)
            self.assertEqual(compile_bank.call_count, 1)
            # The painted base is protected; the procedural special variant
            # still emits one side-facing bank and participates in the audit.
            self.assertEqual(compile_bank.call_args.args[2], "pc_buddy_crow_shiny")
            for call in compile_bank.call_args_list:
                self.assertEqual(call.kwargs, {"audit": audit.return_value})
            audit.return_value.write.assert_called_once_with(output/"reports")
            self.assertEqual(emit.call_count, 2)
            self.assertEqual(emit.call_args_list[0].args,
                             ("SKIP legacy pc_buddy_crow: preserved hand-drawn pack; rebuild with tools/build_handdrawn_batch6.py",))
            self.assertEqual(emit.call_args_list[1].args, (audit.return_value.summary.return_value,))


class BakedMetrics(unittest.TestCase):
    def setUp(self):
        self.body = part("body")
        self.rig = SimpleNamespace(name="pc_buddy_pigman", species="pigman", scale=1.,
                                   key="pet_pigman_base", view="side")

    def test_cyclic_reversals_ignore_small_deltas_and_gaps(self):
        for angles, count in (([179, -179, -177, -176.99, -177.01], 2),
                              ([0, .01, -.01, .01], 0), ([0, 2]*3, 6),
                              ([0, None, 2, 3], None)):
            self.assertEqual(reversals([sample(a) for a in angles]), {"arm": count})

    def test_idle_alarm_and_closing_speed(self):
        audit = Audit()
        for i, angle in enumerate([0, 2]*3):
            f = SimpleNamespace(frame=i, action="idle", count=6, markers={})
            a, b = cos(radians(angle)), sin(radians(angle))
            audit.add(self.rig, f, [(self.body, (a, b, -2*b, 2*a, 1, 2))], 12)
        row = audit.rows[0]
        self.assertEqual(row["joint_reversals"]["body"], 6)
        self.assertIn("idle reversals body=6", row["warnings"])
        self.assertEqual(row["body_scale_y"], [2.]*6)
        self.assertEqual(row["endpoint_speed_px_s"], [None]*6)
        self.assertIsNone(row["support"])

    def test_idle_clock_uses_all_fifty_output_frames(self):
        audit = Audit()
        for i in range(50):
            f = SimpleNamespace(frame=i, action="idle", count=50, markers={"impact": (i, 4)})
            angle = radians(12*sin(radians(720*i/50)))
            c, s = cos(angle), sin(angle)
            audit.add(self.rig, f, [(self.body, (c, s, -s, c, 0, 0))], 30)
        row = audit.rows[0]
        self.assertEqual(row["joint_reversals"], {"body": 4})
        self.assertEqual(row["endpoint_speed_px_s"], [49*30]+[30]*49)
        self.assertEqual(row["warnings"], [])

    def test_marked_hitstop_is_not_static_blade(self):
        audit = Audit()
        for i in range(30):
            body_x = 15 if 15 <= i <= 17 else i
            tip_x = min(i, 15)
            f = SimpleNamespace(frame=i, action="chop", count=30, markers={"impact": (tip_x, 9)})
            audit.add(self.rig, f, [(self.body, (1, 0, 0, 1, body_x, 0))], 30)
        row = json.loads(audit.json())["clips"][0]
        self.assertEqual(row["impact_frame"], 15)
        self.assertEqual(row["hitstop_frames"], [16, 17])
        self.assertEqual(row["endpoint_speed_px_s"][15:19], [30., 0., 0., 0.])
        self.assertEqual(row["impact_in_px_s"], 30.)
        self.assertEqual(row["impact_out_px_s"], 0.)
        frames = list(csv.DictReader(StringIO(audit.csv())))
        self.assertEqual(len(frames), 30)
        self.assertEqual([f["hitstop"] for f in frames[15:19]], ["0", "1", "1", "0"])
        self.assertEqual(frames[15]["drift_max_px"], "null")

    def test_tip_follows_fitted_ink_not_effect_sprite(self):
        f = SimpleNamespace(frame=0, action="attack", count=3, markers={})
        head = part("jaw", 3)
        m = (2, 0, 0, 1, 13, 7)
        fx = (part("slot_impact"), (1, 0, 0, 1, -300, 99))
        self.assertEqual(endpoint(self.rig, f, [fx, (head, m)]), (11, 7))
        self.assertIsNone(endpoint(self.rig, f, [fx]))

    def test_source_switch_is_not_motion(self):
        audit = Audit()
        for i in range(3):
            f = SimpleNamespace(frame=i, action="attack", count=3,
                                markers={"impact": (199, 0)} if i == 1 else {})
            audit.add(self.rig, f, [(part("jaw"), (1, 0, 0, 1, 0, 0))], 30)
        self.assertEqual(audit.rows[0]["endpoint_speed_px_s"], [None]*3)
        self.assertIsNone(audit.rows[0]["impact_in_px_s"])

    def test_summary_limit_and_filenames(self):
        draw = Sampler()
        audit = Audit()
        for _ in range(38):
            for i in range(6):
                audit.add(draw.rig, draw.frame("chop", i), draw("chop", i, attachments=True), 20)
        self.assertLessEqual(len(audit.summary().splitlines()), 30)
        with patch.object(Path, "mkdir"), patch.object(Path, "write_text", autospec=True) as write:
            audit.write(Path("folder"))
        self.assertEqual([args.args[0].name for args in write.call_args_list],
                         ["motion_metrics.json", "motion_metrics.csv"])

    def test_noisy_roster_does_not_crowd_out_other_actions(self):
        draw = Sampler()
        audit = Audit()
        for i in range(6):
            audit.add(draw.rig, draw.frame("chop", i), draw("chop", i, attachments=True), 20)
        item = audit.rows[0]
        idle = dict(item, action="idle", warnings=[], joint_reversals={"head":2})
        walk = dict(item, action="walk", view="side", warnings=[], support=None)
        audit.rows = [idle]*98+[walk,item]
        summary = audit.summary()
        self.assertIn("Idle: 98 clips; max reversals=2",summary)
        self.assertIn("Gait: 0 measured; 1 N/A",summary)
        self.assertIn("/chop:",summary)
        self.assertIn("/walk:",summary)
        self.assertLessEqual(len(summary.splitlines()),30)

    def test_partial_clip_is_not_a_report(self):
        draw = Sampler()
        audit = Audit()
        audit.add(draw.rig, draw.frame("chop", 0), draw("chop", 0, attachments=True), 20)
        with self.assertRaises(ValueError):
            audit.summary()
        with self.assertRaises(ValueError):
            audit.add(draw.rig, draw.frame("chop", 2), draw("chop", 2, attachments=True), 20)

    def test_cli_machine_formats(self):
        for fmt in ("json", "summary", "csv"):
            with patch.object(report, "prepare", return_value=Sampler()), \
                    patch("sys.stdout", new_callable=StringIO) as output:
                report.main(["pigman", "--action", "chop", "--format", fmt])
            text = output.getvalue()
            if fmt == "json":
                self.assertEqual(json.loads(text)["clips"][0]["impact_in_px_s"], 60)
            elif fmt == "csv":
                self.assertEqual(len(list(csv.DictReader(StringIO(text)))), 6)
            else:
                self.assertIn("1 clips / 6 frames", text)


if __name__ == "__main__":
    unittest.main()
