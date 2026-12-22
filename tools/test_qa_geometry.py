"""Public archive diagnostics: real clocks, masks, frame identity and A/B gates."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

from PIL import Image, ImageDraw

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
from motion_qa import aggregate, failed, regressions, report
from petanim.core import Part
from petanim.qa_audit import compact, audit_view
from petanim.qa_geometry import Snapshot, intersection, overlaps, raster, required_parts
from petanim.qa_semantic import distance, signature
from pose_preview import Bank, Exposure, prepare, subjects


def tile(size,center):
    return raster(Image.new("L",size,255),(1,0,0,1,*center))


class Masks(unittest.TestCase):
    def test_holes_and_absolute_grid(self):
        mask = Image.new("L",(30,30),255)
        ImageDraw.Draw(mask).rectangle((4,4,25,25),fill=0)
        a = raster(mask,(0,1,-1,0,-80,-45))
        self.assertEqual(a.box,(-95,-60,-65,-30))
        self.assertIsNone(intersection(a,tile((20,20),(-80,-45))))
        self.assertEqual(intersection(a,tile((10,10),(-70,-45))).area,40)

    def test_alpha_and_mirrored_transform(self):
        mask = Image.new("L",(20,20),63)
        ImageDraw.Draw(mask).rectangle((0,0,9,19),fill=255)
        a = raster(mask,(-1,0,0,1,640,444))
        self.assertEqual((a.area,a.box),(200,(640,434,650,454)))
        with self.assertRaises(ValueError):
            raster(mask,(1,1,1,1,0,0))

    def test_ink_intersection_and_missing_body(self):
        image = Image.new("RGBA", (24, 24), "white")
        layers = [(Part(name, image, name, 0), (1, 0, 0, 1, 40, 75)) for name in ("slot_tool", "head")]
        bank = Bank("pigman", "pet_pigman_shiny", "pc_buddy_pigman_shiny", "side", 1, False, {})
        shot = Snapshot(bank, Exposure("chop", 8, 30, layers, {}), layers)
        overlaps(shot)
        required_parts(shot)
        errors = {e["kind"]: e for e in shot.events}
        self.assertEqual(errors["overlap"]["evidence"]["overlap_ratio"], 1)
        self.assertEqual(errors["missing_part"]["part_a"], "body")
        self.assertEqual(errors["missing_part"]["frame"], 8)

    def test_silhouettes_ignore_camera_translation_and_duplicate_layers(self):
        square = tile((20, 20), (-20, 6))
        aligned = tile((20, 20), (60, 150))
        thin = tile((8, 20), (60, 150))
        self.assertEqual(distance(signature([square]), signature([aligned, aligned])), 0)
        self.assertGreater(distance(signature([square]), signature([thin])), .4)

    def test_grouping_and_hard_regressions(self):
        event = dict(key="a",view="side",species="pigman",action="chop",frame=6,kind="overlap",
                     part_a="grip",part_b="head",value=.7,limit=.2,loss=2.5,severity="error")
        a = compact(dict(key="a",view="side",species="pigman",family="biped",action="chop",
                         count=30,score=12.,errors=2,checks={},events=[event,dict(event,frame=7,loss=3)]))
        self.assertEqual(a["events"][0]["frames"],[6,7])
        self.assertEqual(a["events"][0]["frame"],7)
        self.assertEqual(len(aggregate([a])["species_only"]),1)
        b = dict(a,key="b",species="bunnyman",events=[dict(a["events"][0],key="b",species="bunnyman")])
        self.assertEqual(len(aggregate([a,b])["archetype"]),1)
        baseline = report([a,b])
        candidate = deepcopy(baseline)
        candidate["ranked"][1]["events"][0]["loss"]+=1
        self.assertEqual(len(regressions(baseline,candidate)),1)
        candidate["ranked"].pop()
        with self.assertRaises(ValueError):
            regressions(baseline,candidate)


class PublishedFrames(unittest.TestCase):
    def test_held_frames_and_signature_clocks(self):
        pig = prepare("pigman")
        self.assertEqual(pig.clips["walk"], (24, 30))
        self.assertEqual(pig.clips["run"], (16, 30))
        for row in audit_view(pig, ["walk", "run"]):
            self.assertEqual(row["body_cels"], 16)
            self.assertIsNone(row["impact"])
            self.assertEqual(row["checks"]["required_parts"], row["count"])
        charge, = audit_view(prepare("beefalo"), ["sig_charge"])
        self.assertEqual((charge["count"], charge["fps"], charge["impact"]), (32, 40, 16))
        self.assertIn(17, charge["repeated_frames"])

    def test_all_mole_forms_use_published_geometry(self):
        forms = subjects([], "mole")
        self.assertEqual({key for _, key in forms},
                         {"pet_mole", "pet_mole_shiny", "pet_evo_mole_vein_seeker"})
        for _, key in forms:
            with self.subTest(key=key):
                row, = audit_view(prepare(key), ["run"])
                self.assertEqual((row["count"], row["fps"]), (18, 30))
                self.assertEqual(row["checks"]["required_parts"], 18)

    def test_clock_coverage_and_new_bad_frame(self):
        row, = audit_view(prepare("pigman"), ["sig_cleave"])
        row = compact(row)
        old = report([row])
        for field, value in (("count", 11), ("fps", 12), ("impact", 3)):
            changes = regressions(old, report([dict(row, **{field: value})]))
            self.assertEqual(changes[0]["reason"], "clock")
        self.assertEqual(regressions(old, report([dict(row, checks={})]))[0]["reason"], "coverage")

    def test_family_gates_existing_debt_but_never_hides_regressions(self):
        book = dict(families={"biped":{"hard":0}, "birds":{"hard":1}},hard=1)
        self.assertFalse(failed(book, strict_family="biped"))
        self.assertTrue(failed(book, strict=True))
        self.assertTrue(failed(book, strict_family="birds"))
        with self.assertRaises(ValueError):
            failed(book, strict_family="wild")
        book["regressions"] = [{"clip": ("pet_penguin","side","idle")}]
        self.assertTrue(failed(book, strict_family="biped"))


if __name__=="__main__":
    unittest.main()
