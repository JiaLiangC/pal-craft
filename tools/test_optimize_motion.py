"""Bounded search, fixed constraints and re-bake checks without project artwork."""
from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

if __package__:
    from . import optimize_motion as opt
else:
    import optimize_motion as opt


class MotionSearch(unittest.TestCase):
    def test_budget_includes_baseline_rejection_and_integer_axes(self):
        axis = opt.Axis("delay", ("motion", "delay"), 0, 8, 1)
        source = {"motion": {"delay": 3}}
        calls = []

        def evaluate(data):
            value = axis.get(data)
            self.assertIs(type(value), int)
            calls.append(value)
            if value < 3:
                raise ValueError("unreachable shoulder")
            return {"errors": 0, "components": {"loss": 10-value}}

        result = opt.search(source, [axis], evaluate, {"loss": 1}, 3)
        self.assertEqual(calls, [3, 2, 4])
        self.assertEqual(axis.get(source), 3)
        self.assertEqual(result["winner"]["changes"], {"delay": 4})
        self.assertEqual(result["rejected"][0]["reason"], "unreachable shoulder")
        self.assertEqual(result["evaluations"], 3)
        with self.assertRaises(ValueError):
            opt.search(source, [axis], evaluate, {"loss": 1}, 0)

    def test_hard_priority_and_weighted_pareto_selection(self):
        a = opt.Axis("x", ("x",), -5, 5, 1.)

        def evaluate(data):
            x = data["x"]
            costs = {"balance": 2+x, "joint": 2-x}
            if x == 0:
                costs = {"balance": 0, "joint": 0}
            return {"errors": int(x == 0), "components": costs}

        for w, expected in (({"balance": 1, "joint": 5}, 1), ({"balance": 5, "joint": 1}, -1)):
            out = opt.search({"x": 0}, [a], evaluate, w, 3)
            self.assertEqual(out["winner"]["changes"], {"x": expected})
            self.assertCountEqual(out["frontier"], [1, 2])
        for spec in ("balance=0", "arc=-1", "rom=nan", "clock=inf", "unknown=1"):
            with self.assertRaises(ValueError):
                opt.weights([spec])

    def test_no_shrinking_clock_change_or_contact_drift(self):
        row = dict(view="side", action="chop", count=30, fps=30, impact=15, hold=[16, 17],
                   blade=(-44, 249), turn=42, motion={"tool": 213}, components={"clock": 0})
        opt.guard([row], [deepcopy(row)])
        for change in (dict(hold=[]), dict(impact=14), dict(turn=58), dict(blade=(-43, 249)),
                       dict(motion={"tool": 18}), dict(components={"clock": 1})):
            with self.subTest(change=change), self.assertRaises(ValueError):
                opt.guard([row], [{**row, **change}])

    def test_whitelist_isolation_and_production_reload(self):
        defaults = opt.default_script()
        data = {"woodcut": json.loads(opt.woodcut.SCRIPT_PATH.read_text(encoding="utf-8")),
                "presets": deepcopy(defaults.preset)}
        controls = opt.controls(data, "pigman")
        for key in ("contact", "model", "handle.frame@8", "thresholds", "clock"):
            with self.assertRaises(ValueError):
                opt.choose_axes(controls, [key], ["chop"])
        axes = opt.choose_axes(controls, ["handle.grip_x@8", "chest.lean_deg@9",
                                         "pelvis.x@8", "preset.head_lag"], ["chop"])
        initial = axes[-1].get(data)
        draw = SimpleNamespace(director=SimpleNamespace(script=defaults), invalidate=lambda: None)
        scene = opt.Evaluation([draw], ["chop"])
        self.assertIsNot(draw.director.script, defaults)
        with patch.object(opt, "measure", return_value=[{
                "components": dict.fromkeys(opt.qa_audit.WEIGHTS, 0), "errors": 0}]):
            scene(opt.candidate(data, axes, {"preset.head_lag": initial+1}))
        self.assertEqual(defaults.preset["families"]["biped"]["head_lag"], initial)
        self.assertIsNone(defaults.stroke)
        self.assertIsNotNone(draw.director.script.stroke)

        def evaluate(candidate):
            x = axes[-1].get(candidate)
            return {"errors": 0, "components": {"lag": x}}

        report = opt.search(data, axes[-1:], evaluate, {"lag": 1}, 3)
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            opt.save(folder, data, axes, report)
            winner = folder / "winner"
            replay = opt.load_script(woodcut=winner/"woodcut.json", preset=winner/"presets.json")
            self.assertEqual(replay.preset["families"]["biped"]["head_lag"], initial-1)
            saved = json.loads((folder/"report.json").read_text(encoding="utf-8"))
            self.assertEqual(saved["winner"]["changes"], {"preset.head_lag": initial-1})
        self.assertEqual(defaults.preset["families"]["biped"]["head_lag"], initial)


if __name__ == "__main__":
    unittest.main()
