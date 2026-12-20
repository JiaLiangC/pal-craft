"""Deterministic negative controls for the pixel-level and regression gates."""
from copy import deepcopy
from pathlib import Path
from types import SimpleNamespace
import sys
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from PIL import Image, ImageDraw
from motion_qa import aggregate, failed, regressions, report
from petanim.core import Rig, Frame
from petanim.qa_audit import compact, audit_view, summarize
from petanim.qa_geometry import Snapshot, coverage, intersection, overlaps, raster, required_parts, sockets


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
        self.assertEqual(coverage(a,a,(-80,-45),6),0)

    def test_alpha_and_mirrored_transform(self):
        mask = Image.new("L",(20,20),63)
        ImageDraw.Draw(mask).rectangle((0,0,9,19),fill=255)
        a = raster(mask,(-1,0,0,1,640,444))
        self.assertEqual((a.area,a.box),(200,(640,434,650,454)))
        self.assertEqual(coverage(a,a,(645,445),3),1)
        with self.assertRaises(ValueError):
            raster(mask,(1,1,1,1,0,0))

    def test_socket_and_head_occlusion(self):
        ink = Image.new("RGBA",(30,30),"white")
        rig = Rig("pigman","test","test",ink,{},1)
        rig.part("body",ink,(15,15))
        rig.part("head",ink,(15,15),"body",1)
        rig.part("near_arm",ink,(15,15),"body",2)
        rig.part("slot_tool",ink,(15,15),z=4)
        f = Frame(rig,"chop",8,30)
        f.set("near_arm",dx=31)
        s = Snapshot(rig,f,f.elements())
        overlaps(s)
        sockets(s)
        failures = {e["kind"]:e for e in s.events}
        self.assertEqual(failures["overlap"]["evidence"]["overlap_ratio"],1)
        self.assertEqual(failures["dislocation"]["part_a"],"near_arm")
        self.assertEqual(failures["dislocation"]["frame"],8)
        self.assertEqual(failures["dislocation"]["evidence"]["anchor"],(46,15))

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

    def test_selected_death_compares_against_idle(self):
        im = Image.new("RGBA",(30,80),"white")
        rig = Rig("pigman","test","test",im,{},1)
        rig.part("body",im,(15,40))
        rig.part("near_leg",im,(15,40),"body")
        class Fixture:
            clips = {"idle":(6,30),"death":(6,30)}
            def frame(self,action,i):
                f = Frame(rig,action,i,6)
                f.set("body",angle=18*i if action=="death" else 0)
                return f
            def __call__(self,action,i,attachments=False):
                return self.frame(action,i).elements()
        draw = Fixture()
        draw.rig = rig
        result, = audit_view(draw,["death"])
        self.assertTrue(any(e["kind"]=="semantic_rigid_fall" for e in result["events"]))


