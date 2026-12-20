"""Tier 1 leaderboard. Read the same poses as the native baker; never render a video."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from functools import partial
import gzip
import hashlib
import json
import multiprocessing
from pathlib import Path
import sys

from build_pets import check_take, motion_arguments, motion_options
from motion_report import subjects
from petanim import catalog
from petanim.qa_audit import WEIGHTS, audit_view, compact, signature
from pose_preview import prepare


def identity(row):
    return row["key"],row["view"],row["action"]


def encode(value):
    return json.dumps(value,ensure_ascii=False,allow_nan=False,separators=(",",":"))


def inspect_view(job, inputs, actions, options, details):
    key,view = job
    draw = prepare(key,view,directory=inputs,**options)
    samples = audit_view(draw,actions)
    if details:
        for clip in samples:
            if clip["events"]:
                # Compress per worker so the parent need not hold all events.
                clip["raw"] = gzip.compress(("".join(encode(e)+"\n" for e in clip["events"])).encode(),
                                             compresslevel=3,mtime=0)
    return [compact(c) for c in samples]


def aggregate(rows):
    groups = defaultdict(list)
    families = defaultdict(list)
    checks,counts = Counter(),Counter()
    for r in rows:
        families[r["family"]].append(r)
        checks.update(r["checks"])
        for e in r["events"]:
            groups[r["family"],*signature(e)].append(e)
            counts[e["kind"]] += e["occurrences"]
    shared,isolated = [],[]
    for (family,kind,a,b,metric,other),events in groups.items():
        species = sorted({e["species"] for e in events})
        worst = max(events,key=lambda e:(e["severity"]=="error",e["loss"]))
        affected = {(identity(e),i) for e in events for i in e["frames"]}
        data = dict(family=family,kind=kind,part_a=a,part_b=b,species=species,
                    appearances=len({e["key"] for e in events}),frames=len(affected),
                    findings=sum(e["occurrences"] for e in events),
                    clips=len({identity(e) for e in events}),
                    hard=sum(e["occurrences"] for e in events if e["severity"]=="error"),
                    worst={k:worst[k] for k in ("key","view","action","frame","value","limit","loss")})
        if metric:
            data["metric"] = metric
        if other:
            data["other_action"] = other
        (shared if len(species)>1 else isolated).append(data)
    rank = lambda g: (-g["hard"],-g["frames"],-g["worst"]["loss"],g["family"],g["kind"])
    by_family = {}
    for family,items in families.items():
        by_family[family] = dict(clips=len(items),bad_clips=sum(bool(r["errors"]) for r in items),
                                 hard=sum(r["errors"] for r in items),
                                 score=round(sum(r["score"] for r in items)/len(items),6))
    return dict(appearances=len({r["key"] for r in rows}),species=len({r["species"] for r in rows}),
                clips=len(rows),frames=sum(r["count"] for r in rows),
                findings=sum(r["findings"] for r in rows),hard=sum(r["errors"] for r in rows),
                bad_clips=sum(bool(r["errors"]) for r in rows),checks=dict(checks),counts=dict(counts),
                families=by_family,archetype=sorted(shared,key=rank),species_only=sorted(isolated,key=rank))


def report(rows):
    rows.sort(key=lambda r:(not r["errors"],-r["score"],identity(r)))
    rules = hashlib.sha256()
    source = Path(__file__)
    modules = source.parent/"petanim"
    for p in [source, modules/"metrics.py", modules/"support.py", modules/"catalog.py",
              *sorted(modules.glob("qa_*.py"))]:
        rules.update(p.name.encode())
        rules.update(p.read_bytes())
    return dict(schema=1,rules=rules.hexdigest(),weights=WEIGHTS,
                units="bind px; frames zero-based; ratios in [0,1] for alpha tests",
                **aggregate(rows),ranked=rows)


def summary(book):
    print(f"Tier 1: {book['appearances']} appearances, {book['clips']} clips / {book['frames']} frames; "
          f"{book['bad_clips']} clips with hard failures; {book['hard']} hard findings.")
    for label in ("archetype","species_only"):
        for issue in book[label][:5]:
            print(label,issue["family"] if label=="archetype" else issue["species"][0],
                  issue["kind"],issue["part_a"],issue["part_b"],
                  f"hard={issue['hard']} frames={issue['frames']} clips={issue['clips']}")
    for row in book["ranked"][:8]:
        print("/".join(identity(row)), "loss",row["score"],"hard",row["errors"])


def regressions(before,after):
    if before["rules"] != after["rules"] or before["weights"] != after["weights"]:
        raise ValueError("different rules or weights; rescan both revisions")
    old = {identity(r):r for r in before["ranked"]}
    new = {identity(r):r for r in after["ranked"]}
    if old.keys()!=new.keys() or len(old)!=len(before["ranked"]) or len(new)!=len(after["ranked"]):
        raise ValueError("A/B requires identical sets of appearances, views and actions")
    changes = []
    for key,previous in old.items():
        current = new[key]
        clock = {k: [previous.get(k), current.get(k)] for k in ("count","fps","impact")
                 if current.get(k) != previous.get(k)}
        if clock:
            changes.append(dict(clip=key, reason="clock", fields=clock))
        # Counts for optional layers, particular IK locks or grounded poses
        # legitimately change when the animation is corrected.
        lost = {k: [previous["checks"].get(k,0), current["checks"].get(k,0)]
                for k in ("required_parts","expected_parts","contact_points","blade_lock","hitstop")
                if current["checks"].get(k,0) < previous["checks"].get(k,0)}
        if lost:
            changes.append(dict(clip=key, reason="coverage", fields=lost))
        hard = {signature(e):e for e in previous["events"] if e["severity"]=="error"}
        for e in current["events"]:
            if e["severity"] != "error":
                continue
            last = hard.get(signature(e))
            losses = dict(zip(last["frames"],last["frame_losses"],strict=True)) if last else {}
            if (not last or e["occurrences"] > last["occurrences"] or e["loss"] > last["loss"]+1e-6
                    or any(i not in losses or loss > losses[i]+1e-6
                           for i,loss in zip(e["frames"],e["frame_losses"],strict=True))):
                changes.append(dict(clip=key,reason="hard",event=e))
        if current["score"]>previous["score"]+max(.05,.05*previous["score"]):
            changes.append(dict(clip=key,reason="score",before=previous["score"],after=current["score"]))
    return changes


def failed(book, strict=False, strict_family=None):
    if strict_family and strict_family not in book["families"]:
        raise ValueError(f"strict family not scanned: {strict_family}")
    return bool(book.get("regressions") or strict and book["hard"]
                or strict_family and book["families"][strict_family]["hard"])


def run(args):
    options = motion_options(args)
    selected = subjects(args.keys,args.species or (None if args.keys else "all"))
    actions = args.action.split(",") if args.action!="all" else None
    views = args.view.split(",") if args.view!="all" else None
    if args.take:
        check_take(options["script"].take,[kind for kind,key in selected],actions,views)
    jobs = []
    for kind,key in selected:
        available = catalog.FACING[catalog.author(kind).facings(kind)]
        if views and not set(views)<=available.keys():
            raise ValueError(f"{kind}: unknown facing")
        if actions and not set(actions)<=catalog.timing(kind).keys():
            raise ValueError(f"{kind}: unknown action")
        jobs.extend((key,view) for view in (views or available))
    if not jobs or len(jobs)!=len(set(jobs)) or not 1<=args.jobs<=32:
        raise ValueError("expected non-empty unique subjects and 1..32 workers")
    file = args.out/"defect_leaderboard.json"
    if args.baseline and file.resolve()==args.baseline.resolve():
        raise ValueError("never write over the baseline")
    args.out.mkdir(parents=True,exist_ok=True)
    collect = partial(inspect_view,inputs=args.inputs,actions=actions,options=options,details=args.details)
    rows = []
    pool = None
    if args.jobs>1:
        # Do not inherit pipes to a parent's JS solver.
        pool = ProcessPoolExecutor(max_workers=args.jobs,mp_context=multiprocessing.get_context("spawn"))
    try:
        results = pool.map(collect,jobs) if pool else map(collect,jobs)
        for n, batch in enumerate(results,1):
            rows.extend(batch)
            if n%24==0:
                print(f"QA {n}/{len(jobs)} views",file=sys.stderr,flush=True)
    finally:
        if pool:
            pool.shutdown(cancel_futures=True)
    if args.details:
        with (args.out/"defects.jsonl.gz").open("wb") as sink:
            sink.write(gzip.compress(b"",mtime=0))
            for row in rows:
                sink.write(row.pop("raw",b""))
    book = report(rows)
    if args.baseline:
        changes = regressions(json.loads(args.baseline.read_text()),book)
        book["regressions"] = changes
        print(f"{len(changes)} regressions")
    file.write_text(encode(book)+"\n",encoding="utf8")
    summary(book)
    return int(failed(book, args.strict, getattr(args, "strict_family", None)))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("keys",nargs="*",help="species for base only, or appearance identifiers")
    cli.add_argument("--species",choices=["all",*catalog.FAMILY],help="all appearances of one species")
    cli.add_argument("--inputs",type=Path,help="normalised PNG cache, or use checked-in artwork")
    cli.add_argument("--view",default="all")
    cli.add_argument("--action",default="all")
    cli.add_argument("--jobs",type=int,default=1)
    cli.add_argument("--details",action="store_true",help="retain every finding in defects.jsonl.gz")
    cli.add_argument("--strict",action="store_true",help="fail on any hard violation")
    cli.add_argument("--strict-family",choices=sorted(set(catalog.FAMILY.values())),
                     help="fail on existing hard violations in this family, plus any A/B regression")
    cli.add_argument("--baseline",type=Path,help="fail on new or worse issues, not on existing debt")
    cli.add_argument("--out",type=Path,required=True)
    motion_arguments(cli)
    try:
        return run(cli.parse_args())
    except (ValueError,OSError) as error:
        cli.error(str(error))


if __name__=="__main__":
    raise SystemExit(main())
