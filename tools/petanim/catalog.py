"""Clip and facing contracts shared by the build tools and master state graph."""
from pathlib import Path
import argparse

ROOT = Path(__file__).resolve().parents[2]
RUNTIME = ROOT / "scripts/palcraft/motion_catalog.lua"

FAMILIES = {
    "biped": "pigman bunnyman shadow_monkey",
    "herd": "beefalo lightninggoat",
    "canine": "hound firehound icehound frostfirehound catcoon",
    "wings": "bee butterfly moonmoth crow cave_bat",
    "heavy": "rook rocky spider_warrior leif",
    "birds": "tallbird penguin",
    "burrow": "rabbit mole otter",
    "wild": "grassgekko lavae saladmander",
}
FAMILY = {kind: family for family, kinds in FAMILIES.items() for kind in kinds.split()}
EXTRAS = {
    "chop": {"pigman", "rook"},
    "mine": {"rocky", "mole"},
    "pick": {"rabbit", "catcoon", "saladmander", "crow", "otter", "tallbird", "bunnyman"},
    "dig": {"grassgekko", "butterfly"},
    "tend": {"moonmoth", "bunnyman", "leif", "butterfly", "grassgekko"},
    "haul": {"beefalo", "pigman", "lightninggoat", "shadow_monkey"},
    "fish": {"otter"},
}
FACING = {2: {"side": 5}, 4: {"side": 5, "front": 8, "back": 2},
          6: {"side": 5, "front": 192, "back": 48}}
SPELLS = ("cast", "guard")
LOOPS = frozenset(("idle", "walk", "run", "sleep_loop", "work", "fish_wait",
                   "chop", "mine", "pick", "tend", "dig", "haul"))
BRIDGES = {"penguin": {"run": ("slide_in","slide_out")}}
MARKERS = ((5, "windup"), (12, "impact"), (18, "recover"))
NATIVE_HOUNDS = frozenset(("hound", "firehound", "icehound", "frostfirehound"))
# Incremental clips have their own clocks, separate from locomotion.
SIGNATURES = {
    "pigman": dict(clip="sig_cleave", frames=32, fps=40, source="chop",
                   markers=((6, "windup"), (16, "impact"), (24, "recover")),
                   skills=("combo_slam", "despair_hammer")),
    "beefalo": dict(clip="sig_charge", frames=32, fps=40, source="attack",
                    markers=((6, "windup"), (16, "impact"), (24, "recover")),
                    skills=("horn_intercept", "combo_slam", "lunar_stomp")),
    "rook": dict(clip="sig_charge", frames=32, fps=40, source="attack",
                 markers=((6, "windup"), (16, "impact"), (24, "recover")),
                 skills=("instinct_strike", "horn_intercept", "combo_slam", "despair_hammer", "lunar_stomp")),
    "spider_warrior": dict(clip="sig_pounce", frames=28, fps=40, source="attack",
                          markers=((5, "windup"), (13, "impact"), (21, "recover")),
                          skills=("web_ambush", "instinct_strike", "shadow_fang", "abyss_devour")),
    "lightninggoat": dict(clip="sig_volt", frames=28, fps=40, source="attack",
                         markers=((6, "windup"), (14, "impact"), (21, "recover")),
                         skills=("thunder_interrupt", "thunder_descent", "horn_intercept", "instinct_strike")),
    "leif": dict(clip="sig_slam", frames=32, fps=40, source="attack",
                 markers=((7, "windup"), (16, "impact"), (24, "recover")),
                 skills=("instinct_strike", "lunar_stomp", "combo_slam", "despair_hammer")),
    "lavae": dict(clip="sig_flare", frames=28, fps=40, source="attack",
                  markers=((5, "windup"), (13, "impact"), (21, "recover")),
                  skills=("firestorm", "flame_combo", "instinct_strike")),
}
SIGNATURE_FORMS = {"pigman": "forest_foreman", "beefalo": "caravan_leader"}


def variant_facings(kind):
    """Direction masks in the frozen variant banks, not the live native rig."""
    if kind in ("shadow_monkey", "lightninggoat"):
        return 6
    if kind in ("pigman", "bunnyman", "catcoon", "spider_warrior", "leif"):
        return 4
    return 2