class Gates(unittest.TestCase):
    def setUp(self):
        im = Image.new("RGBA",(6,6),"white")
        self.rig = Rig("pigman","pet_pigman_foreman","test",im,{},1)
        for name in ("body","head","near_arm","near_wrist","far_arm","far_wrist",
                     "near_leg","near_foot","far_leg","far_foot","slot_tool","grip","brace"):
            self.rig.part(name,im,(3,3))

    def snapshot(self, action, i=0, hide=()):
        f = Frame(self.rig,action,i,12)
        for part in hide:
            f.hide(part)
        return Snapshot(self.rig,f,f.elements())

    def summary(self, action="chop", **options):
        samples = [self.snapshot(action,i) for i in range(12)]
        metrics = dict(species=self.rig.species,action=action,fps=30,impact_frame=6,
                       endpoint_xy=[(0,0)]*12,endpoint_speed_px_s=[0]*12,
                       endpoint_source=["marker:impact"]*12,hitstop_frames=[7,8],
                       warnings=[],turn_peak_deg_frame=10)
        metrics.update(options)
        return compact(summarize(samples,metrics))

    def test_missing_required_ink_not_optional_equipment(self):
        axe = ("slot_tool","grip","brace")
        for key in ("pet_pigman_foreman", "pet_pigman_shiny", "pet_pigman_base"):
            self.rig.key = key
            for action in ("chop","idle","walk","run","frozen","hit","attack",
                           "sleep_pre","sleep_loop","sleep_pst","death","cast"):
                s = self.snapshot(action, hide=axe)
                required_parts(s)
                needs = action=="chop" or (key != "pet_pigman_base"
                        and action in ("idle","walk","run","frozen","hit","attack"))
                self.assertEqual({e["part_a"] for e in s.events},set(axe) if needs else set())
        s = self.snapshot("idle",hide=("head","near_wrist"))
        required_parts(s)
        self.assertEqual({e["part_a"] for e in s.events}, {"head","near_wrist"})
        self.assertEqual(s.checks["expected_parts"]-s.checks["required_parts"],2)

    def test_missing_or_fallback_tip_does_not_mask_lock_or_hitstop(self):
        points = [(0,0)]*12
        points[0],points[10] = None,(5,0)
        row = self.summary(endpoint_xy=points,hitstop_frames=[])
        self.assertEqual({e["evidence"]["metric"] for e in row["events"]},
                         {"blade_lock","endpoint","hitstop"})
        self.assertEqual(row["checks"]["contact_points"],11)
        self.assertEqual(self.summary(endpoint_source=["ink:head"]*12)["errors"],12)
        self.assertEqual(self.summary(impact_frame=None)["errors"],1)
        self.assertEqual(self.summary("idle", impact_frame=None, endpoint_xy=[None]*12)["errors"],0)
        self.assertEqual(self.summary("work", endpoint_xy=[None]*12)["errors"],0)

    def test_counts_keep_raw_multiplicity_and_cross_action_identity(self):
        row = self.summary()
        e = dict(key=row["key"],view="side",species="pigman",action="chop",frame=4,
                 kind="silhouette_duplicate",part_a="body",part_b="",value=0,limit=.035,
                 severity="warning",loss=1,evidence={"other_action":"walk"})
        row = compact(dict(row, events=[e,e,dict(e,evidence={"other_action":"idle"})]))
        book = aggregate([row])
        self.assertEqual(len(row["events"]),2)
        self.assertEqual(book["counts"]["silhouette_duplicate"],3)
        self.assertEqual(sum(g["findings"] for g in book["species_only"]),3)
        self.assertEqual({g["other_action"] for g in book["species_only"]},{"idle","walk"})
        self.assertTrue(all(g["frames"]==1 for g in book["species_only"]))

    def test_timing_severity_and_actual_frame_are_not_erased(self):
        changes = dict(warnings=["turn arm@1>2","slip arm@1>2","reflection paw@6>7",
                                 "idle reversals tail=7","invalid matrix body@9"],
                       support={"max_px":3},turn_peak_deg_frame=50)
        old = self.summary(**changes)
        events = {e["evidence"]["metric"]:e for e in old["events"]}
        self.assertEqual(len(events),5)
        self.assertEqual(events["turn"]["value"],50)
        self.assertEqual(events["slip"]["value"],.02)
        self.assertEqual(events["idle_reversals"]["value"],7)
        self.assertEqual(events["invalid"]["frame"],9)
        new = self.summary(**dict(changes,turn_peak_deg_frame=178))
        self.assertIn("hard",{c["reason"] for c in regressions(report([old]),report([new]))})

    def test_clock_new_frames_and_required_coverage(self):
        row = self.summary(warnings=["turn arm@1>2"],turn_peak_deg_frame=60)
        old = report([row])
        for field, value in (("count",11),("fps",12),("impact",3)):
            changes = regressions(old,report([dict(row,**{field:value})]))
            self.assertEqual(changes[0]["reason"],"clock")
        shifted = self.summary(warnings=["turn arm@5>6"],turn_peak_deg_frame=60)
        self.assertEqual(regressions(old,report([shifted]))[0]["reason"],"hard")
        lost = dict(row,checks={})
        self.assertEqual(regressions(old,report([lost]))[0]["reason"],"coverage")
        extra = dict(row, checks=dict(row["checks"],supports=17,sockets=91,pairs=81))
        self.assertEqual(regressions(report([extra]),old),[])
        broken = self.summary(hitstop_frames=[7,8,9,10])
        self.assertEqual(regressions(report([broken]),report([self.summary()])),[])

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
