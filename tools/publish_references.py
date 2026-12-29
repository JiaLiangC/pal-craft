"""Publish one complete, private batch of Pal-Craft artwork for Mac pickup."""
import argparse
import html
from pathlib import Path
import shutil
import tempfile
from urllib.parse import quote

from game_review_portal import exchange_trees

STORE = Path("/srv/pal-craft-references")
IMAGES = {".png", ".jpg", ".jpeg", ".webp", ".gif"}
ALLOWED = IMAGES | {".mp4", ".mov", ".pdf", ".scml", ".zip", ".md"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("title")
    parser.add_argument("files", nargs="+", type=Path)
    args = parser.parse_args()
    names = set()
    for p in args.files:
        if (p.is_symlink() or not p.is_file() or p.suffix.lower() not in ALLOWED
                or p.name.startswith(".") or any(ord(c) < 32 or c == ":" for c in p.name)
                or p.name.casefold() in names):
            parser.error(f"Not a unique, regular reference file: {p}")
        names.add(p.name.casefold())

    STORE.mkdir(mode=0o700, exist_ok=True)
    current = STORE / "Latest"
    marker = ".palcraft-batch"
    # Never replace an unrelated folder, or expose the source tree via symlinks.
    if current.is_symlink() or current.exists() and not (current / marker).is_file():
        parser.error(f"Not a managed batch: {current}")
    with tempfile.TemporaryDirectory(dir=STORE) as temp:
        stage = Path(temp)
        title = html.escape(args.title)
        rows = [f"""<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<style>body{{background:#f7f1e2;color:#30291f;max-width:64rem;margin:3rem auto;padding:0 1rem}}
a{{color:#215c51;overflow-wrap:anywhere}}img,video{{display:block;max-width:100%;max-height:70vh;margin:1rem auto}}</style>
<h1>{title}</h1>"""]
        for p in args.files:
            shutil.copyfile(p, stage / p.name)
            url = quote(p.name)
            rows.append(f'<p><a href="{url}">{html.escape(p.name)}</a></p>')
            if p.suffix.lower() in IMAGES:
                rows.append(f'<img src="{url}" loading="lazy" alt="">')
            elif p.suffix.lower() in {".mov", ".mp4"}:
                rows.append(f'<video controls preload="metadata" src="{url}"></video>')
        (stage / "index.html").write_text("\n".join(rows) + "\n", encoding="utf-8")
        (stage / marker).write_text(stage.name + "\n", encoding="ascii")
        if current.exists():
            exchange_trees(stage, current)
        else:
            stage.rename(current)
    print(f"Staged {len(args.files)} files in {current}; awaiting Mac pull")


if __name__ == "__main__":
    main()
