"""Original woodland companions. The paws share a ground line at y=232."""

INK = "#302321"
CREAM = "#e3c89b"
ROSE = "#b47563"


def _head(p, scale, offset):
    p.c.save()
    p.c.translate(128*(1-scale), offset)
    p.c.scale(scale, scale)


def _brow(p, x, y, slope):
    p.poly([(x-13, y+slope), (x-6, y-4), (x+5, y-3), (x+12, y-slope+2),
            (x+2, y), (x-8, y+1)], INK, None)


def _muzzle(p, x, y, pose, color):
    p.ellipse(x-12, y, 19, 14, color, None)
    p.ellipse(x+12, y, 19, 14, color, None)
    if pose == "effort":
        p.ellipse(x, y+6, 7, 8, "#8c414f", INK, 3)
        p.ellipse(x, y+9, 4, 2, ROSE, None)
    else:
        p.path(f"M{x-12} {y+3} Q{x-6} {y+10} {x} {y+2} Q{x+6} {y+10} {x+12} {y+3}", None, INK, 3)
    p.path(f"M{x-12} {y-9} Q{x-3} {y-14} {x+11} {y-8} Q{x+4} {y+3} {x} {y+2} Z", INK, None)
    p.ellipse(x-3, y-7, 3, 1.5, "#d5a47c", None)


