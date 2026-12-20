"""Synthetic rig fixtures protect the bone-to-ink checks while artwork evolves."""
import json
from math import degrees, sqrt
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from PIL import Image, ImageDraw

if __package__:
    from .petanim import qa_ink
    from .petanim.qa_geometry import Snapshot
else:
    from petanim import qa_ink
    from petanim.qa_geometry import Snapshot


def part(name, w, h, pivot, origin=None, oval=False):
    image = Image.new("RGBA", (w, h))
    shape = ImageDraw.Draw(image)
    (shape.ellipse if oval else shape.rectangle)((0, 0, w-1, h-1), "#ae7868")
    p = SimpleNamespace(name=name, image=image, layer=name, pivot=pivot, center=(0, 0))
    return p, (1., 0., 0., 1., *(origin or (0, 0)))


def snapshot(*parts, view="side", species="pigman"):
    rig = SimpleNamespace(view=view, key="test", species=species,
                          parts={p.name: p for p, _ in parts})
    s = Snapshot(rig, SimpleNamespace(action="idle", frame=0), parts)
    qa_ink.check(s)
    json.dumps(s.events, allow_nan=False)
    return s


class InkTests(unittest.TestCase):
    def test_full_pixel_moments_and_affine_projection(self):
        image = Image.new("RGBA", (24, 8), "#ffffff")
        ink = qa_ink.moments(image)
        self.assertEqual((ink.area, ink.x, ink.y), (192, 0, 0))
        self.assertAlmostEqual(ink.xx, 24**2/12)
        self.assertAlmostEqual(ink.yy, 8**2/12)
        rotated = ink.project((0, 2, -1, 0, 37, -62))
        self.assertEqual((rotated.area, rotated.x, rotated.y), (384, 37, -62))
        axis, major, minor = rotated.axes()
        self.assertAlmostEqual(abs(degrees(axis)), 90)
        self.assertAlmostEqual(major, 4*48/sqrt(12))
        self.assertAlmostEqual(minor, 4*8/sqrt(12))
        shear = ink.project((1, 0, 2, 1, 0, 0))
        self.assertAlmostEqual(shear.xx, ink.xx+4*ink.yy)
        self.assertAlmostEqual(shear.xy, 2*ink.yy)
        self.assertAlmostEqual(shear.yy, ink.yy)

    def test_weighted_alpha_blank_and_mirror(self):
        image = Image.new("RGBA", (3, 1), (255, 0, 0, 0))
        self.assertIsNone(qa_ink.moments(image))
        image.putpixel((0, 0), (0, 0, 0, 60))
        image.putpixel((2, 0), (0, 0, 0, 180))
        ink = qa_ink.moments(image)
        self.assertAlmostEqual(ink.x, .5)
        self.assertAlmostEqual(ink.project((-1, 0, 0, 1, 30, 0)).x, 29.5)

    def test_axis_offset_projection_and_cache(self):
        arm = part("near_arm", 12, 100, (0, 0))
        wrist = part("near_wrist", 10, 10, (100, 0))
        s = snapshot(arm, wrist)
        self.assertIn("ink_axis", {e["kind"] for e in s.events})
        self.assertEqual(s.events[0]["severity"], "error")
        with patch.object(qa_ink, "moments", side_effect=AssertionError("uncached moment")):
            qa_ink.check(s)
        frontal = snapshot(arm, wrist, view="front")
        self.assertTrue(all(e["severity"] == "warning" for e in frontal.events))
        shortened = snapshot(arm, part("near_wrist", 10, 10, (17, 0)))
        self.assertEqual(shortened.events, [])
        offset = snapshot(part("near_arm", 12, 100, (-67, -50)),
                          part("near_wrist", 10, 10, (-67, 50)))
        self.assertEqual([e["kind"] for e in offset.events], ["ink_offset"])
        self.assertEqual(offset.events[0]["evidence"]["distance"], 67)

    def test_proportion_and_patch_exposure(self):
        torso = part("body", 150, 188, (0, 0), oval=True)
        skull = part("head", 85, 68, (0, 0), (20, -80), True)
        arm = part("near_arm", 72, 90, (0, -32), (90, 5), True)
        wrist = part("near_wrist", 20, 50, (0, 32), (90, 5))
        leg = part("near_leg", 10, 80, (0, -40), (15, 121))
        foot = part("near_foot", 22, 15, (0, 40), (15, 121))
        s = snapshot(arm, wrist, skull, torso, leg, foot)
        self.assertEqual({e["kind"] for e in s.events},
                         {"ink_back_patch", "ink_thick_arm", "ink_thin_leg"})
        self.assertTrue(all(e["severity"] == "warning" and e["loss"] > 0 for e in s.events))
        cover = part("coat", 166, 206, (0, 0))
        self.assertEqual(snapshot(cover, skull, torso).events, [])
        self.assertEqual(snapshot(skull, torso, view="back").events, [])

    def test_natural_slim_shins_and_deform_strips_are_not_biped_defects(self):
        shin = part("shin", 10, 80, (0, -40))
        foot = part("foot", 16, 10, (0, 40))
        strip = part("body_strip1_0", 90, 150, (140, 140))
        self.assertEqual(snapshot(shin, foot, strip, species="tallbird").events, [])


if __name__ == "__main__":
    unittest.main()
