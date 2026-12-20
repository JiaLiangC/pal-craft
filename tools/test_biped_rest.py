"""End-to-end checks on the native biped sleep and knockdown tracks."""

from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_pets import WIDTH
from petanim.compiler import PROPS, sampler
from petanim.core import FLOOR
from petanim.qa_audit import audit_view
from pose_preview import image


FORMS = {
    "pigman": ("pet_pigman_base", "pet_pigman_foreman", "pet_pigman_shiny",
               "pet_evo_pigman_moon_pig"),
    "bunnyman": ("pet_bunnyman", "pet_bunnyman_shiny", "pet_evo_bunnyman_moon_gardener"),
    "shadow_monkey": ("pet_shadow_monkey", "pet_shadow_monkey_shiny",
                      "pet_evo_shadow_monkey_void_monkey"),
}
ACTIONS = ("sleep_pre", "sleep_loop", "sleep_pst", "death")
TOOLS = {"slot_tool", "slot_sweep", "grip", "brace"}
TRIM = {"head", "ear", "ear_tip", "other_ear", "other_ear_tip", "lids", "tail", "tail_tip"}


class BipedRest(unittest.TestCase):
    def test_all_forms_and_views(self):
        props = {name: image("prop_"+name) for name in PROPS}
        for kind, keys in FORMS.items():
            for key in keys:
                reference = image(key)
                for view in ("side", "front", "back"):
                    with self.subTest(key=key, view=view):
                        rig = sampler(kind, key, "test", reference, props, WIDTH[kind]/480, view)
                        self._check(rig)

    def _check(self, draw):
        poses = {}
        def visit(s):
            frame = (s.action, s.i)
            self.assertTrue(TOOLS.isdisjoint(s.mats), frame)
            self.assertLessEqual(abs(max(p.box[3] for p in s.masks.values()) - FLOOR), 2, frame)
            settled = s.action == "sleep_loop" or (s.action == "death" and s.i == s.frame.count-1)
            if settled:
                # A mane, long ear or raised tail cannot be the only support.
                load = max(m.box[3] for n, m in s.masks.items() if n not in TRIM and m.area)
                self.assertGreaterEqual(load, FLOOR-5, frame)
                if s.rig.view != "back":
                    self.assertIn("lids", s.mats)
            if s.i in (0, s.frame.count-1):
                poses[(s.action, 0 if not s.i else -1)] = (s.mats, s.com[1])

        rows = audit_view(draw, ACTIONS, visit=visit)
        self.assertEqual({r["action"] for r in rows}, set(ACTIONS))
        for row in rows:
            self.assertLess(row["turn"], 49, row["action"])
            self.assertFalse([event for event in row["events"] if event["severity"] == "error"])
        for end in (("sleep_loop", 0), ("death", -1)):
            self.assertGreater(poses[end][1] - poses["sleep_pre", 0][1], 25)
        for a, b in [(("sleep_pre", -1), ("sleep_loop", 0)),
                     (("sleep_loop", 0), ("sleep_pst", 0)),
                     (("sleep_pst", -1), ("sleep_pre", 0))]:
            first, last = poses[a][0], poses[b][0]
            self.assertEqual(first.keys(), last.keys())
            for part in first:
                self.assertLess(max(abs(x-y) for x, y in zip(first[part], last[part])), 2.,
                                (a, b, part))


if __name__ == "__main__":
    unittest.main()