def _otter(p, view, pose):
    side, back = view == "side", view == "back"
    cocoa, chestnut, caramel = "#5b342b", "#96583a", "#bb7d53"
    butter = "#cda079"
    p.path("M119 191 C63 196 37 170 27 141 Q20 127 15 145 C4 193 43 232 117 221 Z", chestnut)
    p.path("M20 158 Q34 207 94 214 C55 224 18 192 20 158 Z", cocoa, None)
    p.path("M19 152 Q23 171 36 182", None, caramel, 4)
    p.hatch(36, 201, 6, -11, 7)
    for x in (94, 164):
        p.path(f"M{x-16} 201 L{x+11} 197 L{x+19} 215 L{x+26} 219 L{x+31} 230 "
               f"L{x+10} 230 L{x+5} 226 L{x+4} 232 L{x-20} 230 Z", cocoa)
        p.ellipse(x+6, 219, 12, 4, chestnut, None)
        for dx in (-6, 4):
            p.line([(x+dx, 221), (x+dx+2, 230)], INK, 3)
    p.path("M86 101 Q59 146 67 187 L60 181 L72 204 L73 196 Q81 218 132 215 "
           "Q194 218 187 168 L193 174 L178 115 Z", chestnut)
    p.path("M78 116 L64 163 Q65 221 146 211 Q92 195 102 150 L91 158 L108 128 Z", cocoa, None)
    if not back:
        x = 145 if side else 128
        p.path(f"M{x-29} 118 Q{x-60} 193 {x-9} 210 Q{x+48} 210 {x+34} 155 L{x+36} 132 Z", butter, None)
        p.path(f"M{x-16} 149 Q{x-32} 199 {x+3} 205 Q{x+40} 200 {x+31} 155 L{x+4} 163 Z", CREAM, None)
        p.line([(x-6, 189), (x+1, 193), (x+5, 189)], cocoa, 2.2)
        p.hatch(x-37, 187, 7, 14, 6)
    _head(p, .87, -1)
    for x, y in ([(78, 75), (207, 74)] if side else [(57, 73), (199, 73)]):
        p.ellipse(x, y, 25, 25, chestnut)
        p.ellipse(x, y, 15, 15, cocoa, None)
        p.ellipse(x, y+3, 11, 11, ROSE, None)
        p.hatch(x-12, y+3, 4, -11, 4)
    if side:
        outline = ("M58 100 C63 63 93 40 121 42 Q124 31 113 26 Q142 24 149 41 "
                   "Q166 25 182 33 L170 45 Q215 53 220 99 C255 132 218 164 151 165 "
                   "L136 169 L139 163 L94 160 L81 164 L79 156 L43 138 L49 136 L36 122 L45 123 "
                   "L41 107 L56 111 L58 100 Z")
    else:
        outline = ("M45 100 C48 68 78 43 110 42 Q112 33 98 26 Q127 24 134 41 "
                   "Q151 26 166 33 L155 45 Q204 51 211 100 L226 112 L218 111 L227 130 L219 128 "
                   "Q200 162 138 165 L124 170 L126 164 Q69 165 34 136 L42 134 L24 119 L34 120 "
                   "L29 107 L45 100 Z")
    p.path(outline, chestnut)
    x = 145 if side else 128
    p.path(f"M{x-68} 90 Q{x-53} 46 {x-10} 48 Q{x-18} 37 {x-12} 35 "
           f"Q{x+4} 41 {x+5} 49 Q{x+46} 48 {x+57} 78 Q{x+16} 57 {x-68} 90 Z", caramel, None)
    p.path(f"M{x-50} 65 Q{x-36} 54 {x-22} 54", None, "#d4a071", 3)
    p.hatch(x-72, 105, 9, -17, 7)
    p.hatch(x-58, 143, 10, -16, 6)
    if back:
        p.path("M41 117 Q67 145 121 143 L112 151 L163 143 L159 151 Q190 146 215 125 "
               "C204 173 52 177 41 117 Z", cocoa, None)
        p.c.restore()
        p.path("M92 181 L109 190 L104 185 L124 192 L117 186 L140 195", None, cocoa, 3)
        p.hatch(147, 208, 8, -15, 6)
        p.path("M128 207 Q77 218 42 193", None, chestnut, 17)
        return
    x = 168 if side else 128
    p.path(f"M{x-69} 130 Q{x-59} 109 {x-33} 115 Q{x} 93 {x+26} 114 "
           f"Q{x+55} 109 {x+62} 129 C{x+64} 166 {x-66} 175 {x-69} 130 Z", butter, None)
    for dx in (-41, 35 if side else 41):
        p.eye(x+dx, 100, 12, pose)
        _brow(p, x+dx, 81, 4 if dx < 0 else -4)
    _muzzle(p, x, 132, pose, CREAM)
    for sign in (-1, 1):
        for dx, dy in ((21, -2), (16, 2), (22, 5)):
            p.ellipse(x+dx*sign, 132+dy, 1.6, 1.6, chestnut, None)
        for y in (127, 134, 141):
            p.line([(x+sign*36, y), (x+sign*74, y+(y-133)*2)], INK, 2)
    p.hatch(x-23, 157, 6, -7, 9)
    p.c.restore()
    x = 139 if side else 128
    for sign in (-1, 1):
        dx = x+sign*43
        p.path(f"M{dx-15} 137 L{dx-19} 156 L{dx-14} 151 L{dx-15} 184 Q{dx+4} 204 {dx+17} 181 "
               f"L{dx+19} 157 L{dx+14} 160 L{dx+12} 143", chestnut, INK, 4)
        p.path(f"M{dx-16} 168 L{dx} 171 L{dx+15} 166 Q{dx+16} 193 {dx+5} 196 L{dx} 190 "
               f"L{dx-2} 197 L{dx-14} 189 Z", cocoa, INK, 3)
        p.hatch(dx-12, 166, 5, -11, 5)


