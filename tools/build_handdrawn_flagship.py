#!/usr/bin/env python3
"""Shared painted-cel helpers and the Beefalo charge build entry point."""
import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]


def crop(image):
    image = image.convert("RGBA")
    image.putalpha(image.getchannel("A").point(lambda a: a if a >= 12 else 0))
    box = image.getchannel("A").getbbox()
    if not box:
        raise ValueError("Empty character cel")
    return image.crop(box), box


def resize(image, ratio):
    return image.resize((max(1, round(image.width*ratio)), max(1, round(image.height*ratio))),
                        Image.Resampling.LANCZOS)


def held(cels, durations):
    if len(cels) != len(durations) or any(type(n) is not int or n not in (1, 2, 3) for n in durations):
        raise ValueError("Painted cels require explicit one-, two- or three-frame exposures")
    return [cel for cel, duration in zip(cels, durations) for _ in range(duration)]


def main():
    # The charge builder imports the cel helpers above.
    from build_beefalo_signatures import build

    parser = argparse.ArgumentParser(description="Compile retained Beefalo charge packs; hounds use native skins.")
    parser.add_argument("--output", type=Path, default=ROOT / "anim")
    build(parser.parse_args().output)


if __name__ == "__main__":
    main()
