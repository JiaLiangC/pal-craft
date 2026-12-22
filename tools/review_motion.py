"""Tier 3: validate human A/B judgements or prepare an optional offline Vision batch."""
import argparse
from base64 import b64encode
import hashlib
import json
from pathlib import Path
import sys

if __package__:
    sys.path.insert(0,str(Path(__file__).resolve().parent))

from petanim.catalog import FAMILY


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON field: {key!r}")
        result[key] = value
    return result


def _invalid_number(value):
    raise ValueError(f"invalid nonfinite JSON number: {value}")


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique,
                          parse_constant=_invalid_number)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error


SCHEMA = read_json(Path(__file__).parent/"petanim/scripts/visual_review.schema.json")
AXES = SCHEMA["$defs"]["grade"]["required"]


def subject(key):
    if key=="pet_frostfire_hound":
        return "frostfirehound"
    for species in sorted(FAMILY,key=len,reverse=True):
        if key in ("pet_"+species,"pet_"+species+"_base") or key.startswith(
                ("pet_evo_"+species+"_", "pet_"+species+"_")):
            return species
    raise ValueError("unknown appearance: "+key)


def validate(row, board):
    """Apply the fixed schema without requiring jsonschema, then check evidence."""
    if not isinstance(row,dict) or set(row)!=set(SCHEMA["required"]):
        raise ValueError("bad visual review fields")
    if (row["species"]!=subject(board["key"]) or any(row[k]!=board[k] for k in ("key","view","action"))
            or row["view"] not in SCHEMA["properties"]["view"]["enum"]):
        raise ValueError("wrong board identity")
    for side in ("before","after"):
        grades = row[side]
        if (not isinstance(grades,dict) or set(grades)!=set(AXES)
                or any(type(n) is not int or not 1<=n<=5 for n in grades.values())):
            raise ValueError("each rubric score must be an integer in 1..5")
    obs = row["observations"]
    if not isinstance(obs,list) or not obs:
        raise ValueError("review must cite specific exposures")
    seen = set()
    for note in obs:
        if (not isinstance(note,dict) or set(note)!={"side","axis","frame","part","reason"}
                or note["side"] not in ("before","after") or note["axis"] not in AXES
                or type(note["frame"]) is not int or note["frame"] not in board["frames"]
                or any(not isinstance(note[k],str) or not note[k].strip() for k in ("part","reason"))):
            raise ValueError("expected a displayed frame, side, part, criterion and reason")
        seen.add((note["side"],note["axis"]))
    worse = [k for k in AXES if row["after"][k]<row["before"][k]]
    if any(("after",k) not in seen for k in worse):
        raise ValueError("each regression must cite a frame and part on side B")
    return worse


def request(folder,board,model):
    """Emit standard JSONL only. No networking, credentials or auto-scoring."""
    content = []
    for layer in ("clean","heat"):
        name = board[layer]
        if Path(name).name!=name or not name.endswith(".webp"):
            raise ValueError("use a board file name, not a URL or external path")
        data = (folder/name).read_bytes()
        content.append(dict(type="image_url",image_url=dict(
            url="data:image/webp;base64,"+b64encode(data).decode("ascii"))))
    identity = {k:board[k] for k in ("key","view","action","frames")}
    identity["species"] = subject(board["key"])
    prompt = ("Compare A on left to B on right at matching exposures. The first sheet shows art, "
              "the second marks head intersections in red, the ink centroid in cyan, and visible "
              "head-layer motion in gold. Do not infer joint pivots, foot locks or hit timing. "
              "Score each criterion 1-5, 1 unusable, 3 needs work, 5 convincing. Cite labelled frames "
              "and parts, especially each decline on B. Do not infer unshown events. "
              + json.dumps(identity))
    content.insert(0,dict(type="text",text=prompt))
    body = dict(model=model,messages=[dict(role="user",content=content)],
                response_format={"type":"json_schema","json_schema":{
                    "name":"motion_review","strict":True,"schema":SCHEMA}})
    return dict(custom_id=hashlib.sha256(board["clean"].encode()).hexdigest()[:24],
                method="POST",url="/v1/chat/completions",body=body)


def evaluate(boards,reviews):
    index = {(b["key"],b["view"],b["action"]):b for b in boards}
    if len(index)!=len(boards) or not boards:
        raise ValueError("empty or duplicate A/B boards")
    failed = []
    for r in reviews:
        key = (r["key"],r["view"],r["action"])
        if key not in index:
            raise ValueError(f"unexpected or duplicate review: {key}")
        declines = validate(r,index.pop(key))
        if declines or min(r["after"].values())<3:
            failed.append(dict(clip=key,regressed=declines,low=min(r["after"].values())))
    if index:
        raise ValueError(f"{len(index)} unreviewed comparisons")
    return failed


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("boards",type=Path,help="A/B boards directory with index.json")
    mode = cli.add_mutually_exclusive_group(required=True)
    mode.add_argument("--reviews",type=Path,help="local JSON array scored against the rubric")
    mode.add_argument("--batch",type=Path,help="prepare (never submit) a Vision batch JSONL")
    mode.add_argument("--responses",type=Path,help="previous JSONL batch output")
    cli.add_argument("--model",help="vision model identifier, required for --batch")
    a = cli.parse_args()
    try:
        boards = read_json(a.boards/"index.json")
        if not boards or not all("previous_errors" in b for b in boards):
            raise ValueError("expected side-by-side A/B comparisons")
        if a.batch:
            if not a.model:
                raise ValueError("specify --model for batch export")
            with a.batch.open("x",encoding="utf8") as out:
                for board in boards:
                    out.write(json.dumps(request(a.boards,board,a.model))+"\n")
            return 0
        if a.responses:
            rows = []
            with a.responses.open(encoding="utf8") as results:
                for line in results:
                    item = json.loads(line)
                    rows.append(json.loads(item["response"]["body"]["choices"][0]["message"]["content"]))
        else:
            rows = read_json(a.reviews)
        failed = evaluate(boards,rows)
        print(json.dumps(dict(reviews=len(rows),failures=failed),ensure_ascii=False))
        return int(bool(failed))
    except (ValueError,TypeError,KeyError,OSError,IndexError) as exc:
        cli.error(str(exc))


if __name__=="__main__":
    raise SystemExit(main())
