"""Extract a small, reproducible numeric projection of a trusted local DST build."""
import argparse
import hashlib
import json
import re
import subprocess
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SNAPSHOT = HERE / "dst_vanilla_snapshot.json"
DST = Path("/home/jialiang/.steam/debian-installation/steamapps/common/Don't Starve Together/data/databundles/scripts.zip")
TIERS = [
    "deerclops moose antlion bearger",
    "dragonfly beequeen klaus daywalker2 malbatross crabking sharkboi",
    "daywalker stalker_atrium shadowthrall_hands shadowthrall_wings shadowthrall_horns worm_boss",
    "alterguardian_phase1 alterguardian_phase2 alterguardian_phase3 mutateddeerclops mutatedbearger mutatedwarg lunarthrall_plant",
]
# Shared prefabs, indirect attacks and alternative states without a uniform key.
SPECIAL = {
    "antlion": ("ANTLION_HEALTH", "SANDSPIKE.DAMAGE.MED", "ANTLION_MAX_ATTACK_PERIOD"),
    "daywalker2": ("DAYWALKER_HEALTH", "DAYWALKER_DAMAGE", "DAYWALKER2_ATTACK_PERIOD.min"),
    "daywalker": ("DAYWALKER_HEALTH", "DAYWALKER_DAMAGE", "DAYWALKER_ATTACK_PERIOD.min"),
    "stalker_atrium": ("STALKER_ATRIUM_HEALTH", "STALKER_DAMAGE", "STALKER_ATRIUM_ATTACK_PERIOD"),
    "mutatedwarg": ("MUTATED_WARG_HEALTH", "WARG_DAMAGE", "WARG_ATTACKPERIOD"),
    "worm_boss": ("WORM_BOSS_HEALTH", "WORM_BOSS_DAMAGE", "combat.default"),
    "alterguardian_phase1": ("ALTERGUARDIAN_PHASE1_HEALTH", "ALTERGUARDIAN_PHASE1_AOEDAMAGE", "ALTERGUARDIAN_PHASE1_ATTACK_PERIOD"),
    **{p.lower(): (p+"_STARTHEALTH", p+"_DAMAGE", p+"_ATTACK_PERIOD")
       for p in ("ALTERGUARDIAN_PHASE2", "ALTERGUARDIAN_PHASE3")},
}
FOODS = "meatballs bonestew perogies baconeggs honeyham dragonpie taffy".split()


