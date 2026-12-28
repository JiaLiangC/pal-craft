"""Separate visible RGBA pixels and reassemble the same pose, without redrawing."""
import argparse
from io import BytesIO
import json
from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[4]


sys.path.insert(0, str(ROOT / "tools"))
from layer_cut import cut_source, partition


def plate(cells):
    # One common camera, including the isolated parts. Never fit parts independently.
    columns = min(4, len(cells))
    rows = (len(cells) + columns - 1) // columns
    fontpath = Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    font = ImageFont.truetype(str(fontpath), 14) if fontpath.exists() else ImageFont.load_default()
    box = cells[0][1].getbbox()
    scale = min(228/(box[2]-box[0]), 182/(box[3]-box[1]))
    size = tuple(max(1, round(d*scale)) for d in (box[2]-box[0], box[3]-box[1]))
    board = Image.new("RGB", (columns*248, rows*224), "#e8dbc1")
    draw = ImageDraw.Draw(board)
    for i, (label, img) in enumerate(cells):
        x, y = (i%columns)*248, (i//columns)*224
        draw.rectangle((x, y, x+247, y+28), fill="#234740" if i < 2 else "#65412e")
        draw.text((x+10,y+5), label, font=font, fill="#fff5db")
        tile = img.crop(box).resize(size, Image.Resampling.LANCZOS)
        board.paste(tile, (x+(248-size[0])//2, y+28+(196-size[1])//2), tile)
    for quality in (84, 72, 60, 48, 36):
        output = BytesIO()
        board.save(output, "WEBP", quality=quality, method=5)
        if output.tell() < 120000:
            return output.getvalue()
    raise ValueError("Split the review into smaller groups")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--grid", nargs=2, type=int, default=(1,1), metavar=("COLS","ROWS"))
    parser.add_argument("--cell", type=int, default=0)
    parser.add_argument("--parts", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    out = args.out.resolve()
    if out.exists() or (out.is_relative_to(ROOT) and not out.is_relative_to(ROOT/".tmp")):
        parser.error("Use a new scratch directory, outside the checkout or under .tmp/")
    source, extracted, (x, y), digest = cut_source(args.source, args.parts, args.grid, args.cell)
    w, h = source.size
    joined = Image.new("RGBA", source.size)
    layers, positions = list(extracted.items()), []
    for i, (name, layer) in enumerate(layers):
        joined.alpha_composite(layer)
        positions.append(dict(file=f"{i:02}_{name}.png", bounds=layer.getchannel("A").getbbox()))
    # Compare RGBA before atlas packing. RGB under fully transparent pixels is undefined.
    diff = ImageChops.difference(source, joined)
    visible = source.getchannel("A").point(lambda a: 255 if a else 0)
    changed = diff.getchannel("A")
    for channel in diff.split()[:3]:
        changed = ImageChops.lighter(changed, ImageChops.multiply(channel, visible))
    count = w*h - changed.histogram()[0]
    if count:
        raise ValueError(f"Reassembly changed {count} pixels")
    preview = plate([("Original",source),("Reassembled",joined),*layers])
    report = dict(source=args.source.name, sha256=digest, grid=args.grid,
                  cell=args.cell, origin=[x,y], size=[w,h], layers=positions,
                  visible_pixels_changed=count, scope="static visible pixels; no hidden fill or animation")
    out.mkdir(parents=True, exist_ok=False)
    for (_, layer), pos in zip(layers, positions):
        layer.save(out / pos["file"])
    joined.save(out / "reassembled.png")
    (out / "review.webp").write_bytes(preview)
    (out / "layers.json").write_text(json.dumps(report, ensure_ascii=False, indent=2)+"\n", encoding="utf8")
    print(f"{out}: {len(layers)} layers, {count} changed pixels, {len(preview)} byte thumbnail")


if __name__ == "__main__":
    main()
