"""Check the rabbit's mirrored-side donor placement and rear ankle ink."""
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from petanim.compiler import sampler
from petanim.core import Frame
from petanim.qa_geometry import Snapshot, sockets
from pose_preview import image


class RabbitBinding(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sample = sampler("rabbit", "pet_rabbit", "pc_buddy_rabbit",
                             image("pet_rabbit"), {}, 165/480, "side")

    def test_far_hock_translates_both_ink_and_socket(self):
        parts = self.sample.rig.parts
        shift = parts["far_thigh"].pivot[0] - parts["thigh"].pivot[0]
        self.assertNotEqual(shift, 0)
        for name in ("thigh", "hock", "foot"):
            near, far = parts[name], parts["far_"+name]
            self.assertEqual(far.pivot, (near.pivot[0]+shift, near.pivot[1]))
            self.assertEqual(far.center, (near.center[0]+shift, near.center[1]))

    def test_both_ankles_stay_connected_in_stance_and_swing(self):
        sample, cache = self.sample, {}
        for action in ("idle", "walk", "run"):
            count = sample.clips[action][0]
            for i in range(count):
                frame = Frame(sample.rig, action, i, count)
                snap = Snapshot(sample.rig, frame, sample(action, i), cache)
                self.assertIn("far_hock", snap.masks)
                self.assertIn("far_foot", snap.masks)
                sockets(snap)
                pairs = {("far_foot","far_hock"),("foot","hock")}
                detached = [e for e in snap.events if e["kind"] in ("dislocation","socket")
                            and (e["part_a"],e["part_b"]) in pairs]
                self.assertFalse(detached, (action, i, detached))


if __name__ == "__main__":
    unittest.main()
