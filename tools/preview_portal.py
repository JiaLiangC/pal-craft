"""Navigation embedded by both preview gallery publishers."""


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