def _mole(p, view, pose):
    side, back = view == "side", view == "back"
    dark, coat, light = "#392f37", "#66545b", "#8a7574"
    cream, peach, pink = "#d2ac87", "#c8806b", "#964f4b"
    p.path("M80 204 C44 212 33 192 29 180 Q23 173 19 183 C10 215 46 226 89 218 Z", peach)
    for x in (87, 165):
        p.ellipse(x, 217, 24, 15, pink)
        p.ellipse(x-2, 214, 18, 9, peach, None)
    p.path("M51 173 L34 150 L42 151 L28 126 L37 130 C19 84 55 43 94 43 L85 28 L109 36 L104 20 "
           "Q118 27 124 35 Q145 14 167 18 L152 35 L177 27 L164 43 Q202 45 213 99 "
           "L224 97 L217 116 L226 111 L210 145 L218 138 C217 196 193 222 124 222 Q54 221 51 173 Z", dark)
    p.path("M45 139 Q28 127 32 98 L42 105 Q44 56 111 52 L98 39 L125 51 "
           "Q141 36 161 38 L146 54 C202 52 236 132 186 150 "
           "L193 139 Q127 185 45 139 Z", coat, None)
    p.path("M50 100 Q58 59 115 56 L105 49 L131 54 L145 46 L144 55 "
           "Q169 55 184 72 Q149 59 121 74 L130 63 Q74 66 50 100 Z", light, None)
    p.path("M85 170 Q105 206 148 196 L141 204 L178 193 L184 201 Q165 223 113 217 Z", coat, None)
    p.hatch(39, 123, 9, -17, 7, 3, INK)
    p.hatch(119, 49, -8, -16, 5, 2.5, INK)
    p.hatch(78, 202, 12, 10, 6, 3, INK)
    for x, y in ((62, 93), (72, 82), (82, 80)):
        p.line([(x, y), (x+6, y-5)], "#c2a187", 2)
    if back:
        p.path("M68 174 L92 181 L88 174 Q127 191 172 169 Q143 204 68 174 Z", coat, None)
        p.path("M124 201 Q109 222 65 216", None, INK, 15)
        p.path("M123 201 Q108 221 59 215", None, peach, 8)
    else:
        x = 175 if side else 128
        p.ellipse(x-9 if side else x, 163, 48, 51, "#957368", None)
        p.ellipse(x-8 if side else x, 154, 39, 47, cream, None)
        p.hatch(x-39, 178, 7, 14, 6)
        _head(p, .94, -7)
        for dx in (-56, 28 if side else 56):
            y = 103 if side else 119
            p.eye(x+dx, y, 10, pose)
            p.hatch(x+dx-11, y+18, 6, -6, 4, 2.8, INK)
            _brow(p, x+dx, y-18, 3 if dx < 0 else -3)
        x += 11 if side else 0
        p.path(f"M{x-46} 142 C{x-44} 98 {x+42} 95 {x+45} 141 "
               f"C{x+45} 180 {x-48} 182 {x-46} 142 Z", cream, INK, 4)
        p.ellipse(x+6 if side else x, 130, 27, 17, pink, INK, 4)
        p.ellipse(x+4 if side else x-2, 125, 21, 10, peach, None)
        p.ellipse(x-6, 122, 6, 2, "#ecc596", None)
        p.hatch(x-39, 144, 7, -10, 5)
        p.hatch(x-20, 162, 4, -6, 4)
        for dx in (-10, 10):
            p.ellipse(x+dx+(8 if side else 0), 133, 3.5, 4, "#773f50", None)
        if pose == "effort":
            p.ellipse(x, 155, 6, 5, pink, INK, 3)
        else:
            p.path(f"M{x-8} 153 Q{x} 161 {x+8} 153", None, INK, 3)
        p.c.restore()
    for cx, cy in ([(74, 187), (201, 183)] if side else [(54, 182), (200, 182)]):
        shoulder = cy - (15 if side and cx > 150 else 44)
        p.path(f"M{cx-30} {cy} L{cx-36} {cy-26} L{cx-26} {cy-23} L{cx-23} {shoulder} "
               f"L{cx} {cy-35} Q{cx+26} {cy-30} {cx+30} {cy+2} L{cx+26} {cy+19} L{cx-27} {cy+18} Z", dark)
        p.ellipse(cx-3, cy-3, 26, 24, coat, None)
        p.ellipse(cx-7, cy-8, 13, 8, light, None)
        p.hatch(cx-22, cy+1, 7, -15, 6, 3, INK)
        for dx in (-17, 0, 17):
            px, py = cx+dx, cy+(6 if dx == 0 else 0)
            p.path(f"M{px-10} {py+10} Q{px-4} {py} {px+9} {py+9} "
                   f"Q{px+13} {py+25} {px+4} {py+33} Q{px-11} {py+24} {px-10} {py+10} Z",
                   CREAM, INK, 3.5)
            p.line([(px-5, py+12), (px, py+23)], "#e9b48e", 3)


