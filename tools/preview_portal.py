"""Navigation embedded by both preview gallery publishers."""


def thumbnail(source, folder, name, bounds=(512, 360)):
    """Bound gallery traffic without changing the downloadable reference."""
    from io import BytesIO
    from PIL import Image
    folder.mkdir(exist_ok=True, parents=True)
    with Image.open(source) as image:
        image.thumbnail(bounds, Image.Resampling.LANCZOS)
        for quality in (79, 69, 54):
            data = BytesIO()
            image.save(data, format="WEBP", quality=quality, method=4)
            if data.tell() < 96 * 1024:
                dest = folder / name
                pending = dest.with_suffix(".pending")
                pending.write_bytes(data.getvalue())
                pending.replace(dest)
                return
    raise ValueError(f"Oversized gallery thumbnail: {name}")


def navigation(active):
    links = (("/", "WEB 交互原型"), ("/concept-sketches/", "概念草图选秀"),
             ("/art-review/", "美术原画库"), ("/game-review/", "实机截图画廊"),
             ("/game-review/studio/", "UI 实机工作台"), ("/sim/", "数值模拟器"))
    items = ''
    for url, label in links:
        selected = url == active
        style = ('padding:7px 13px;border:1px solid #cca34e;border-radius:4px;text-decoration:none;'
                 + ('background:#cca34e;color:#211b15;font-weight:bold' if selected
                    else 'background:#30271e;color:#e2c792'))
        items += f'<a href="{url}" style="{style}"' + (' aria-current="page"' if selected else '') + f'>{label}</a>'
    return '''<nav id="pc-portal-nav" aria-label="预览站总导航" style="display:flex;flex-wrap:wrap;gap:10px;padding:14px;margin-bottom:20px;background:#241d17;border:1px solid #cca34e;border-radius:5px">''' + items + '</nav>'
