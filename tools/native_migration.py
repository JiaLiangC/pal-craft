"""Build review-only motion and part orders. Never mount or compile an outfit."""
import argparse
from collections import Counter
from hashlib import sha256
import json
import math
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from PIL import Image

from art_workflow import ALTERNATE_REFERENCES, HEAD_PROBES, native_gaps, write_json
from native_catalog import DST, ROOT, WORK, artwork, skin_name, species
from vanilla_skin import animations, ident


# Explicit SG contact candidates, not game damage or skill clocks. The spider's
# leap is not the ordinary spider's atk (F25), nor the monkey's throw (F14).
PILOTS = {
    "spider_warrior": dict(attack=("warrior_atk", 19), hat=(0,2),
                           marker="眼群上方蛛丝编带与双叶", branches={
                               "web_sentry":"织网伏兵 · 核对头相与腹纹分层",
                               "void_spider":"虚空织网蛛 · 核对虚空纹与张口"}),
    "shadow_monkey": dict(attack=("atk", 17), hat=(0,2),
                          marker="眉上编箍与耳侧双叶", branches={
                              "void_monkey":"虚空影猴 · 核对头箍和曲尾分层"}),
    "rocky": dict(attack=("atk", 25), hat=(0,1,2),
                  marker="斜绕头甲的编绳与甲缝双叶", branches={
                      "rock_miner":"破岩矿工 · 核对钳与甲缝",
                      "rock_guard":"岩盾卫士 · 核对收壳时藏饰",
                      "enlightened_lobster":"启迪晶虾 · 核对月晶与甲片"}),
}
EXTRA = {
    "spider_warrior": {"cast":"taunt", "guard":"evade"},
    "shadow_monkey": {"work":"interact", "haul":"walk_loop", "cast":"taunt", "guard":"taunt"},
    "rocky": {"work":"rocklick_loop", "mine":"atk", "haul":"walk_loop", "guard":"hide", "cast":"taunt"},
}
STATES = ("hit","sleep_pre","sleep_loop","sleep_pst","frozen","frozen_loop_pst","death")
ARCHIVE = ROOT/"art_raw"


def runtime():
    query = """
package.path = "scripts/?.lua;./?.lua;" .. package.path
local species, talents = require("palcraft/species"), require("palcraft/talents")
local assets, clocks = require("palcraft/motion_assets"), require("palcraft/motion_catalog")
local out = {}
for _,id in ipairs(species.Ordered) do
    local d = species.Get(id)
    out[id] = { assets = assets.ForSpecies(d), clocks = clocks[id], roles = d.work_roles,
                sg = d.native_stategraph, can_fight = d.can_fight, talent = talents.Get(id).branches }
end
io.write(require("tools/sim/json").encode(out))
"""
    return json.loads(subprocess.check_output([os.environ.get("LUA","lua"),"-e",query],cwd=ROOT))


def check_hat(sid, archives, dst):
    """Measure slot use before any project hide policy. No track transforms are exported."""
    total, hidden, mirrored = Counter(), Counter(), Counter()
    partial = set()
    for src in archives:
        for clip, mask, _, frames in animations(dst/"data/anim"/(src+".zip"), bank_name=species()[sid]["bank"]):
            for _, layers in frames:
                slots = [r for r in layers if r[0] == ident("swap_hat")]
                if not slots:
                    partial.add(clip)
                    continue
                if len(slots) != 1 or slots[0][2] != ident("hat"):
                    raise ValueError(f"{sid}/{clip}/{mask}: inspect conflicting hat tracks")
                _, i, _, a,b,c,d,*_ = slots[0]
                total[i] += 1
                if a*d-b*c < 0:
                    mirrored[i] += 1
                if a*d-b*c == 0:
                    hidden[i] += 1
    if sorted(total) != list(PILOTS[sid]["hat"]):
        raise ValueError(f"{sid}: native hat index set changed: {sorted(total)}")
    return dict(layer="hat", slot="swap_hat", partial_or_absent=sorted(partial),
                cells=[dict(index=i, hold=1, refs=total[i], mirrored=mirrored[i],
                            singular=hidden[i]) for i in sorted(total)])