def directions():
    return dict.fromkeys(FAMILY, 2)


def speed(kind, clip):
    return 3 if kind in ("rocky","leif") else (2 if clip == "walk" else 6)


def has_contact(kind, action):
    if kind == "butterfly" and action == "attack":
        return False
    return action in EXTRAS or action in ("attack", "work") + SPELLS


def timing(kind):
    family = FAMILY[kind]
    big = kind == "beefalo"
    fast = family in ("canine", "wings")
    clips = {
        "idle": (50, 30),
        "walk": (36 if big else 24, 30),
        "run": (24 if big else 18, 30),
        "work": (30, 30), "attack": (20 if fast else 24, 30),
        "sleep_pre": (12, 20), "sleep_loop": (15, 8), "sleep_pst": (12, 20),
        "hit": (8, 24), "death": (15, 24), "frozen": (1, 30),
    }
    for job, species in EXTRAS.items():
        if kind in species:
            clips[job] = (30, 30)
    if kind in EXTRAS["fish"]:
        clips["fish_wait"] = (24,12)
    if kind != "butterfly":
        clips.update({name: (24, 30) for name in SPELLS})
    for phases in BRIDGES.get(kind,{}).values():
        for phase in phases:
            clips[phase] = (7,30)
    return clips


def runtime_timing(kind):
    """Painted base clips can have a different clock from the frozen variants."""
    clips = timing(kind)
    if kind == "pigman":
        clips.update(idle=(24, 30), run=(16, 30))
    return clips


def render(facings):
    markers = ", ".join(f'{{frame={tick},id="{event}"}}' for tick,event in MARKERS)
    rows = ["-- Generated by tools/petanim/catalog.py. Impact frames are zero-based.",
            "local markers = { " + markers + " }", "return {"]
    for kind in sorted(FAMILY):
        faces = facings[kind]
        if faces not in FACING:
            raise ValueError(f"invalid direction count: {kind}")
        fields = [f"facings={faces}"]
        for clip, (length, fps) in runtime_timing(kind).items():
            if clip not in EXTRAS and clip not in ("walk", "run", "attack", "work") + SPELLS:
                continue
            assert fps == 30
            detail = [f"frames={length}"]
            if clip in ("walk", "run"):
                detail.append(f"speed={speed(kind,clip)}")
                bridge = BRIDGES.get(kind,{}).get(clip)
                if bridge:
                    detail.append(f'enter="{bridge[0]}",leave="{bridge[1]}"')
            if clip in EXTRAS or clip in ("attack", "work") + SPELLS:
                detail.append(f"impact={length // 2}")
            if clip in SPELLS:
                detail.append("markers=markers")
            if clip == "fish":
                detail.append('prepare="fish_wait"')
            fields.append(clip + "={" + ",".join(detail) + "}")
        if kind in SIGNATURES and kind not in NATIVE_HOUNDS:
            sig = SIGNATURES[kind]
            marks = ",".join(f'{{frame={tick},id="{event}"}}' for tick,event in sig["markers"])
            fields.append(sig["clip"] + "={frames=" + str(sig["frames"]) + ",fps=40,impact="
                          + str(sig["markers"][1][0]) + ",markers={" + marks + "}}")
            skills = ",".join(f'{skill}=true' for skill in sig["skills"])
            banks = (f'banks={{pc_buddy_{kind}=true,pc_buddy_{kind}_{SIGNATURE_FORMS[kind]}=true}},'
                     if kind in SIGNATURE_FORMS else '')
            fields.append(f'signature={{bank="pc_buddy_{kind}",' + banks + f'clip="{sig["clip"]}",skills={{' + skills + "}}")
        rows.append("    " + kind + " = { " + ", ".join(fields) + " },")
    return "\n".join(rows + ["}", ""])


def verify(facings):
    if not RUNTIME.exists() or RUNTIME.read_text() != render(facings):
        raise ValueError("Motion catalog stale; run python3 tools/petanim/catalog.py --write")


if __name__ == "__main__":
    import sys
    sys.path.insert(0, str(ROOT / "tools"))
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--write", action="store_true")
    args = cli.parse_args()
    views = directions()
    if args.write:
        RUNTIME.write_text(render(views))
    verify(views)
