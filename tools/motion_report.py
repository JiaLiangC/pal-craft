"""Measure published companion ZIPs without modifying animation assets."""

import argparse
import csv
from io import StringIO
import json
from pathlib import Path
import sys

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_world import ROOT
from petanim import catalog
from petanim.metrics import extremes, measure_clip
from pose_preview import prepare, subjects, views_for


def _range(series):
    bounds = extremes(series)
    return " / ".join(f"{value:.1f}@{index}" for value, index in bounds) if bounds else "N/A"


def _peak(row):
    peak = row["turn_peak_deg_s"]
    if peak is None:
        return "N/A"
    return (f"{peak['value']:.1f} ({row['turn_peak_deg_frame']:.1f}) "
            f"{peak['part']}@{peak['start']}>{peak['end']}")


def markdown(rows):
    columns = ("Asset/view", "Clip N@Hz", "Peak deg/s (deg/f)", "Body Y min/max", "Ink Y min/max",
               "Body cels", "Repeated f", "Impact frame", "Review")
    lines = ["# Pet motion", "", "| " + " | ".join(columns) + " |", "|---" * len(columns) + "|"]
    for row in rows:
        impact = row["impact_frame"]
        values = (f"{row['key']}/{row['view']}", f"{row['action']} {row['count']}@{row['fps']:g}",
                  _peak(row), _range(row["body_y"]), _range(row["centroid_y"]),
                  str(row["body_cels"]), str(len(row["repeated_frames"])),
                  "N/A" if impact is None else f"@{impact} (timing only)", ", ".join(row["warnings"]) or "-")
        lines.append("| " + " | ".join(values) + " |")
    lines.extend(("", "- Frames start at zero; a>b identifies the measured pair. Loop peaks include wrap.",
                  "- Body Y and Ink Y measure alpha centres (+Y down), not physical mass.",
                  "- Repeated f counts identical adjacent exposures, not hitstop. N/A means no evidence."))
    return "\n".join(lines) + "\n"


def json_report(rows):
    units = {"frame": "zero-based", "fps": "frames/s", "body_y": "body ink centre, px down",
             "centroid_y": "non-slot alpha centre, px down", "body_scale_y": "length of local Y axis"}
    return json.dumps({"schema": 2, "units": units, "clips": rows},
                      allow_nan=False, separators=(",", ":")) + "\n"


def csv_report(rows):
    out = StringIO()
    writer = csv.writer(out, lineterminator="\n")
    identity = ("species", "key", "bank", "view", "action", "fps", "count")
    series = ("body_scale_y", "body_y", "centroid_y")
    writer.writerow((*identity, "frame", "body_variant", *series, "repeated", "impact",
                     "peak_deg_s", "turn_part", "turn_start", "turn_end", "joint_reversals", "warnings"))
    for row in rows:
        shared = [row[k] for k in identity]
        peak = row["turn_peak_deg_s"] or {}
        turn = [peak.get(k) for k in ("value", "part", "start", "end")]
        repeated, impact = set(row["repeated_frames"]), row["impact_frame"]
        reversals = json.dumps(row["joint_reversals"], sort_keys=True, separators=(",", ":"))
        for index, variant in enumerate(row["body_variants"]):
            values = (*shared, index, variant, *(row[k][index] for k in series), int(index in repeated),
                      None if impact is None else int(index == impact), *turn,
                      reversals if index == 0 else "", "; ".join(row["warnings"]) if index == 0 else "")
            writer.writerow("null" if value is None else value for value in values)
    return out.getvalue()


def summary(rows):
    lines = [f"Motion: {len(rows)} clips / {sum(r['count'] for r in rows)} frames; "
             f"{sum(bool(r['warnings']) for r in rows)} review."]
    idle = [r for r in rows if r["action"] == "idle"]
    if idle:
        flips = [n for r in idle for n in r["joint_reversals"].values() if n is not None]
        lines.append(f"Idle: {len(idle)} clips; max reversals={max(flips, default='N/A')}")
    # Show one representative per action before additional flagged appearances.
    actions, extra = {}, []
    for row in sorted(rows, key=lambda r: (bool(r["warnings"]), r["turn_peak_deg_frame"] or 0), reverse=True):
        if row["action"] not in actions:
            actions[row["action"]] = row
        elif row["warnings"]:
            extra.append(row)
    selected = [*actions.values(), *extra][:29-len(lines)]
    for row in selected:
        lines.append(f"{row['key']}/{row['view']}/{row['action']}: {row['count']}@{row['fps']:g}; "
                     f"{row['body_cels']} cels, {len(row['repeated_frames'])} repeated; "
                     f"Y={_range(row['centroid_y'])}; review={', '.join(row['warnings'][:2]) or '-'}")
    if len(rows) > len(selected):
        lines.append(f"... {len(rows)-len(selected)} more clips in JSON/CSV")
    return "\n".join(lines) + "\n"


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
    cli.add_argument("--action", help="comma-separated clips or all; Markdown prefers walk/run when present")
    cli.add_argument("--view", default="side", help="side,front,back or all supported views")
    cli.add_argument("--inputs", type=Path, help="optional directory of pc_buddy_*.zip archives")
    formats = {"markdown": markdown, "json": json_report, "csv": csv_report, "summary": summary}
    cli.add_argument("--format", choices=formats, default="markdown")
    cli.add_argument("--out", type=Path, help="output path (default: stdout)")
    args = cli.parse_args(argv)
    try:
        if args.out:
            if args.out.is_symlink() or (args.out.exists() and args.out.stat().st_nlink > 1):
                raise ValueError("reports must not overwrite linked files")
            output = args.out.resolve()
            if output.suffix.lower() == ".zip" or any(output.is_relative_to(ROOT / folder)
                                                       for folder in ("anim", "art_raw", "images", "scripts")):
                raise ValueError("reports must not overwrite mod assets")
        rows = []
        for _, key in subjects(args.keys + args.appearance, args.species):
            for view in _selection(args.view, views_for(key), key):
                draw = prepare(key, view, directory=args.inputs)
                actions = _selection(args.action or "all", draw.clips, key)
                if not args.action and args.format == "markdown":
                    actions = [a for a in ("walk", "run") if a in draw.clips] or actions
                moments = {}
                rows.extend(measure_clip(draw, action, moments) for action in actions)
        report = formats[args.format](rows)
        if args.out:
            args.out.write_text(report, encoding="utf-8")
        else:
            sys.stdout.write(report)
    except (OSError, ValueError) as exc:
        cli.error(str(exc))


if __name__ == "__main__":
    main()
