"""Compile the offline handbook's small portrait sheet from approved paintings."""

from math import ceil, sqrt
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
TILE = 176


def main():
    sources = sorted((ROOT / "art_raw/pets").glob("*.png"))
    side = ceil(sqrt(len(sources)))
    sheet = Image.new("RGBA", (side * TILE, side * TILE))
    for i, source in enumerate(sources):
        with Image.open(source) as original:
            image = original.convert("RGBA")
        image = image.crop(image.getchannel("A").getbbox())
        image.thumbnail((TILE - 8, TILE - 8), Image.Resampling.LANCZOS)
        x = i % side * TILE + (TILE - image.width) // 2
        y = i // side * TILE + (TILE - image.height) // 2
        sheet.paste(image, (x, y))
    sheet.save(ROOT / "mock/art/specimens.webp", quality=88, method=6)


if __name__ == "__main__":
    main()
