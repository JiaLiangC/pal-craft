"""Run with python3 tools/sim/test_sim.py. No game process or save needed."""
import json

import subprocess
import sys
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import extract_dst_vanilla as vanilla
from run_sim import HERE, simulate


def cli(*args):
    return subprocess.check_output([sys.executable, HERE/"run_sim.py", *args], text=True)


class Simulation(unittest.TestCase):
    def test_snapshot(self):
        data = json.loads(vanilla.SNAPSHOT.read_text())
        if vanilla.DST.is_file():
            self.assertEqual(data, vanilla.extract())
        self.assertIn("using checked-in snapshot", cli("extract", "--zip", HERE/"absent.zip"))
        self.assertEqual(len(data["bosses"]), 24)
        for row in data["bosses"].values():
            self.assertGreater(min(row["hp"], row["period"], row["damage"]), 0)
        self.assertEqual(data["heroes"]["wolfgang"]["multiplier"], 2)
        self.assertEqual(data["bosses"]["antlion"]["player"], .5)
        self.assertEqual(data["recipes"]["armorwood"]["log"], 8)
        self.assertEqual(data["foods"]["meatballs"]["hunger"], 62.5)
        self.assertGreater(data["weapons"]["hambat"]["perish"], 0)

    def test_combat(self):
        base = json.loads(cli("combat", "--runs", "3"))
        self.assertEqual(len(base["actors"]), 4)
        self.assertAlmostEqual(sum(r["share"] for r in base["actors"]), 1)
        for overrides in [{"species": {"pigman": {"damage": 45}}},
                          {"gear": {"pc_void_fang": {"planar_damage": 0}}},
                          {"skills": {"void_raid": {"power": 0.4}}},
                          {"tuning": {"COMPANION_ATTACK_PERIOD": 3}}]:
            result = simulate({"runs": 3, "overrides": overrides})
            self.assertNotEqual(base["curve"], result["curve"])
            self.assertNotEqual(base["dps"], result["dps"])
        self.assertEqual(base, simulate({"runs": 3}))
        solo = simulate({"runs": 1, "pets": [], "boss": "deerclops", "dodge": 1})
        self.assertEqual(len(solo["actors"]), 1)
        self.assertEqual(solo["actors"][0]["share"], 1)
        self.assertEqual(solo["winRate"], 1)

    def test_economy(self):
        for ratio in (0, .5, .8):
            e = json.loads(cli("economy", "--offline", str(ratio)))
            self.assertEqual(len(e["days"]), 100)
            self.assertEqual(e["offTicks"], 200*ratio)
            self.assertLessEqual(e["peakWeek"], 3)
            self.assertLessEqual(e["regens"], 10+3*e["repairs"])
            self.assertEqual(len(set(day["season"] for day in e["days"])), 4)
            self.assertTrue(all(day["meals"] >= 0 for day in e["days"]))
            if ratio:
                self.assertLess(e["delta"], 0)
            else:
                self.assertEqual(e["delta"], 0)
        young = {"engine": "economy", "petLevel": 1}
        changed = simulate({**young, "overrides": {"district": {"golden_forestry": {"loading_speed": 0}}}})
        self.assertNotEqual(changed["efficiency"], simulate(young)["efficiency"])
        stress = simulate({"engine": "economy", "meatPerDay": 0, "initial": {"nightmarefuel": 0}})
        self.assertEqual(stress["repairs"], 0)
        self.assertEqual(stress["cooked"], 0)

    def test_first_camp_replaces_aging_meals_without_free_food(self):
        for offline in (0, .8, 1):
            cfg = dict(engine="economy", level=1, offline=offline)
            camp = simulate(cfg)
            self.assertEqual(camp["missing"], 0)
            self.assertGreater(camp["days"][10]["meals"], 0)
            empty = simulate(dict(cfg, meatPerDay=0))
            self.assertEqual(empty["cooked"], 0)
            self.assertGreater(empty["missing"], 0)

    def test_offline_staff_and_rate(self):
        def output(n, rate, offline=1, haul=0, **options):
            staff = dict(chop=n, harvest=0, kindle=0, mine=0, apiary=0, haul=haul)
            return simulate(dict(engine="economy", offline=offline, staff=staff,
                                 rates={"chop": rate}, tribute=False, **options))["days"][0]["gross"]

        one = output(1, 1)
        self.assertGreater(one, 0)
        self.assertAlmostEqual(one, .85 * output(1, 1, 0))
        self.assertAlmostEqual(output(1, 100), 100 * one)
        self.assertAlmostEqual(output(4, 100), 400 * one)
        self.assertAlmostEqual(output(4, 100, .5), .925 * output(4, 100, 0))
        equipped = output(1, 1, petLevel=1)
        self.assertLess(output(1, 1, petLevel=1, overrides={"gear": {"pc_precision_gear": {"work": 1}}}), equipped)
        self.assertGreater(output(1, 1, haul=1, petLevel=1), equipped)

    def test_capture(self):
        data = json.loads(cli("montecarlo"))
        self.assertEqual(len(data["rows"]), 27)
        self.assertEqual(len(data["balls"]), 6)
        self.assertEqual(data["samples"], 10000)
        for row in data["rows"]:
            for cell in row["cells"]:
                self.assertLess(abs(cell["rate"]-cell["chance"]), .03)
                if row["species"] == "frostfirehound":
                    self.assertEqual(cell["rate"], 0)
        h = data["breeding"]["hybrid"]
        self.assertEqual(sum(h["histogram"]), 10000)
        self.assertEqual(h["pity"], 10)
        self.assertTrue(6.3 < h["attempts"] < 6.8)
        self.assertEqual(data["breeding"]["gem"]["attempts"], 1)
        self.assertAlmostEqual(data["breeding"]["advancedShiny"]["probability"], .05)
        boost = simulate({"engine": "montecarlo", "night": True, "fed": True, "samples": 100})
        self.assertNotEqual(data["rows"][0]["cells"][0]["chance"], boost["rows"][0]["cells"][0]["chance"])

    def test_report(self):
        lint = json.loads(cli("lint"))
        self.assertEqual(lint["grid"]["tested"], 27*4*14*38*24)
        self.assertGreater(lint["grid"]["hits"], 0)
        self.assertEqual(len(lint["checks"]), sum(lint["summary"].values()))
        dist = HERE/"dist"
        cli("all", "--out", dist)
        self.assertEqual(json.loads((dist/"sim_data.json").read_text())["lint"], lint)
        self.assertIn("蓝图 §16", (dist/"report.md").read_text())
        for file in ("index.html", "app.js", "style.css"):
            self.assertEqual((dist/file).read_bytes(), (HERE/"web"/file).read_bytes())
        self.assertIn("echarts", (dist/"app.js").read_text())
        self.assertIn("app.js", (dist/"index.html").read_text())

    def test_http(self):
        with subprocess.Popen([sys.executable, HERE/"serve.py", "--port", "0"],
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as server:
            try:
                base = server.stdout.readline().strip()
                def post(name, payload):
                    request = Request(base+"/api/"+name, json.dumps(payload).encode(),
                                      {"Content-Type": "application/json"})
                    with urlopen(request, timeout=25) as response:
                        self.assertEqual(response.status, 200)
                        return json.load(response)
                self.assertIn("curve", post("simulate", {"engine": "combat", "runs": 1}))
                with self.assertRaises(HTTPError) as error:
                    post("simulate", {"engine": "unknown"})
                self.assertEqual(error.exception.code, 400)
                dif = post("patch", {"species": {"pigman": {"damage": 31}},
                                     "gear": {"pc_void_fang": {"planar_damage": 14}},
                                     "skills": {"void_raid": {"power": 2}},
                                     "district": {"golden_forestry": {"loading_speed": .5}},
                                     "tuning": {"COMPANION_ATTACK_PERIOD": 3}})["diff"]
                self.assertIn("species.lua", dif)
                subprocess.run(["git", "apply", "--check"], cwd=HERE.parents[1],
                               text=True, input=dif, check=True)
            finally:
                server.terminate()


if __name__ == "__main__":
    unittest.main(verbosity=2)