def extract(path=DST):
    hashes = {}
    archive = zipfile.ZipFile(path)

    def read(name):
        raw = archive.read(f"scripts/{name}.lua")
        hashes[name] = hashlib.sha256(raw).hexdigest()
        return raw.decode()

    constants = "\n".join(re.findall(r"^(?:FRAMES|ENTITY_POPIN_RADIUS|ENTITY_POPOUT_RADIUS) = .*",
                                     read("constants"), re.M))
    script = """
package.preload.techtree=function() return {Create=function(a)return a end} end
PI=math.pi; RADIANS=180/PI; DEGREES=PI/180
STRINGS={WET_PREFIX={},UI={COOKBOOK={}}}
FOODTYPE=setmetatable({}, {__index=function(_,k)return k end})
""" + constants + "\n" + read("tuning") + "\nlocal foods=(function()\n" + read("preparedfoods") + """
end)()
local function emit(k,v,depth)
    if type(v)=="number" then print(k,v)
    elseif type(v)=="table" and depth<4 then
        for i,x in pairs(v) do emit(k.."."..i,x,depth+1) end
    end
end
for k,v in pairs(TUNING) do emit(k,v,0) end
emit("foods",foods,0)
"""
    result = subprocess.run(["lua5.1", "-"], input=script, text=True, stdout=subprocess.PIPE, check=True)
    t = {k: float(v) for k, v in re.findall(r"^([.\w]+)\t([0-9.eE+-]+)$", result.stdout, re.M)}
    t["combat.default"] = float(re.search(r"self.min_attack_period = (\d+)", read("components/combat"))[1])
    absorb = re.search(r"damage = (\(math.sqrt[^\r\n]+)", read("components/planarentity"))[1]
    day = t["TOTAL_DAY_TIME"]
    bosses, mobs = {}, {}
    for tier, names in enumerate(["spider hound", *TIERS]):
        for name in names.split():
            prefab = name.removeprefix("mutated").removesuffix("_atrium")
            source = read("prefabs/"+prefab)
            if name == "antlion":
                source += "\n" + read("prefabs/sand_spike")
            prefix = name.upper().replace("MUTATED", "MUTATED_")
            keys = SPECIAL.get(name, tuple(prefix+s for s in ("_HEALTH", "_DAMAGE", "_ATTACK_PERIOD")))
            hp, damage, period = (t[k] for k in keys)
            if min(hp, damage, period) <= 0 or keys[0] not in source:
                raise ValueError(f"Check prefab bindings for {name}")
            def field(s, default=0):
                return t.get(prefix+"_"+s, default)
            pct = re.search(r"^\s*[\w.]+\.playerdamagepercent\s*=\s*(?:TUNING\.)?([\w.]+)", source, re.M)
            player = (t[pct[1]] if pct[1] in t else float(pct[1])) if pct else 1
            radius = field("AOE_RANGE", field("AOERANGE"))
            scale = field("AOE_SCALE", 1)
            area = re.search(r"SetAreaDamage\(([\d.]+),\s*([\d.]+)\)", source)
            if area:
                radius, scale = float(area[1]), float(area[2])
            if name == "stalker_atrium":
                radius, scale = t["STALKER_AOE_RANGE"], t["STALKER_AOE_SCALE"]
            if name == "worm_boss":
                radius = float(re.search(r"THORNS_AOE_RADIUS = (\d+)", source)[1])
            planar = field("PLANAR_DAMAGE")
            (bosses if tier else mobs)[name] = dict(
                tier=tier, prefab=prefab, keys=list(keys), hp=hp, maxHp=field("MAXHEALTH", hp),
                soldierShield="inst.components.health.redirect = nodmgshielded" in source,
                damage=damage, period=period, player=player, planar=planar,
                defense=field("PLANAR_DEF"), planarEntity='AddComponent("planarentity")' in source and planar > 0,
                reduction=1-field("DAMAGE_TAKEN_MULT", 1), aoe=radius, scale=scale,
                aoePeriod=period if radius else None,
                faction=("lunar" if tier == 4 else "shadow" if tier == 3 else None),
                phases={k: v for k, v in t.items() if k.startswith(prefix+"_")
                        and re.search("DAMAGE|PERIOD|SHIELD|HEALTH|AOE|RADIUS|ENRAGE", k)})
    foods = {}
    for name in FOODS:
        f = {k: t[f"foods.{name}.{k}"] for k in ("health", "hunger", "sanity", "perishtime", "cooktime")}
        f["days"] = f.pop("perishtime") / day
        foods[name] = f
    berry = re.search(r"\bberries = MakeVegStats\(([^{}]*)", read("prefabs/veggies"))[1]
    h, hp, life, sanity = [x.strip().removeprefix("TUNING.") for x in berry.split(",")[5:9]]
    foods["berries_cooked"] = dict(hunger=t[h], health=t[hp], days=t[life]/day, sanity=t.get(sanity, 0))
    weapons, armor, recipes = {}, {}, {}
    for name in "hambat nightsword glasscutter ruins_bat staff_lunarplant sword_lunarplant voidcloth_scythe".split():
        key = name.upper()+("." if name == "glasscutter" else "_")
        dmg = (float(re.search(r"weapon:SetDamage\((\d+)\)", read("prefabs/"+name))[1])
               if name == "staff_lunarplant" else t[key+"DAMAGE"])
        weapons[name] = dict(damage=dmg, planar=t.get(key+"PLANAR_DAMAGE", 0), uses=t[key+"USES"],
                             vsShadow=t.get(key+"VS_SHADOW_BONUS", t.get(key+"DAMAGE_VS_SHADOW_BONUS", 1)))
    for name in ("voidcloth_scythe", "sword_lunarplant"):
        src = read("prefabs/"+name)
        faction, key = re.search(r'AddBonus\("(lunar|shadow)_aligned", inst, TUNING\.(\w+)\)', src).groups()
        weapons[name]["vs"+faction.title()] = t[key]
    ham = read("prefabs/hambat")
    del weapons["hambat"]["uses"]
    weapons["hambat"].update(perish=t[re.search(r"SetPerishTime\(TUNING\.(\w+)\)", ham)[1]],
                             minimum=t["HAMBAT_MIN_DAMAGE_MODIFIER"])
    weapons["none"] = dict(damage=t["UNARMED_DAMAGE"], planar=0)
    for name, key in zip("armorwood footballhat ruinshat armor_dreadstone armor_lunarplant".split(),
                         "ARMORWOOD ARMOR_FOOTBALLHAT ARMOR_RUINSHAT ARMORDREADSTONE ARMOR_LUNARPLANT".split()):
        armor[name] = dict(durability=t[key], reduction=t[key+"_ABSORPTION"], defense=t.get(key+"_PLANAR_DEF", 0))
    armor["none"] = dict(durability=0, reduction=0, defense=0)
    for name, cost in re.findall(r'Recipe2\("(\w+)",\s*\{([^}]+)\}', read("recipes")):
        if name in armor or name in weapons or name in ("boards", "cutstone", "cookpot", "rope"):
            recipes[name] = {i: float(n) for i, n in re.findall(r'Ingredient\("(\w+)",\s*(\d+)', cost)}
    heroes = {}
    for name, key in dict(wilson=None, wolfgang="WOLFGANG_ATTACKMULT_MIGHTY_MAX", wendy="WENDY_DAMAGE_MULT",
                          wathgrithr="WATHGRITHR_DAMAGE_MULT", wanda="WANDA_REGULAR_DAMAGE_NORMAL").items():
        hp = t["WANDA_OLDAGER"]/t["OLDAGE_HEALTH_SCALE"] if name == "wanda" else t[name.upper()+"_HEALTH"]
        heroes[name] = dict(hp=hp, multiplier=t[key] if key else 1, hunger=t.get(name.upper()+"_HUNGER_RATE", t["WILSON_HUNGER_RATE"])/t["WILSON_HUNGER_RATE"],
                            reduction=t.get(name.upper()+"_ABSORPTION", 0))
    archive.close()
    return dict(sources=hashes, bosses=bosses, mobs=mobs, foods=foods, weapons=weapons, armor=armor,
                heroes=heroes, recipes=recipes, day=day, attackPeriod=t["WILSON_ATTACK_PERIOD"],
                planarFormula=absorb, seasons=[dict(name=k.lower(), days=t[k+"_LENGTH"], decay=t.get("PERISH_"+k+"_MULT", 1))
                                              for k in ("AUTUMN", "WINTER", "SPRING", "SUMMER")],
                resources={k: v for k, v in t.items() if k.startswith(("EVERGREEN_GROW_TIME", "SAPLING_REGROW",
                         "BERRY_REGROW", "ROCK_FRUIT_REGROW", "TREE_ROCK_REGROWTH", "WILSON_HUNGER_RATE", "WANDA_SHADOW_DAMAGE"))})


def main(path=DST):
    if not path.is_file():
        print("DST archive unavailable, using checked-in snapshot")
        data = json.loads(SNAPSHOT.read_text())
    else:
        data = extract(path)
        SNAPSHOT.write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True)+"\n")
    print(len(data["bosses"]), "bosses,", len(data["sources"]), "source scripts")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--zip", type=Path, default=DST)
    main(parser.parse_args().zip)
