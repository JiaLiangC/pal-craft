"""Regression checks for browser/baker parity. No renderer, model or client."""
from copy import deepcopy
import json
from math import hypot, isfinite, sin, cos, tau
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from build_motion_tuner import build, PILOT
from petanim.catalog import FAMILIES
from petanim.core import inverse, transform
from petanim.playback import data_for, solve, source_clip
from petanim.script import load_script
from pose_preview import prepare


def matrices(draw,action,i):
    return {p.name:list(m) for p,m in draw.frame(action,i).elements()}


def solved(draw,action,**settings):
    clip, _ = source_clip(draw,action)
    data = data_for(draw,[clip])
    data["presets"] = deepcopy(data["presets"])
    data["presets"]["families"][data["actor"]["family"]].update(settings)
    frames, = solve(data)
    return [{data["parts"][k]["id"]:m for k,*m in row} for row in frames]


class Playback(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.draw = prepare(PILOT)

    def assertMatrix(self, a, b):
        self.assertLess(max(abs(x-y) for x,y in zip(a,b,strict=True)), 1e-8)

    def test_exact_timing_boundaries(self):
        path = Path(__file__).resolve().parent/"petanim"/"solver.js"
        raw = subprocess.check_output(["node","-e", """
          const {phases}=require(process.argv[1]);
          console.log(JSON.stringify([20,24,30].map(n=>phases(n,n/2,{anticipation_frames:12}))));
        """, str(path)], text=True)
        for item,(a,b,c) in zip(json.loads(raw),[(8,2,10),(10,2,12),(12,3,15)],strict=True):
            self.assertEqual(item,dict(anticipation=a,impact=a+b,recovery=c))

    def test_all_families_breathe_at_one_frequency(self):
        for family, kinds in FAMILIES.items():
            draw = self.draw if family=="biped" else prepare(kinds.split()[0])
            rows = solved(draw,"idle")
            self.assertEqual(draw.clips["idle"], (50,30))
            scale = [hypot(*r["body"][2:4]) for r in rows]
            self.assertLessEqual(max(scale),1.04+1e-9)
            self.assertGreaterEqual(min(scale),.96-1e-9)
            self.assertGreater(max(scale)-min(scale),.04)
            a,b = [sum((v-1)*wave(tau*i/50) for i,v in enumerate(scale))/25
                   for wave in (cos,sin)]
            for i, (row, v) in enumerate(zip(rows, scale)):
                self.assertAlmostEqual(v-1, a*cos(tau*i/50)+b*sin(tau*i/50), places=9)
                self.assertEqual(draw.frame("idle",i).frame, i)
                for p in draw.parts:
                    if p["foot"] and p["id"] in row:
                        self.assertMatrix(row[p["id"]],rows[0][p["id"]])

    def test_lag_follows_phase_not_a_second_frequency(self):
        rest = solved(self.draw,"idle",head_lag=0,tail_lag=0)
        delayed = solved(self.draw,"idle")
        for i,row in enumerate(delayed):
            for name,lag in (("body",0),("head",2),("ear",4),("slot_tool",4),("grip",4)):
                self.assertMatrix(row[name], rest[i-lag][name])

    def test_live_controls_change_motion_without_moving_contact(self):
        ref = solved(self.draw,"chop")
        target = self.draw.frame("chop",15).markers["impact"]
        blade = transform(inverse(ref[15]["slot_tool"]),target)
        for param, value in (("f",4),("z",.8),("r",1),("head_lag",0),("tail_lag",0),
                             ("squash_factor",.4),("overshoot_damping",1),("anticipation_frames",10)):
            changed = solved(self.draw,"chop",**{param:value})
            self.assertNotEqual(ref[8:14]+ref[19:25],changed[8:14]+changed[19:25],param)
            for i in (15,16,17):
                self.assertEqual(changed[i], ref[15])
            for i in range(15,21):
                # The haft can rock on the embedded edge after the two-frame stop.
                self.assertMatrix(transform(changed[i]["slot_tool"],blade),target)
        for params in (dict(f=.25,z=.05,r=-3,squash_factor=2,tail_lag=8),
                       dict(f=12,z=3,r=3,head_lag=8,squash_factor=0)):
            for i,row in enumerate(solved(self.draw,"run",**params)):
                for m in row.values():
                    self.assertTrue(all(map(isfinite,m)))
                for foot in ("far_foot","near_foot"):
                    self.assertMatrix(row[foot],matrices(self.draw,"run",i)[foot])

    def test_tuner_input_replays_through_baker(self):
        with TemporaryDirectory() as temp:
            out = Path(temp)/"tuner.html"
            data_path = Path(temp)/"input.json"
            build(out,data_out=data_path,label="</script>test")
            page = out.read_text()
            self.assertNotIn("</script>test",page)
            self.assertNotIn("/*__SOLVER__*/",page)
            data = json.loads(data_path.read_text())
            self.assertNotIn("src",data["parts"][0])
            data["presets"]["families"]["biped"].update(f=2.7,z=.6,squash_factor=.8)
            preset = Path(temp)/"preset.json"
            preset.write_text(json.dumps(data["presets"]))
            replay = prepare(PILOT,script=load_script(preset=preset))
            for clip, frames in zip(data["clips"],solve(data),strict=True):
                for i, row in enumerate(frames):
                    actual = matrices(replay,clip["id"],i)
                    expected = {data["parts"][k]["id"]:m for k,*m in row}
                    self.assertEqual(list(actual),list(expected))
                    for name in expected:
                        self.assertMatrix(actual[name],expected[name])

    def test_invalid_presets_never_reach_encoder(self):
        with TemporaryDirectory() as temp:
            path = Path(temp)/"invalid.json"
            for k,value in (("f",0),("z",False),("head_lag",1.4),("wrong",1),("root_weight",1.01)):
                data = deepcopy(self.draw.director.script.preset)
                data["families"]["canine"][k] = value
                path.write_text(json.dumps(data))
                with self.assertRaises(ValueError):
                    load_script(preset=path)
            path.write_text('{"version":1,"version":1}')
            with self.assertRaisesRegex(ValueError,"duplicate"):
                load_script(preset=path)


if __name__=="__main__":
    unittest.main()
