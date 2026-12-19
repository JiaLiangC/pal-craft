"""Measure authored pet motion in sampler space. No frame rendering or asset writes."""

import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import sys

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from art_pipeline import MANIFESTS
from build_pets import appearances, check_take, motion_arguments, motion_options
from build_world import ROOT
from petanim import catalog
from petanim.compiler import _hull
from petanim.core import FLOOR, transform
from petanim.metrics import (AUDITED, LOOPS, Audit, Peak, Sample, compression, contact, extremes,
                             frame_pairs, geometry as measure_geometry, marker, moment,
                             polar, rotation_peak)
from petanim.support import SupportAudit
from pose_preview import prepare


FOOT = re.compile(r"(?:^|_)(foot|paw|toes|hoof|shoe)\d*(?:_(?:\d+|far|near|left|right))?$")
SOLES = {"rocky": ("peg_",), "leif": ("root_",), "spider_warrior": ("shin_",)}
SPECIAL = {"rook": {"fore", "rear"}, "mole": {"fore", "rear", "far"}, "otter": {"far"}}
CONTACT_BAND = 2.0



@dataclass
class Report:
    key: str
    view: str
    action: str
    count: int
    fps: float
    turn: Peak | None
    body: tuple | None
    ink: tuple | None
    grounded: int | None
    slip: Peak | None
    steady: Peak | None
    dip: Peak | None
    impact: tuple | None
    warnings: list
    parameters: dict


def foot_candidate(kind, name):
    if kind == "rabbit" and name in ("paw", "far_paw"):
        return False  # The illustrated toes on these paws are separate symbols.
    return (FOOT.search(name) is not None or name.startswith(SOLES.get(kind, ()))
            or name in SPECIAL.get(kind, ()))


def support_possible(rig, action):
    if rig.view != "side" or rig.species == "lavae":
        return False
    if catalog.FAMILY.get(rig.species) == "wings":
        return rig.species == "crow" and action != "run"
    return not (rig.species == "penguin" and action in ("run", "slide_in", "slide_out"))


def sample(draw, action, number, moments, soles, warnings, stance=None):
    items = draw(action, number, attachments=True)
    result = measure_geometry(items, moments, number, warnings)
    if stance is not None:
        stance.add(draw.rig, draw.frame(action, number), items, draw.clips[action][1])
    if soles is not None:
        for part, matrix in items:
            name = part.name
            if not foot_candidate(draw.rig.species, name):
                continue
            if name not in soles:
                soles[name] = _hull(part.image)
            if soles[name]:
                bottom = max(transform(matrix, p)[1] for p in soles[name])
                result.feet[name] = bottom, matrix
    hit = draw.clips[action][0]//2
    scheduled = action in ("attack", "work", *catalog.SPELLS) or action in catalog.EXTRAS
    if action == "attack" and draw.rig.species == "butterfly":
        scheduled = False
    if scheduled and hit-1 <= number <= hit+3:
        result.marker = marker(draw.rig, draw.frame(action, number), items)
    return result


def support(samples, soles, cyclic, scale, travel):
    """Estimate stance from height alone. Never discard a large X residual."""
    n = len(samples)
    slip = steady = dip = None
    supported = set()
    for name, hull in sorted((soles or {}).items()):
        visible = {i: s.feet[name] for i, s in enumerate(samples) if name in s.feet}
        if not visible:
            continue
        # A near and far foot can have different illustrated ground planes.
        # Pick ONE material point at deepest contact and track it through the
        # clip. Re-picking the extreme each frame would measure sole rocking.
        lowest, matrix = max(visible.values(), key=lambda item: item[0])
        if lowest < FLOOR - 24:
            continue
        band = [p for p in hull if transform(matrix, p)[1] >= lowest - CONTACT_BAND]
        anchor = tuple(sum(xy)/len(band) for xy in zip(*band))
        planted = {i: transform(m, anchor) for i, (y, m) in visible.items()
                   if y >= lowest - CONTACT_BAND}
        supported.update(planted)
        for i, j in frame_pairs(n, cyclic):
            if i in planted and j in planted:
                # Bind canvas faces left. +X therefore compensates leftward
                # movement of the actor; the final encoder reflects both.
                ax, ay = planted[i]
                bx, by = planted[j]
                error = abs((bx-ax)*scale/150 - travel)
                if slip is None or error > slip.value:
                    slip = Peak(error, name, i, j)
                # Preserve the wide-band peak even when the support point
                # rolls vertically at toe-off. The tighter subset is context,
                # not a filter on X (real IK skids must remain visible).
                if (lowest-min(visible[i][0], visible[j][0]) <= 1 and abs(by-ay) <= 1
                        and (steady is None or error > steady.value)):
                    steady = Peak(error, name, i, j)
            if i not in visible or i in planted or j not in planted:
                continue
            # Only measure compression after an observed touchdown and while
            # the same foot stays loaded. No phase inference across absences.
            start = samples[j].ink_y
            if start is None:
                continue
            for dt in range(1, n):
                k = (j+dt) % n
                if (not cyclic and k < j) or k not in planted or samples[k].ink_y is None:
                    break
                amount = max(0., samples[k].ink_y - start)
                if dip is None or amount > dip.value:
                    dip = Peak(amount, name, j, k)
    return len(supported) or None, slip, steady, dip


