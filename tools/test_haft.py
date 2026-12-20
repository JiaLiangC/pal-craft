"""Local regression for the foreman's skinned, post-dynamics chop."""
import argparse
from math import dist
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from petanim.continuity import distance
from petanim.core import transform
from petanim.qa_geometry import Snapshot, overlaps, sockets
from pose_preview import prepare


INPUTS = None


def edge_sample(snapshot, anchor):
    """Follow the same piece of sharpened ink, not a marker that could drift off it."""
    part = snapshot.rig.parts["slot_tool"]
    alpha = part.image.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    candidates = []
    for y in range(alpha.height):
        row = alpha.crop((0, y, alpha.width, y+1)).getbbox()
        if row:
            candidates.append((row[0]+.5-alpha.width/2, y+.5-alpha.height/2))
    matrix = snapshot.mats["slot_tool"]
    return min(candidates, key=lambda p: dist(transform(matrix, p), anchor))


class HeldAxe(unittest.TestCase):
    def check_arm(self, snap, side, glove):
        rig = snap.rig
        arm, wrist = side+"_arm", side+"_wrist"
        shoulder, elbow, palm = (rig.manifest.point(p) for p in ("shoulder", "elbow", "hand"))
        sx, sy = rig.parts[arm].pivot
        sign = -1 if side == "far" and rig.view != "side" else 1
        tip = sx+sign*(palm[0]-shoulder[0]), sy+palm[1]-shoulder[1]

        # Humerus and forearm must meet at their actual shared joint. The two
        # independently drawn gloves are not substitutes for reaching the haft.
        a, b, c = snap.pivot(arm), snap.pivot(wrist), snap.pivot(glove)
        self.assertLess(dist(snap.point(arm, rig.parts[wrist].pivot), b), 1e-5)
        self.assertLess(dist(snap.point(wrist, tip), c), 1e-5)
        self.assertLessEqual(dist(a, b)/dist(shoulder, elbow), 1.12, arm)
        self.assertLessEqual(dist(b, c)/dist(elbow, palm), 1.12, wrist)

        tool = rig.parts["slot_tool"]
        x, y = tool.pivot
        length = tool.image.height*.744
        eye = snap.point("slot_tool", (x-.356*length, y-.935*length))
        self.assertLess(distance(c, snap.pivot("slot_tool"), eye), 1e-5, glove)

    def test_post_dynamics_stroke(self):
        for view in ("side", "front", "back"):
            draw = prepare("pet_pigman_foreman", view, directory=INPUTS)
            self.assertEqual(draw.clips["chop"], (30, 30))
            cache = {}
            for i in range(30):
                with self.subTest(view=view, frame=i):
                    frame = draw.frame("chop", i)
                    snap = Snapshot(draw.rig, frame, draw("chop", i, attachments=True), cache)
                    overlaps(snap)
                    sockets(snap)
                    self.assertFalse([e for e in snap.events if e["kind"] == "overlap"
                                      or e["kind"] in ("socket", "dislocation", "collapse")
                                      and e["part_a"] in ("near_arm", "near_wrist", "far_arm",
                                                          "far_wrist", "grip", "brace")])
                    self.check_arm(snap, "near", "grip")
                    self.check_arm(snap, "far", "brace")
                    self.assertGreater(dist(snap.pivot("grip"), snap.pivot("brace")), 12)
                    if i == 15:
                        frozen = snap.mats
                        anchor = frame.markers["impact"]
                        edge = edge_sample(snap, anchor)
                        contact = transform(frozen["slot_tool"], edge)
                        self.assertLess(dist(contact, anchor), 20)
                    if 15 <= i <= 20:
                        self.assertLess(dist(frame.markers["impact"], anchor), .1)
                        self.assertLess(dist(transform(snap.mats["slot_tool"], edge), contact), 3)
                    if i in (16, 17):
                        self.assertEqual(snap.mats, frozen)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--inputs", type=Path)
    options, remaining = parser.parse_known_args()
    INPUTS = options.inputs
    unittest.main(argv=[sys.argv[0], *remaining])