def _catcoon(p, view, pose):
    side, back = view == "side", view == "back"
    russet, coat, honey = "#904c33", "#c17a46", "#dea467"
    dark, smoke = "#393134", "#615052"
    p.path("M106 210 C32 243 9 188 18 156 L11 159 Q20 103 59 108 "
           "Q99 122 76 167 Q69 187 107 191 Z", dark)
    p.path("M23 129 Q36 102 64 115 Q80 128 77 142 Q59 120 23 129 Z", smoke, None)
    p.path("M19 154 Q51 131 79 153 L73 169 Q48 151 18 181 Z", honey, INK, 3)
    p.path("M25 201 Q39 179 70 177 Q78 191 93 191 Q55 194 48 219 Q32 214 25 201 Z", coat, INK, 3)
    p.hatch(18, 178, 8, -15, 6, 3, INK)
    p.hatch(38, 210, 4, -12, 7, 3, INK)
    for x in (111, 174):
        p.path(f"M{x-16} 190 L{x+8} 193 L{x+10} 214 Q{x+24} 213 {x+26} 229 L{x-18} 231 Z", dark)
        p.line([(x+14, 229), (x+12, 221)], INK, 3)
        p.path(f"M{x-10} 219 Q{x} 216 {x+8} 220", None, smoke, 3)
    p.path("M91 106 Q63 143 68 191 L77 185 Q83 214 139 213 "
           "C204 215 216 197 186 122 Z", russet)
    if not back:
        p.path("M97 119 Q101 176 145 201 L151 191 L163 202 Q208 174 197 125 Z", CREAM, None)
        p.hatch(109, 159, 7, 17, 7)
    _head(p, .86, 0)
    p.path("M58 88 C41 74 38 32 49 18 Q80 16 111 53 L184 53 "
           "Q210 21 230 24 Q241 47 225 96 Z", dark)
    if not back:
        p.path("M60 80 Q50 56 55 33 Q76 37 96 61 L78 73 L79 63 Z", ROSE, INK, 3)
        p.path("M191 66 Q205 44 223 38 L220 78 Z", ROSE, INK, 3)
        p.hatch(59, 42, 9, 17, 4)
        p.hatch(217, 44, -12, 19, 3)
    p.path("M52 99 Q61 56 118 45 L111 32 Q130 34 143 46 Q165 31 178 35 "
           "L169 46 Q220 55 229 98 L240 93 L232 115 L243 117 "
           "Q234 135 215 140 L225 147 Q147 197 59 147 L69 143 Q44 138 31 115 "
           "L42 117 L35 97 Z", coat)
    p.path("M56 100 Q73 55 137 52 Q186 48 213 77 Q164 66 131 71 L137 63 "
           "Q98 65 56 100 Z", honey, None)
    x = 166 if side else 139
    for dx, height in ((-23, 14), (0, 27), (23, 14)):
        p.path(f"M{x+dx-7} 53 L{x+dx} {53+height} Q{x+dx+8} 68 {x+dx+6} 53 Z", russet, None)
    if back:
        p.path("M42 115 Q84 141 130 138 L121 145 Q180 149 229 124 "
               "L210 144 C175 168 94 169 63 143 Z", russet, None)
        p.hatch(63, 137, 8, -12, 9)
        p.c.restore()
        p.path("M77 195 C96 210 134 213 155 189", None, dark, 19)
        p.path("M86 146 L118 168 L112 157 L139 166 L136 159 L178 154", None, dark, 3)
        return
    p.path("M51 120 Q66 83 107 90 L139 103 L192 85 L220 97 "
           "C241 157 181 164 143 164 Q70 160 51 120 Z", CREAM, None)
    for sign in (-1, 1):
        dx = x+sign*(36 if side and sign == 1 else 48)
        r = 25 if side and sign == 1 else 36
        edge = dx+sign*r
        p.path(f"M{dx-sign*r} 111 Q{dx-sign*14} 72 {edge} 86 L{edge-sign*6} 95 "
               f"L{edge+sign*7} 93 Q{edge+sign*5} 137 {dx} 136 Q{dx-sign*28} 130 {dx-sign*r} 111 Z",
               dark, None)
        p.ellipse(dx, 105, r*.55, 18, smoke, None)
        p.eye(dx, 106, 12, pose)
        _brow(p, dx, 84, -sign*4)
        p.hatch(dx-14, 129, 8, -10, 5, 2.4, INK)
        for y in (130, 138):
            p.line([(dx, y), (dx+sign*36, y+(y-134)*2)], INK, 2)
    _muzzle(p, x, 132, pose, "#ebd8ae")
    p.hatch(90, 149, 9, -11, 7)
    p.hatch(136, 156, 5, -7, 5)
    p.c.restore()
    for dx in (x-40, x+29):
        p.path(f"M{dx-16} 143 L{dx-18} 177 L{dx-11} 171 L{dx-16} 196 Q{dx+1} 212 {dx+14} 198 "
               f"L{dx+18} 160 L{dx+13} 162 L{dx+10} 143", dark, INK, 4)
        p.path(f"M{dx-11} 146 Q{dx-17} 174 {dx+6} 184 L{dx+7} 148 Z", smoke, None)
        p.hatch(dx-12, 181, 6, -14, 5, 3, INK)
        p.line([(dx-5, 194), (dx-5, 201)], INK, 2.5)
        p.line([(dx+4, 194), (dx+4, 201)], INK, 2.5)