def measure(draw, action, *, geometry=None):
    rig = draw.rig
    count, fps = draw.clips[action]
    cyclic = action in LOOPS
    warnings = set()
    moments, soles = geometry if geometry is not None else ({}, {})
    stance = SupportAudit() if action in ("walk", "run") and rig.view == "side" else None
    if stance is not None or not support_possible(rig, action):
        soles = None
    samples = [sample(draw, action, j, moments, soles, warnings, stance) for j in range(count)]
    turn = rotation_peak(samples, fps, cyclic, warnings)
    if stance is not None:
        data = stance.report()
        grounded = data["ground_frames"] if data else None
        slip = steady = None
        if data and data["max_world"] is not None:
            slip = steady = Peak(data["max_world"], data["foot"], data["start"], data["end"])
        dip = compression(samples, data)
    else:
        grounded, slip, steady, dip = support(samples, soles, cyclic, rig.scale, 0)
    impact = contact(samples, count//2, fps)
    if turn and turn.value/fps > 49:
        warnings.add("turn")
    if slip and slip.value > .01:
        warnings.add("slip" if steady and steady.value > .01 else "edge slip")
    if grounded and count > 1 and slip is None:
        warnings.add("isolated contact")
    body = extremes(s.body_y for s in samples)
    ink = extremes(s.ink_y for s in samples)
    parameters = draw.script(action) if hasattr(draw, "script") else {}
    return Report(rig.key, rig.view, action, count, fps, turn, body, ink, grounded, slip,
                  steady, dip, impact, sorted(warnings), parameters)


def _range(bounds):
    return " / ".join(f"{value:.1f}@{index}" for value, index in bounds) if bounds else "N/A"


def _peak(peak, fps=None, precision=1):
    if peak is None:
        return "N/A"
    value = f"{peak.value:.{precision}f}"
    if fps:
        value += f" ({peak.value/fps:.1f})"
    return f"{value} {peak.part}@{peak.start}>{peak.end}"


def _impact(result):
    if result is None:
        return "N/A"
    index, before, after, recoil = result
    bounce = f"{recoil:.1f}" if recoil is not None else "N/A"
    return f"{before:.0f}>{after:.0f} @{index} / {bounce}"


def markdown(reports, show_parameters=False):
    lines = [
        "# Pet motion",
        "",
        "| Asset/view | Clip N@Hz | Peak deg/s (deg/f) | Body Y min/max | Ink Y min/max | "
        "Ground f | Slip wu/f | Dip px | Impact px/s / recoil px | Review |",
        "|---|---|---|---|---|---|---|---|---|---|",
    ]
    parameters = {}
    for r in reports:
        key = f"{r.key}/{r.view}"
        flags = ", ".join(r.warnings) or "-"
        slip = _peak(r.slip, precision=4)
        if r.slip and (not r.steady or r.slip.value-r.steady.value > .0001):
            slip += " / " + _peak(r.steady, precision=4)
        row = (key, f"{r.action} {r.count}@{r.fps:g}", _peak(r.turn, r.fps),
               _range(r.body), _range(r.ink), str(r.grounded or "N/A"),
               slip, _peak(r.dip), _impact(r.impact), flags)
        lines.append("| " + " | ".join(row) + " |")
        if show_parameters and r.parameters:
            label = json.dumps(r.parameters, sort_keys=True, separators=(",", ":"))
            parameters.setdefault(label, []).append(f"{key}/{r.action}")
    lines.extend((
        "",
        "- Zero-based @frame, a>b frame pair (loops include wrap); bind px, Y down. "
        "Polar turn includes tools, not FX. Body = pivot; ink = non-slot alpha area "
        "x |det|, overlaps counted; not physical mass.",
        "- Side walk/run: gait-phase support. Other side clips estimate contact within 2 px of lowest ink "
        "(alpha >=64, within 24 px of ground). Ground f counts distinct frames. "
        "Fixed sole point, peak |dx*scale/150 - speed/Hz|; rolling feet or IK can bias it.",
        "- When different, slip after / is the steady subset (both samples of that foot within "
        "1 px of their low point and same anchor changes Y by at most 1 px).",
        "- Dip = largest ink Y increase from touchdown until that foot lifts. "
        "Impact = marker speeds into/out of mid-frame; recoil = max reverse travel over next 3 frames.",
        "- Review (>49 deg/f or >0.01 wu/f) is advisory. N/A = no evidence, "
        "including flight, belly slides, hidden feet or absent markers.",
    ))
    for params, cases in parameters.items():
        lines.append(f"- {', '.join(cases)}: `{params}`")
    return "\n".join(lines) + "\n"


def subjects(selectors, species=None):
    ids = {item["id"] for filename in MANIFESTS
           for item in json.loads((ROOT/"tools/art"/filename).read_text(encoding="utf-8"))["items"]}
    choices = [(kind, key, name) for kind, key, name in appearances(ids)
               if not species or species == "all" or kind == species]
    if not selectors and species:
        return [(kind, key) for kind, key, _ in choices]
    if not selectors:
        raise ValueError("select an asset, --species or --appearance")
    result = []
    for selector in selectors:
        matches = [(kind, key) for kind, key, name in choices
                   if selector in (key, name) or (selector == kind and name == "pc_buddy_"+kind)]
        if not matches:
            raise ValueError(f"unknown or mismatched pet: {selector}")
        result.extend(matches)
    return list(dict.fromkeys(result))


def _selection(value, choices, label):
    selected = list(choices) if value == "all" else list(dict.fromkeys(value.split(",")))
    for name in selected:
        if name not in choices:
            raise ValueError(f"{label}: {name} not in {', '.join(choices)}")
    return selected


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("keys", nargs="*", help="species (base), pet_* ID or pc_buddy_* bank")
    cli.add_argument("--species", choices=sorted(catalog.FAMILY) + ["all"], help="all forms")
    cli.add_argument("--appearance", action="append", default=[], help="pet_* ID or pc_buddy_* bank")
    cli.add_argument("--action", help="comma-separated clips, or all; default walk,run in Markdown")
    cli.add_argument("--view", default="side", help="side,front,back or all native views")
    cli.add_argument("--inputs", type=Path, help="optional directory of normalized source PNGs")
    motion_arguments(cli)
    cli.add_argument("--format", choices=("markdown", "json", "csv", "summary"), default="markdown")
    cli.add_argument("--out", type=Path, help="output path (default: stdout)")
    args = cli.parse_args(argv)
    try:
        options = motion_options(args)
        rows, audit = [], Audit(actions=None)
        selected = subjects(args.keys + args.appearance, args.species)
        if args.take:
            take = options["script"].take
            if not args.action and args.format == "markdown":
                args.action = take["action"]
            check_take(take, [kind for kind, _ in selected],
                       args.action.split(",") if args.action else None, args.view.split(","))
        banks = {key: name for _, key, name in appearances([key for _, key in selected])}
        for kind, key in selected:
            views = catalog.FACING[catalog.author(kind).facings(kind)]
            for view in _selection(args.view, views, key):
                draw = prepare(key, view, directory=args.inputs, **options)
                geometry = {}, {}
                if args.format == "markdown":
                    for action in _selection(args.action or "walk,run", draw.clips, key):
                        rows.append(measure(draw, action, geometry=geometry))
                    continue
                # Preview rigs default to the base name, even for an evolution.
                draw.rig.name = banks[key]
                actions = (_selection(args.action, draw.clips, key) if args.action
                           else [a for a in draw.clips if a in AUDITED])
                for action in actions:
                    count, fps = draw.clips[action]
                    for i in range(count):
                        elements = draw(action, i, attachments=True)
                        audit.add(draw.rig, draw.frame(action, i), elements, fps)
        if args.format == "markdown":
            report = markdown(rows, show_parameters=bool(options) or len(rows) == 1)
        elif args.format == "summary":
            report = audit.summary() + "\n"
        else:
            report = audit.json() if args.format == "json" else audit.csv()
        if args.out:
            args.out.write_text(report, encoding="utf-8")
        else:
            sys.stdout.write(report)
    except (OSError, ValueError) as exc:
        cli.error(str(exc))


if __name__ == "__main__":
    main()
