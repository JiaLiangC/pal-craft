"""Numerical regression checks for the motion authoring pipeline."""
from math import atan2, degrees, hypot
from pathlib import Path
import sys
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from PIL import Image
from petanim import catalog, woodcut
from petanim.compiler import _hull, quantize, sampler
from petanim.continuity import distance
from petanim.core import Pose, Rig, compose, inverse, joint, transform
from petanim.deform import Ribbon
from petanim.dynamics import foot
from petanim.mechanics import length, sub, view
from pose_preview import image


def angle(a,b):
    return degrees(atan2(b[1]-a[1],b[0]-a[0]))


def turn(a,b):
    return abs((a-b+180)%360-180)


class Mechanics(unittest.TestCase):
    def setUp(self):
        self.im = Image.new("RGBA",(12,12),"white")
        self.rig = Rig("pigman","test","test",self.im,{},1)
        self.rig.part("body",self.im,(4,5))
        self.rig.part("arm",self.im,(6,5),"body")
        self.rig.part("hand",self.im,(9,5),"arm")

    def point(self, got, expect):
        for x,y in zip(got,expect):
            self.assertAlmostEqual(x,y,places=6)

    def test_hierarchy_and_projected_bind(self):
        f = Pose(self.rig)
        f.set("body",2,0,90)
        self.point(f.point("arm",(6,5)),(6,7))
        self.point(compose(f.matrix("body"),inverse(f.matrix("body"))),(1,0,0,1,0,0))
        f.fit("arm",(6,5),(9,5),(18,5),(20,-4))
        self.point(f.point("arm",(6,5)),(18,5))
        self.point(f.point("hand",(9,5)),(20,-4))
        with self.assertRaises(ValueError):
            f.fit("arm",(6,5),(9,5),(1,1),(1,1))

    def test_ik_reach_and_masked_shortest_arc(self):
        f,g = Pose(self.rig),Pose(self.rig)
        self.point(f.ik("arm","hand",(13,5),(6,10)),(6,10))
        self.point(f.ik("arm","hand",(13,5),(26,5)),(13,5))
        f.set("arm",angle=178)
        g.set("arm",angle=-178)
        g.set("body",dx=17)
        f.blend(g,.5,["arm"])
        self.point(f.point("arm",(9,5)),(3,5))
        self.point(f.point("body",(4,5)),(4,5))

    def test_soft_body_shared_edges(self):
        strip = Ribbon(self.rig,"wing",self.im,(0,4,8,12),0,12)
        pose = Pose(self.rig)
        xy = [((0,-2),(0,12)),((4,-2),(4,12)),((8,2),(8,12)),((12,-1),(12,12))]
        strip.deform(pose,xy)
        for name,idx,_ in strip.triangles:
            for i,j in idx:
                self.point(pose.point(name,strip.bind[i][j]),xy[i][j])

    def test_toe_velocity_is_continuous(self):
        for duty in (.335,.51,.57):
            for t in (0,.12,duty):
                travel = 190
                dx,y,_ = foot(t,travel,duty,36)
                self.assertEqual(y,0)
                self.assertAlmostEqual(dx-travel*t,-duty*.5*travel)
                h = 1e-6
                v = (foot(t+h,travel,duty,36)[0]-foot(t-h,travel,duty,36)[0])/(2*h)
                self.assertAlmostEqual(v,travel,places=4)

    def test_quantization(self):
        for i in range(0,360,7):
            m = joint((2,5),19.241,52.06,i,.241,1.38)
            q = quantize(*m)
            for x in (-200,200):
                for y in (-200,200):
                    self.assertLess(max(abs(a-b) for a,b in zip(transform(m,(x,y)),transform(q,(x,y)))),.161)


class Woodcutter(unittest.TestCase):
    def test_loops_bones_and_contact(self):
        poses = [woodcut.solve(frame) for frame in range(30)]
        self.assertEqual(woodcut.solve(30),poses[0])
        for p in poses:
            for side in ("near","far"):
                a,b,c = (p[side+"_"+k] for k in ("shoulder","elbow","hand"))
                self.assertAlmostEqual(length(sub(a,b)),82)
                self.assertAlmostEqual(length(sub(b,c)),81)
                self.assertLess(distance(c,p["knob"],p["eye"]),1e-6)
                self.assertGreater(min(distance(p["skull"],a,b),distance(p["skull"],b,c)),69)
                self.assertEqual(p[side+"_foot"],woodcut.FEET[side])
            self.assertGreater(distance(p["skull"],p["knob"],p["eye"]),70)
        for frame in range(15,21):
            self.assertLess(length(sub(poses[frame]["blade"],poses[15]["blade"])),.001)
        self.assertGreater(poses[10]["root"][0]-poses[15]["root"][0],28)
        self.assertLess(poses[10]["eye"][1],poses[10]["skull"][1])
        for face in ("side","front","back"):
            for key in ("near_arm","near_forearm","far_arm","far_forearm","shaft"):
                a,b = woodcut.LINKS[key]
                path = [angle(view(p[a],face),view(p[b],face)) for p in poses]
                jumps = [turn(t,path[i-1]) for i,t in enumerate(path)]
                self.assertLess(max(jumps),49,(face,key,jumps))
                if key == "near_arm" and face == "side":
                    self.assertLess(jumps[5],22)

    def test_ink_and_carry(self):
        props = {"work_axe":image("prop_work_axe")}
        for key in ("pet_pigman_base","pet_pigman_foreman","pet_pigman_shiny","pet_evo_pigman_moon_pig"):
            draw = sampler("pigman",key,"test",image(key),props,380/480,"side")
            edges = _hull(draw.rig.parts["slot_tool"].image)
            frames = [dict((p.name,m) for p,m in draw("chop",i,attachments=True)) for i in range(30)]
            tip = [min(transform(row["slot_tool"],pt)[0] for pt in edges) for row in frames]
            self.assertGreater(min(tip[:14]),-4,key)
            self.assertLess(tip[15],-40,key)
            self.assertLess(max(tip[15:21])-min(tip[15:21]),3,key)
            for side in ("near","far"):
                soles = [row[side+"_foot"] for row in frames]
                for m in soles:
                    self.assertLess(max(abs(x-y) for x,y in zip(soles[0],m)),1e-5)
            if key in ("pet_pigman_foreman","pet_pigman_shiny"):
                idle = {p.name:m for p,m in draw("idle",0)}
                for k in ("slot_tool","grip","brace","body","head"):
                    self.assertLess(hypot(*sub(idle[k][4:],frames[0][k][4:])),8,k)

    def test_catalog(self):
        catalog.verify(catalog.directions())
        self.assertTrue(set(catalog.SPELLS).isdisjoint(catalog.timing("butterfly")))


if __name__=="__main__":
    unittest.main()