def _gekko(p, view, pose, tail):
    side, back = view == "side", view == "back"
    dark, green, mint, lime = "#405244", "#818c51", "#a7ae69", "#c9bd74"
    if tail:
        p.path("M128 182 C86 203 44 201 44 172 C44 148 66 153 61 167 "
               "Q52 183 67 181 C107 160 75 112 35 137 C-13 168 22 247 128 218 Z", green)
        p.path("M21 163 Q28 141 51 136 Q71 132 77 150 Q54 131 21 163 Z", mint, None)
        p.path("M22 188 C52 220 83 210 119 197 L123 214 Q38 235 22 188 Z", dark, None)
        p.line([(33, 170), (25, 170)], lime, 8)
        p.line([(45, 193), (37, 201)], lime, 8)
        p.line([(67, 204), (65, 217)], lime, 9)
        p.hatch(20, 164, 6, -12, 6, 3, INK)
        p.hatch(31, 198, 6, -10, 4, 3, INK)
        p.hatch(55, 215, 5, -11, 6, 3, INK)
    for x in (108, 175):
        p.ellipse(x, 218, 25, 14, dark, INK, 4)
        for dx in (-12, 1, 14):
            p.ellipse(x+dx, 223, 7, 8, lime, INK, 3)
    p.path("M95 125 L77 151 L85 151 L76 174 L84 170 Q66 214 140 223 "
           "Q208 216 191 170 L201 176 L190 151 L199 154 L177 121 Z", dark)
    if back:
        p.ellipse(144, 185, 45, 32, green, None)
        for y in (175, 192, 209):
            p.poly([(124, y-8), (144, y), (164, y-8), (144, y+8)], mint, None)
    else:
        x = 157 if side else 140
        p.ellipse(x, 168, 35, 48, CREAM, None)
        for y in (161, 174, 187, 200):
            p.path(f"M{x-22} {y} Q{x} {y+10} {x+20} {y}", None, "#976440", 2)
        p.hatch(x-27, 180, 8, 22, 6)
    _head(p, .87, 1)
    p.path("M125 76 Q82 75 63 32 Q104 26 132 57 Q126 26 156 10 "
           "Q176 34 151 62 Q181 34 204 42 Q190 78 146 81 Z", dark)
    p.path("M131 70 Q90 64 74 39 Q115 42 131 70 Z", lime, None)
    p.path("M141 64 Q131 38 154 18 Q162 41 141 64 Z", lime, None)
    p.path("M154 71 Q179 47 196 46 Q176 70 154 71 Z", mint, None)
    p.line([(138, 64),(149, 38),(153, 24)], dark, 2)
    p.line([(121, 64),(105, 51),(83, 43)], dark, 2)
    p.hatch(140, 50, 6, -14, 5, 2, INK)
    if side:
        outline = "M59 111 L46 89 L57 93 C62 54 106 45 139 69 Q160 64 180 70 C213 47 239 80 231 108 "
    else:
        outline = "M44 110 L33 89 L45 94 C41 62 88 37 118 68 Q143 64 161 68 C195 35 246 67 233 108 "
    chin = "C260 177 63 193 47 134 Q44 122 59 111 Z" if side else "C274 185 35 191 37 125 Q38 116 44 110 Z"
    p.path(outline + chin, green)
    p.path("M59 114 Q86 69 138 76 Q211 62 230 116 Q212 159 134 163 Q71 153 59 114 Z", mint, None)
    if back:
        for x, y, r in ((77, 90, 17), (196, 88, 15), (112, 120, 9), (135, 92, 10), (171, 114, 8)):
            p.ellipse(x, y, r, r*.75, dark, None)
            p.ellipse(x-2, y-3, r*.6, r*.35, green, None)
        p.hatch(97, 144, 8, -11, 9)
        p.c.restore()
        return
    x = 173 if side else 139
    p.path("M55 123 Q135 113 228 122 Q216 161 136 163 Q75 161 55 123 Z", CREAM, None)
    for ex in ((108, 204) if side else (80, 196)):
        p.ellipse(ex, 96, 24, 25, green, None)
        p.ellipse(ex+2, 98, 18, 19, lime, None)
        p.eye(ex+4, 98, 14, pose)
        _brow(p, ex+1, 78, 4 if ex < x else -4)
        p.hatch(ex-9, 129, 7, -13, 6)
    for dx, y, r in ((-7, 114, 2), (7, 114, 2), (0, 89, 6), (-13, 82, 3), (13, 82, 3)):
        p.ellipse(x+dx, y, r, r, dark, None)
    if pose == "effort":
        p.ellipse(x, 133, 13, 10, "#9a4050", INK, 3)
        p.ellipse(x, 137, 8, 4, ROSE, None)
    else:
        p.path(f"M{x-19} 130 Q{x} 143 {x+16} 129", None, INK, 3.5)
    p.hatch(102, 155, 6, -10, 6)
    p.c.restore()
    for dx in (96, 196 if side else 179):
        p.path(f"M{dx-13} 143 L{dx-22} 162 L{dx-11} 158 L{dx-14} 187 Q{dx} 202 {dx+13} 187 "
               f"L{dx+12} 153 L{dx+18} 159 L{dx+9} 143", green, INK, 4)
        p.hatch(dx-10, 180, 5, -12, 5, 3, INK)
        for i in (-10, 0, 10):
            p.ellipse(dx+i, 193-(3 if i else 0), 5, 9, mint, INK, 2.5)


def draw(p, species, view, pose, tail=True):
    if species == "grassgekko":
        _gekko(p, view, pose, tail)
    else:
        {"otter": _otter, "mole": _mole, "catcoon": _catcoon}[species](p, view, pose)