def plan(sid, current, dst):
    d = species()[sid]
    data = native_gaps(sid,dst,current["assets"])
    clips = data["tracks"]
    archives = sorted({r["archive"] for rows in clips.values() for r in rows})
    pilot = PILOTS.get(sid)
    barriers = ["art_review","motion_review","world_ui_review"]
    if data["native_preloaded"]:
        raise ValueError(f"{sid}: already preloaded, use the live outfit workflow")
    if pilot and set(pilot["branches"]) != {f["id"] for f in d["forms"]}:
        raise ValueError(f"{sid}: changed evolution roster")
    alternates = {}
    for label, reference in ALTERNATE_REFERENCES.get(sid,{}).items():
        alt = native_gaps(sid,dst,current["assets"],reference)
        alternates[label] = {k:alt[k] for k in ("bank","build","missing_indices","records")}
    if any(any(ref["missing_indices"].values()) for ref in [data,*alternates.values()]):
        barriers.append("unresolved_build_indices")
    targets = {**d["moves"], **{k:k for k in STATES}, **WORK.get(sid,{}), **EXTRA.get(sid,{})}
    for key in current["clocks"]:
        if key not in ("signature","facings"):
            targets.setdefault(key,None)
    routes = {}
    for intent, physical in sorted(targets.items()):
        clock = current["clocks"].get(intent,{})
        row = dict(clock={k:clock[k] for k in ("frames","fps","impact","speed") if k in clock})
        if sid == "spider_warrior" and intent == "work":
            row.update(status="no_production_role")
        elif intent == "attack" and data["attack_status"] != "candidate":
            row.update(status=data["attack_status"], rejected_hint=physical)
            if current["can_fight"]:
                barriers.append("attack_semantics")
        elif physical not in clips:
            row.update(status="unresolved", hint=physical)
        else:
            tracks = clips[physical]
            stock = intent in STATES or intent in ("idle","walk","run","attack")
            row.update(status="candidate", clip=physical, level="L0" if stock else "L1",
                       tracks=[{k:r[k] for k in ("mask","frames","fps","archive")} for r in tracks])
            if pilot and intent in ("idle","walk","run","attack"):
                for r in tracks:
                    slot = r["probes"]["swap_hat"]
                    if slot["referenced"] != r["frames"]:
                        raise ValueError(f"{sid}/{physical}: required hat slot incomplete")
            if pilot and intent == "attack":
                name, contact = pilot["attack"]
                if physical != name or any(r["frames"] <= contact for r in tracks):
                    raise ValueError(f"{sid}: attack changed; recheck {current['sg']}")
                row["visual_contact"] = contact
            if intent in ("walk","run"):
                stem = physical.removesuffix("_loop")
                if sid=="grassgekko" and intent=="run":
                    row["enter"] = "walk_pre"
                elif stem+"_pre" in clips:
                    row["enter"] = stem+"_pre"
                for suffix in ("_pst","_post"):
                    if stem+suffix in clips:
                        row["leave"] = stem+suffix
                        break
        routes[intent] = row
    looks = {}
    for form in [{"id":"base"}, *d["forms"]]:
        branch = form["id"]
        label = None if branch == "base" else branch
        master = ARCHIVE/"pets"/(artwork(sid,label)+".png")
        if not master.is_file() or label and branch not in current["talent"]:
            raise ValueError(f"{sid}/{branch}: missing project identity or branch grant")
        looks[branch] = dict(skin=skin_name(sid,label), form=form, grant=current["talent"].get(branch),
                             project_reference=master.relative_to(ARCHIVE).as_posix(),
                             reference_sha256=sha256(master.read_bytes()).hexdigest(),
                             inherits="base" if label else None,
                             review=(pilot["branches"][branch] if label else pilot["marker"]) if pilot else "head_anchor_review")
    if any(route["status"]=="unresolved" for route in routes.values()):
        barriers.append("unresolved_routes")
    info = dict(species=sid, enabled=False, blockers=barriers, current=current["assets"],
                bank=data["bank"], build=data["build"], sg=current["sg"], roles=current["roles"],
                native_dependencies=sorted(set(archives+[data["build"]])), declared=d["assets"],
                forms=looks, routes=routes, slots=data["records"], missing_indices=data["missing_indices"],
                alternates=alternates)
    if pilot:
        info["mount"] = check_hat(sid,archives,dst)
    else:
        info["blockers"].append("mount_not_approved")
    info["fingerprint"] = sha256(json.dumps(info,sort_keys=True).encode()).hexdigest()
    return info


