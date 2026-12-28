"""Run with python3 tools/sim/test_sim.py. No game process or save needed."""
import json

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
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

    def test_continuous_economy_reconciles_all_seasons_including_the_last_partial_one(self):
        long = json.loads(cli("economy", "--days", "1000", "--offline", ".8"))
        short = simulate({"engine": "economy", "offline": .8})
        self.assertEqual(long["horizon"], 1000)
        self.assertEqual(long["days"][:100], short["days"])
        self.assertEqual(len(long["onlineCurve"]), 1000)
        self.assertEqual(long["offTicks"], 1600)
        calendar = json.loads(vanilla.SNAPSHOT.read_text())["seasons"]
        end, stock = 0, 40
        for i, period in enumerate(long["seasons"]):
            season = calendar[i % len(calendar)]
            self.assertEqual(period["season"], season["name"])
            self.assertEqual(period["last"], min(end+season["days"], long["horizon"]))
            self.assertEqual(period["complete"], period["last"] == end+season["days"])
            self.assertEqual(period["first"], end+1)
            self.assertAlmostEqual(period["opening"], stock)
            end = period["last"]
            stock += period["cooked"] - period["foodUsed"] - period["waste"] - period["tributeMeals"]
            self.assertAlmostEqual(stock, period["closing"])
            self.assertAlmostEqual(stock, long["days"][end-1]["meals"])
            self.assertAlmostEqual(period["offered"], period["received"] + period["storageLimited"] + period["haulLimited"])
        self.assertEqual(end, 1000)
        # 14 years of 70 days plus a complete autumn. Day 100 is inside winter.
        self.assertTrue(long["seasons"][-1]["complete"])
        self.assertEqual(long["seasons"][-1]["season"], "autumn")
        tail = short["seasons"][-1]
        self.assertFalse(tail["complete"])
        self.assertEqual((tail["season"], tail["first"], tail["last"]), ("winter", 91, 100))
        self.assertAlmostEqual(tail["closing"], long["days"][99]["meals"])
        self.assertAlmostEqual(tail["opening"]+tail["cooked"],
                               tail["closing"]+tail["waste"]+tail["foodUsed"]+tail["tributeMeals"])
        self.assertAlmostEqual(sum(s["received"] for s in long["seasons"]), long["gross"])
        for bad in (0, 1.5, 1001):
            with self.assertRaises(ValueError):
                simulate({"engine":"economy", "days":bad})

    def test_economy_reports_shortages_and_shared_freight_without_creating_stock(self):
        cfg = {"engine":"economy", "days":10, "offline":0, "initial":{"meatballs":0}}
        empty = simulate(cfg)
        self.assertEqual((empty["firstShort"], empty["shortHalves"], empty["longestShort"]), (1,20,20))
        self.assertEqual(empty["mealLimits"]["unfed"], 20)
        full = simulate({"engine":"economy", "days":1, "capacity":40, "offline":0,
                         "initial":{"produce":40}, "rates":{"haul":0}})
        self.assertEqual(full["flow"]["received"], 0)
        self.assertGreater(full["flow"]["storageLimited"], 0)
        self.assertGreater(full["flow"]["haulLimited"], 0)

    def test_attack_windows_and_simultaneous_synergy(self):
        pet = dict(species="firehound", form="ash_hound", gear="pc_void_fang",
                   traits=["glutton", "tough_claws"], skills=["void_raid", "despair_hammer", "firestorm"])
        for period, counts in ((.4, (150, 15)), (2, (30, 3)), (6, (10, 1)),
                               (5.999999, (11, 2)), (60, (1, 1))):
            result = simulate(dict(boss="deerclops", runs=1, pets=[pet],
                                   overrides={"tuning": {"COMPANION_ATTACK_PERIOD": period}}))
            hero, pal = result["actors"]
            self.assertEqual((hero["fixedAttacks"], hero["fixedBurstAttacks"]), (150, 15))
            self.assertEqual((pal["fixedAttacks"], pal["fixedBurstAttacks"]), counts)
            # Owner combos and the periodic tick compete for the same direct
            # attack. Neither timing jitter nor attack speed adds a free cast.
            self.assertEqual(pal["fixedCasts"], {"void_raid": 4, "despair_hammer": 3, "firestorm": 3})

    def test_supply_and_effective_healing(self):
        bee = {"species": "bee", "form": "holy_honey_healer",
               "skills": ["life_bloom", "honey_aid", "shadow_curtain"]}
        cfg = dict(runs=4, seed=42, boss="dragonfly", dodge=.7, pets=[bee],
                   supplyMode="auto", honey=8, supplyLimit=6)
        full = simulate(cfg)
        self.assertGreater(full["honeyHealing"], 0)
        self.assertGreater(full["actors"][1]["overheal"], 0)
        self.assertEqual(len(full["samples"]), cfg["runs"])
        self.assertAlmostEqual(full["healing"], sum(a["healing"] for a in full["actors"]))
        self.assertAlmostEqual(full["healing"], sum(a["received"] for a in full["actors"]))
        self.assertEqual(full["supply"]["totalUsed"], sum(s["used"] for s in full["samples"]))
        for row in full["samples"]:
            self.assertEqual(row["logged"], row["used"])
            self.assertEqual(row["used"]+row["left"], cfg["honey"])
            self.assertLessEqual(row["honeyHealing"], row["healing"])
            self.assertEqual(row["used"] > 0, row["honeyHealing"] > 0)
        empty = simulate(dict(cfg, honey=0))
        self.assertGreater(empty["healing"], 0)
        for opts in ({"supplyMode": "off"}, {"honeyReserve": 8}, {"supplyLimit": 0}):
            protected = simulate(dict(cfg, **opts))
            self.assertEqual(protected["supply"]["totalUsed"], 0)
            self.assertEqual(protected["honeyHealing"], 0)
            self.assertEqual(protected["actors"], empty["actors"])
        self.assertEqual(full["sustain"], empty["sustain"])
        healthy = simulate(dict(cfg, dodge=1, aoeExposure=0))
        self.assertEqual(healthy["supply"]["totalUsed"], 0)
        self.assertEqual(healthy["healing"], 0)
        manual = json.loads(cli("combat", "--runs", "1", "--boss", "deerclops", "--armor", "none",
                                "--dodge", "0", "--pets", json.dumps([bee]), "--supply-mode", "manual",
                                "--honey", "8", "--honey-reserve", "1", "--supply-limit", "6"))
        self.assertEqual(manual["samples"][0]["used"], 2)
        self.assertEqual(manual["samples"][0]["honeyHealing"], 15)
        for opts in ({"honey": 2.5}, {"supplyMode": "wrong"}, {"supplyLimit": 21}, {"honeyReserve": -1}):
            with self.assertRaises(ValueError):
                simulate(dict(cfg, **opts))

    def test_control_and_survival_are_not_damage(self):
        def run(boss, *pets):
            return simulate(dict(runs=2, boss=boss, pets=list(pets)))

        web = {"species": "spider_warrior", "form": "web_sentry", "skills": ["web_ambush"]}
        one, two = run("dragonfly", web), run("dragonfly", web, web)
        self.assertGreater(one["control"]["slowSeconds"], 0)
        self.assertLessEqual(two["control"]["slowCoverage"], 1)
        self.assertEqual(one["fixedControl"]["slowSeconds"], two["fixedControl"]["slowSeconds"])
        goat = {"species": "lightninggoat", "skills": ["thunder_interrupt"]}
        self.assertGreater(run("hound", goat)["fixedControl"]["interrupts"], 0)
        self.assertEqual(run("deerclops", goat)["fixedControl"]["interrupts"], 0)
        tank = {"species": "beefalo", "form": "iron_horn_guard", "skills": ["horn_intercept"]}
        defense = run("dragonfly", tank)
        self.assertGreater(defense["control"]["tauntHits"], 0)
        self.assertEqual(defense["control"]["tauntHits"], defense["actors"][1]["intercepts"])
        self.assertEqual(defense["fixedControl"]["tauntHits"], 0)
        bee = {"species": "bee", "form": "holy_honey_healer"}
        plain = run("dragonfly", bee)
        healed = run("dragonfly", dict(bee, skills=["life_bloom", "honey_aid", "shadow_curtain"]))
        self.assertEqual(plain["sustain"], healed["sustain"])
        self.assertGreater(healed["heroSurvival"], plain["heroSurvival"])
        self.assertEqual(healed["petSurvival"], healed["actors"][1]["survival"])
        self.assertEqual(healed["heroSurvival"], sum(r["heroAlive"] for r in healed["samples"]) / 2)
        self.assertNotIn("petSurvival", run("deerclops"))

    def test_career_budget(self):
        job = json.loads(cli("economy", "--offset", "15"))["jobs"]["chop"]
        self.assertEqual(job["aptitude"]["production"], 180)
        self.assertEqual(job["aptitude"]["applied_offset"], 10)
        changed = simulate(dict(engine="economy", forms={"chop": "moon_pig"},
                                offsets={"chop": 15}))["jobs"]["chop"]
        self.assertEqual(changed["aptitude"]["production"], 75)
        self.assertLess(changed["speed"], job["speed"])
        pets = [{"species": "firehound", "form": form, "skills": ["void_raid"],
                 "gear": "pc_void_fang", "offset": -5}
                for form in ("hearth_chef", "ash_hound")]
        pets.append({"species": "butterfly", "gear": "pc_void_fang", "skills": ["void_raid"]})
        result = simulate(dict(runs=1, pets=pets))
        chef, fighter, butterfly = result["actors"][1:]
        self.assertGreater(chef["dps"], 0)
        self.assertLess(chef["dps"], fighter["dps"])
        self.assertEqual(chef["aptitude"]["combat"], 55)
        self.assertEqual(fighter["aptitude"]["combat"], 175)
        self.assertEqual(butterfly["dps"], 0)
        override = {"aptitude": {"hearth_chef": {"production": 50, "combat": 150}}}
        boosted = simulate(dict(runs=1, pets=pets, overrides=override))
        self.assertGreater(boosted["actors"][1]["dps"], chef["dps"])
        for invalid in ({"offset": 21}, {"offset": 1.5},
                        {"overrides": {"aptitude": {"pigman": {"production": 190, "combat": 40}}}},
                        {"overrides": {"aptitude": {"butterfly": {"production": 160, "combat": 40}}}}):
            with self.assertRaises(ValueError):
                simulate(dict(runs=1, **invalid))

    def test_first_camp_replaces_aging_meals_without_free_food(self):
        for offline in (0, .8, 1):
            cfg = dict(engine="economy", level=1, offline=offline)
            camp = simulate(cfg)
            self.assertEqual(camp["missing"], 0)
            self.assertGreater(camp["days"][10]["meals"], 0)
            empty = simulate(dict(cfg, meatPerDay=0))
            self.assertEqual(empty["cooked"], 0)
            self.assertGreater(empty["missing"], 0)

    def test_kitchen_clock_and_input_limits(self):
        staff = dict(chop=0, harvest=0, kindle=1, mine=0, apiary=0, haul=0)
        cfg = dict(engine="economy", staff=staff, offline=0, capacity=5000, mealTarget=5000,
                   initial={"produce": 4000, "meatballs": 20}, rates={"kindle": 8}, meatPerDay=100)
        chef = simulate(cfg)
        fighter = simulate(dict(cfg, forms={"kindle": "ash_hound"}))
        for result in (chef, fighter):
            task = result["jobs"]["kindle"]
            self.assertAlmostEqual(task["baseClock"], 1 + .2 * task["base"])
            self.assertAlmostEqual(task["clock"], 1 + .2 * task["speed"])
            self.assertAlmostEqual(task["throughput"], task["clock"] / 1.2)
            self.assertLess(task["clock"] / task["baseClock"], task["speed"] / task["base"])
        self.assertGreater(chef["cooked"], fighter["cooked"])
        self.assertEqual(chef["cooked"], 1000)
        self.assertEqual(fighter["cooked"], 800)
        self.assertEqual(simulate(dict(cfg, meatPerDay=0))["cooked"], 0)
        self.assertEqual(simulate(dict(cfg, meatPerDay=2))["cooked"], 200)
        self.assertEqual(simulate(dict(cfg, initial={"meatballs": 20, "produce": 9}))["cooked"], 3)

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
        catalog = simulate({"engine": "catalog"})
        self.assertEqual(lint["grid"]["branches"], 44)
        self.assertEqual(lint["grid"]["tested"], (27*2+44*2)*14*len(catalog["skills"])*24)
        self.assertLessEqual(lint["grid"]["peak"], 2.8 + 1e-9)
        duty = lint["duty"]
        self.assertEqual((duty["protect"], duty["workers"], duty["workingHits"]), (26, 25, 0))
        for row in duty["rows"]:
            eligible = row["species"] != "butterfly"
            self.assertEqual(row["damage"] > 0, eligible)
            self.assertEqual(row["skillHits"] > 0, eligible)
            self.assertEqual(row.get("farmDamage", 0), 0)
        self.assertLess(duty["pressure"]["hearth_chef"]["dps"], duty["pressure"]["ash_hound"]["dps"])
        for build in duty["pressure"].values():
            self.assertLessEqual(build["sustain"], 2.3)
            self.assertLessEqual(build["burst"], 2.8)
        self.assertFalse(any(item["status"] != "PASS" for item in lint["checks"]
                             if item["name"].startswith("同级倍率 / ")))
        self.assertGreater(lint["grid"]["hits"], 0)
        self.assertEqual(len(lint["checks"]), sum(lint["summary"].values()))
        temp = tempfile.TemporaryDirectory(dir=HERE)
        self.addCleanup(temp.cleanup)
        dist = Path(temp.name)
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
