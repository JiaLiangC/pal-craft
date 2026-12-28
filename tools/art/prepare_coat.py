"""Stage a single approved skin work order for the Pal-Craft art director. No API calls."""
import argparse
from hashlib import sha256
import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "art_raw"


def prepare(brief, out):
    if brief.get("approved") or brief.get("level") != "L0":
        raise ValueError("Requires a new L0 work order, not a released recipe")
    if brief["model"] != "gpt-image-2.6-sunburst" or brief["quality"] != "high":
        raise ValueError("Use the approved identity model and quality")
    out.mkdir(parents=True, exist_ok=False)
    refs = []
    for ref in brief["refs"]:
        source = (ART / ref["file"]).resolve()
        if not source.is_relative_to(ART.resolve()) or sha256(source.read_bytes()).hexdigest() != ref["sha256"]:
            raise ValueError(f"Unapproved or changed reference: {source.name}")
        if "cell" in ref:
            cols, rows = ref["grid"]
            x, y = ref["cell"] % cols, ref["cell"] // cols
            with Image.open(source) as sheet:
                if not 0 <= y < rows or sheet.width % cols or sheet.height % rows:
                    raise ValueError(f"Bad reference grid: {source}")
                w, h = sheet.width // cols, sheet.height // rows
                tile = sheet.crop((x*w,y*h,(x+1)*w,(y+1)*h))
                source = out / f"reference-{len(refs)+1}.png"
                tile.save(source)
        refs.append(str(source))
    item = {k:brief[k] for k in ("id","model","size","quality","complexity","prompt")}
    item.update(out="candidate.png", refs=refs, trim=False, square=False,
                background="transparent", output_format="png")
    (out / "manifest.json").write_text(json.dumps({"items":[item]},indent=2)+"\n")
    (out / "order.json").write_text(json.dumps(brief,indent=2)+"\n")
    print(f"{brief['id']}: {len(refs)} locked references, {len(brief['cells'])} plates, {out}")


def register(brief, out):
    """Isolate connected drawings before packing; cells need not be perfectly centred."""
    review = brief["registration"]
    raw = out / "candidate.png"
    if sha256(raw.read_bytes()).hexdigest() != review["candidate_sha256"]:
        raise ValueError("The reviewed sheet has changed")
    cols, rows = brief["grid"]
    if len(brief["cells"]) != cols*rows or len(review["bounds"]) != cols*rows:
        raise ValueError("Missing registration for a cell")
    sheet = Image.new("RGBA", (cols*512, rows*512))
    with Image.open(raw) as source:
        if source.mode != "RGBA" or list(source.size) != review["size"]:
            raise ValueError("Wrong sheet format or resolution")
        for i,(name, box) in enumerate(zip(brief["cells"], review["bounds"], strict=True)):
            cell = source.crop(box)
            mask = cell.getchannel("A").point(lambda a: a if a >= 24 else 0)
            cut = review.get("exclude", {}).get(name)
            if cut:
                region = Image.new("L", cell.size, 255)
                ImageDraw.Draw(region).polygon([(round(x*cell.width/100),round(y*cell.height/100))
                                               for x,y in cut],fill=0)
                mask = ImageChops.multiply(mask,region)
            cell.putalpha(mask)
            if not mask.getbbox():
                raise ValueError(f"Empty piece: {name}")
            cell = cell.crop(mask.getbbox())
            cell.thumbnail((456,456), Image.Resampling.LANCZOS)
            sheet.paste(cell, (512*(i%cols)+(512-cell.width)//2,512*(i//cols)+(512-cell.height)//2))
    target = out / "beefalo_coat.png"
    with target.open("xb") as handle:
        sheet.save(handle, format="PNG", optimize=True)
    print(f"{target} sha256={sha256(target.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("order", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument("--register", action="store_true", help="register the reviewed candidate locally only")
    args = cli.parse_args()
    out = args.output.resolve()
    if out.is_relative_to(ROOT) and not out.is_relative_to(ROOT/".tmp"):
        cli.error("Never overwrite an approved source")
    (register if args.register else prepare)(json.loads(args.order.read_text()), out)