def review_proposal(path, info):
    """Validate project-authored stacked pieces only; emit no image or runtime package."""
    proposal = json.loads(path.read_text())
    if (set(proposal) != {"fingerprint","forms"} or proposal["fingerprint"] != info["fingerprint"]
            or "mount" not in info):
        raise ValueError("Unregistered or stale attachment proposal")
    expected = {str(c["index"]) for c in info["mount"]["cells"]}
    if set(proposal["forms"]) != set(info["forms"]):
        raise ValueError("Every declared form must explicitly inherit or replace the hat")
    result = {}
    for form, cells in proposal["forms"].items():
        if form != "base" and cells == "inherit":
            result[form] = "base"
            continue
        if not isinstance(cells,dict) or set(cells) != expected:
            raise ValueError(f"{form}: missing or extra hat indices")
        result[form] = {}
        for index, cell in cells.items():
            if set(cell) != {"center","width","layers"} or not cell["layers"]:
                raise ValueError("One uniform width, one center, and ordered RGBA layers required")
            cx,cy = cell["center"]
            if not all(type(v) in (float,int) and math.isfinite(v) for v in (cx,cy,cell["width"])) or cell["width"] <= 0:
                raise ValueError("Invalid attachment geometry")
            canvas = None
            for layer in cell["layers"]:
                if set(layer) != {"file","sha256","rect"} or not all(type(v) is int for v in layer["rect"]):
                    raise ValueError("Use registered files and unmodified, integer source rectangles")
                image = (ARCHIVE/layer["file"]).resolve()
                if (not image.is_relative_to(ARCHIVE/"pets_hd") or image.suffix != ".png"
                        or sha256(image.read_bytes()).hexdigest() != layer["sha256"]):
                    raise ValueError("Require a registered project parts sheet")
                with Image.open(image) as sheet:
                    x,y,r,b = layer["rect"]
                    if sheet.format != "PNG" or sheet.mode != "RGBA" or not (0 <= x < r <= sheet.width and 0 <= y < b <= sheet.height):
                        raise ValueError("Expected an in-bounds RGBA cell")
                    part = sheet.crop((x,y,r,b))
                    if not part.getchannel("A").getbbox() or canvas and part.size != canvas.size:
                        raise ValueError("Empty or mismatched layers; never stretch to fit")
                    if canvas is None:
                        canvas = Image.new("RGBA",part.size)
                    canvas.alpha_composite(part)
            x,y,r,b = canvas.getchannel("A").getbbox()
            if min(x,y,canvas.width-r,canvas.height-b) < 1:
                raise ValueError(f"{form}/{index}: missing transparent gutter")
            result[form][index] = dict(center=[cx,cy],width=cell["width"],
                                       height=cell["width"]*canvas.height/canvas.width,
                                       rgba_sha256=sha256(canvas.tobytes()).hexdigest())
    return result


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--species", choices=sorted(HEAD_PROBES))
    cli.add_argument("--dst",type=Path,default=DST)
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--proposal",type=Path,help="one registered candidate, reviewed in memory only")
    args = cli.parse_args()
    out = args.out.resolve()
    if out.exists() or (ROOT/".tmp").is_symlink() or (ROOT/".tmp") not in out.parents:
        cli.error("Use a new .tmp/ directory, never a live path")
    if args.proposal and args.species not in PILOTS:
        cli.error("A proposal requires one pilot species")
    current = runtime()
    out.parent.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp)/"plans"
        stage.mkdir()
        for key in ([args.species] if args.species else HEAD_PROBES):
            info = plan(key,current[key],args.dst)
            if args.proposal:
                info["review_only"] = review_proposal(args.proposal,info)
            write_json(stage/(key+".json"),info)
            if "mount" in info and not args.proposal:
                blank = {str(c["index"]):dict(center=[None,None],width=None,layers=[])
                         for c in info["mount"]["cells"]}
                write_json(stage/(key+".proposal.json"),dict(fingerprint=info["fingerprint"],
                           forms={form:blank for form in info["forms"]}))
            print(key, len(info["forms"]), "forms, blocked:", ",".join(info["blockers"]))
        stage.rename(out)


if __name__ == "__main__":
    main()
