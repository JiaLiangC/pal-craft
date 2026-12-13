"""Original mineral, clockwork, woodland and ember companions."""
import re


INK = "#261d1a"
CREAM = "#f2deb4"


def _pair(p, path, fill, stroke=INK, width=5):
    p.path(path, fill, stroke, width)
    p.path(re.sub(r"(\d+) (\d+)", lambda m: f"{256-int(m[1])} {m[2]}", path),
           fill, stroke, width)


def _face(p, cx, y, spacing, pose, side, mouth=True):
    for sign in (-1, 1):
        x = cx + sign * spacing
        far = side and sign == 1
        p.eye(x, y, 9 if far else 11, pose)
        if pose not in ("blink", "sleep"):
            k = 6 if pose == "effort" else -2
            p.poly([(x-12, y-14+k*sign), (x+12, y-14-k*sign),
                    (x+2*sign, y-18)], INK, None)
        if mouth:
            p.hatch(x+sign*11-6, y+14, -3*sign, 5, 3)
            p.ellipse(x+sign*14, y+12, 1.3, 1.3, INK, None)
    if mouth:
        y += 13
        if pose == "sleep":
            p.ellipse(cx, y, 4, 3, INK, None)
        elif pose == "effort":
            p.path(f"M {cx-7} {y} Q {cx} {y-6} {cx+7} {y}", None, INK, 4)
        else:
            p.path(f"M {cx-14} {y} Q {cx-2} {y+9} {cx+16} {y-3}",
                   None, INK, 3)


def _rocky(p, side, back, pose):
    slate, blue, teal, foam = "#48464a", "#727f7c", "#6a9c8f", "#b9c7a9"
    # The segmented tail projects behind the near shoulder in profile.
    if side:
        p.path("M 185 180 L 197 199 L 232 189 L 244 164 L 239 132 L 226 152 "
               "L 220 129 L 209 117 L 186 144 Z", "#42585a")
        p.path("M 210 125 L 224 161 L 237 144 Q 252 172 220 186 L 197 173 Z", teal, None)
        p.path("M 83 207 Q 29 224 17 180 Q 10 149 38 141 L 65 156 Z", blue)
        p.path("M 37 156 Q 14 153 13 130 Q 28 125 40 135 Q 49 111 68 119 L 56 152 Z", teal)
        p.line([(22, 182), (36, 177)], INK, 4)
    for x, s in ((70,-1), (103,-1), (155,1), (189,1)):
        p.poly([(x-11,177), (x+s*14-10,208), (x+s*20,231), (x+s*12,225),
                (x+s*14+10,207), (x+11,175)], slate)
        p.line([(x+s*14-6,208), (x+s*14+6,205)], INK, 3)
    p.path("M 56 174 L 63 145 L 172 123 L 200 174 L 180 203 L 148 215 L 99 211 L 72 197 Z", blue)
    p.ellipse(132, 184, 46, 23, "#b68c62", INK, 4)
    p.path("M 95 189 L 134 199 L 172 186", None, "#62473a", 3)
    p.hatch(82,196,6,-13,7)
    _pair(p, "M 91 95 Q 78 54 45 50", None, INK, 7)
    for x in (43, 213):
        p.ellipse(x, 50, 7, 7, "#d0a459", INK, 4)
    p.c.save()
    p.c.translate(10, 0)
    p.c.scale(.92,.93)
    p.path("M 44 137 L 34 127 L 46 117 L 42 91 L 54 96 L 79 66 L 124 55 L 179 65 L 208 91 L 206 106 L 224 97 L 218 130 "
           "L 229 127 L 206 168 L 171 185 L 164 181 L 153 192 L 102 191 L 61 176 Z", slate)
    p.poly([(48, 132), (55, 95), (82, 70), (131, 58), (174, 68), (198, 91),
            (166, 133), (82, 149)], blue, None)
    p.poly([(54, 101), (81, 71), (111, 64), (92, 87)], "#a3a89a", None)
    if back:
        p.poly([(56, 119), (92, 92), (127, 120), (160, 94), (201, 119),
                (187, 158), (130, 177), (72, 156)], blue, INK, 4)
        p.line([(56, 119), (91, 137), (127, 120), (130, 176)], slate, 5)
        p.line([(127, 120), (166, 140), (200, 119)], slate, 5)
        _pair(p, "M 126 209 Q 100 231 80 218 L 91 196 L 113 187 Z", teal)
        p.path("M 107 177 L 128 168 L 150 177 L 147 213 Q 128 228 109 212 Z", blue)
        p.line([(111, 191), (126, 197), (147, 191)], INK, 3)
    else:
        cx = 153 if side else 130
        w = 63 if side else 73
        p.poly([(cx-w,138),(cx-w+16,111),(cx-20,96),(cx+9,102),(cx+28,96),
                (cx+w-12,108),(cx+w,146),(cx+w-21,173),(cx,184),(cx-w+16,165)], "#a19273", INK, 4)
        p.poly([(cx-w+14,129),(cx-26,102),(cx+9,104),(cx+32,99),(cx+w-14,111),
                (cx+w-6,142),(cx+24,165),(cx-21,166)], "#c8ba95", None)
        _face(p, cx+5 if side else cx, 134, 31 if side else 35, pose, side)
        p.hatch(cx-33,169,5,-12,6)
        p.hatch(cx+22,169,4,-9,4)
    p.hatch(50,115,8,-14,7,color=INK)
    p.line([(62,113),(74,95),(84,97),(90,90)], INK, 2)
    center = 140 if side else 123
    for x, y, tilt in ((center-30, 41, -14), (center+32, 37, 10), (center, 15, 0)):
        p.poly([(x-12, 88), (x-17+tilt, y+17), (x+tilt, y), (x+15+tilt, y+15),
                (x+15, 84), (x, 97)], teal, INK, 4)
        p.poly([(x, 89), (x-14+tilt, y+17), (x+tilt, y+4), (x+3+tilt, y+21)], foam, None)
        p.line([(x+tilt-13, y+17), (x+tilt+2, y+23), (x+tilt+12, y+15)], CREAM, 3)
        p.hatch(x+1,83,4,-15,4,color="#3a524f")
    p.c.restore()
    def claws(p, path, fill, stroke=INK):
        if side:
            p.path(path, fill, stroke)
        else:
            _pair(p, path, fill, stroke)

    claws(p, "M 72 190 L 46 211 L 22 201 L 12 177 L 18 147 L 26 156 L 30 150 L 40 164 "
          "L 41 144 L 49 146 L 55 122 L 73 146 L 69 155 L 79 153 Z", "#42585a")
    claws(p, "M 69 177 L 50 199 L 32 193 L 18 177 L 20 156 L 40 171 L 54 134 L 68 151 Z",
          teal, None)
    claws(p, "M 53 146 Q 65 158 61 170 L 53 164 Z", foam, None)
    for x in ((33,) if side else (33, 223)):
        p.hatch(x-6,192,5,-15,7)
        p.line([(x+9,176),(x+15,172),(x+16,164)], slate, 2)


def _rook(p, side, back, pose):
    iron, ash, light = "#453d3a", "#7d7370", "#b6a38b"
    copper, gold, sun = "#895735", "#c69652", "#eddaaa"
    for x in ((58, 105, 151, 191) if side else (87, 168)):
        p.poly([(x-15,176),(x-12,207),(x-19,215),(x-21,231),(x+22,230),
                (x+19,217),(x+11,207),(x+15,177)], iron)
        p.poly([(x-11,216),(x-6,211),(x+9,210),(x+16,218)], gold, None)
        p.line([(x-3,231),(x+1,222),(x+6,230)], INK, 3)
        p.hatch(x-16,223,6,-6,4,color=INK)
    body = 104 if side else 128
    p.path(f"M {body-81} 186 L {body-71} 142 L {body+65} 147 L {body+79} 189 "
           f"L {body+54} 208 L {body+5} 213 L {body-57} 207 Z", iron)
    p.path(f"M {body-55} 176 L {body+53} 172 L {body+43} 196 L {body-33} 203 Z", ash, INK, 3)
    for x in (body-20, body+1, body+22):
        p.line([(x,185),(x+5,195)], INK, 3)
    for x in (body-60, body+54):
        p.ellipse(x,190,4,4,copper,INK,2)
    p.hatch(body-41,202,4,-18,9,color=INK)
    p.hatch(body+24,205,8,-14,6,color=INK)
    p.c.save()
    p.c.translate(14, 2)
    p.c.scale(.89,.88)
    if side:
        p.path("M 70 148 Q 26 147 18 170 Q 12 195 43 209 L 65 206 Z", copper)
        p.path("M 40 157 Q 19 176 43 200", None, gold, 7)
        p.ellipse(60, 177, 26, 27, gold)
        p.ellipse(60, 177, 14, 14, iron, INK, 4)
        p.line([(53, 177), (67, 177)], light, 4)
        p.hatch(31,195,2,-15,4,color=INK)
    # Two loops cast as a single winding key, part of the creature itself.
    k = 54 if side else 128
    p.poly([(k-8, 95), (k-8, 38), (k+8, 38), (k+8, 95)], copper)
    for x in (k-17, k+17):
        p.ellipse(x, 34, 21, 19, gold)
        p.ellipse(x, 35, 8, 8, iron, INK, 3)
        p.path(f"M {x-13} 30 Q {x-9} 21 {x} 21", None, sun, 3)
    _pair(p, "M 89 90 L 52 76 L 57 72 L 39 52 L 42 36 L 70 40 L 71 48 L 79 46 L 97 74 Z", ash)
    _pair(p, "M 83 79 L 62 65 L 52 50 Q 79 50 83 79 Z", "#965d4b", INK, 3)
    cx = 144 if side else 128
    p.path(f"M {cx-84} 124 L {cx-68} 84 L {cx-38} 58 L {cx+25} 52 L {cx+69} 77 "
           f"L {cx+85} 112 L {cx+80} 160 L {cx+47} 195 L {cx+12} 205 "
           f"L {cx-47} 194 L {cx-86} 161 Z", iron)
    p.path(f"M {cx-81} 123 L {cx-64} 85 L {cx-36} 61 L {cx+25} 55 L {cx+64} 80 "
           f"L {cx+77} 118 L {cx+47} 178 L {cx-47} 161 L {cx-78} 139 Z", ash, None)
    p.hatch(cx-43,171,3,-19,9,color=INK)
    p.line([(cx-65,111),(cx-53,95),(cx-42,97),(cx-34,86)], iron, 2)
    p.line([(cx+37,77),(cx+46,93)], light, 2)
    p.line([(cx+47,82),(cx+51,89)], light, 2)
    p.path(f"M {cx-64} 98 Q {cx-47} 60 {cx-6} 62 L {cx-16} 77 Q {cx-47} 77 {cx-64} 98 Z",
           light, None)
    if back:
        p.path("M 74 88 Q 128 111 182 88 L 176 123 Q 127 145 80 123 Z", copper)
        p.path("M 80 99 Q 127 117 176 99", None, gold, 6)
        for x in (99, 128, 157):
            p.line([(x-4, 108), (x+1, 121)], INK, 5)
        p.path("M 96 159 Q 128 178 160 159 L 155 196 Q 128 204 101 196 Z", iron)
        p.path("M 126 188 Q 89 190 103 162 Q 118 152 122 166", None, INK, 14)
        p.path("M 126 188 Q 89 190 103 162 Q 118 152 122 166", None, gold, 6)
        p.hatch(133,178,5,-10,7,color=INK)
        p.c.restore()
        return
    plate = cx + (14 if side else 0)
    p.path(f"M {plate-21} 59 Q {plate} 50 {plate+21} 61 L {plate+15} 94 "
           f"L {plate} 116 L {plate-15} 94 Z", copper)
    p.poly([(plate-13, 61), (plate+10, 63), (plate, 97)], gold, None)
    p.ellipse(plate, 77, 5, 5, sun, None)
    _face(p, plate-8 if side else plate, 121, 35 if side else 41, pose, side, False)
    nose = 184 if side else 128
    p.path(f"M {nose-55} 179 Q {nose-54} 145 {nose-16} 142 L {nose+26} 145 "
           f"L {nose+53} 160 L {nose+56} 186 Q {nose+31} 220 {nose-37} 204 Z", "#815442")
    p.ellipse(nose-1, 171, 49, 24, "#b98664", None)
    for x in (nose-22, nose+22):
        p.ellipse(x, 178, 5, 7, INK, None)
    p.path(f"M {nose-36} 182 Q {nose} 208 {nose+39} 184", None, INK, 3)
    p.hatch(nose-30,196,4,-9,6)
    if side:
        p.path("M 170 156 Q 203 143 210 104 Q 221 99 221 153 Q 198 167 170 156 Z", gold)
        p.path("M 182 154 Q 200 144 211 116 L 210 139 Z", sun, None)
    else:
        p.path("M 101 153 Q 121 125 124 99 Q 128 88 133 99 Q 139 125 155 153 Q 126 164 101 153 Z", gold)
        p.path("M 112 150 L 128 106 L 128 137 Z", sun, None)
    for x in ((75,) if side else (53, 203)):
        p.ellipse(x, 138, 21, 24, copper)
        p.ellipse(x, 135, 14, 16, gold, INK, 3)
        p.line([(x-5, 140), (x+5, 130)], INK, 4)
        p.hatch(x-14,154,3,-8,4)
    p.c.restore()


def _leif(p, side, back, pose):
    wood, bark, tan = "#a06945", "#5c3d31", "#c8975e"
    leaf, sun, moss = "#7d934f", "#b9bd68", "#476041"
    _pair(p, "M 73 171 L 72 209 L 49 230 L 76 228 L 87 220 L 83 232 L 117 228 L 107 204 L 113 181 Z", wood)
    _pair(p, "M 80 203 L 74 219 L 60 227 M 92 212 L 97 221 L 94 229", None, bark, 3)
    p.path("M 72 92 L 181 86 L 190 174 L 181 190 L 177 204 L 145 211 L 78 198 L 68 178 Z", bark)
    p.path("M 78 152 L 173 140 L 172 189 L 129 206 L 88 193 Z", wood, None)
    _pair(p, "M 78 150 L 52 156 L 44 176 L 34 169 L 43 192 L 33 209 L 46 205 L 49 218 L 63 210 L 66 190 L 86 171 Z", tan)
    _pair(p, "M 64 174 L 57 193 L 54 204 M 71 179 L 66 187", None, bark, 3)
    p.hatch(78,222,3,-21,6)
    p.hatch(146,200,5,-29,10)
    p.c.save()
    p.c.translate(14,1)
    p.c.scale(.89,.88)
    p.path("M 48 136 Q 50 73 127 68 Q 212 69 214 131 Q 219 182 183 184 "
           "Q 123 211 71 178 Q 44 175 48 136 Z", wood)
    p.path("M 119 189 Q 99 187 102 171 Q 104 154 122 162 Q 130 169 118 174", None, bark, 5)
    if back:
        _pair(p, "M 65 122 Q 62 157 79 174 M 83 116 Q 84 144 94 151", None, bark, 4)
        p.path("M 112 143 Q 115 103 149 119 Q 162 151 141 151 Q 122 151 136 132", None, tan, 6)
    else:
        cx = 153 if side else 130
        p.ellipse(cx, 139, 59 if side else 70, 49, tan, INK, 4)
        p.ellipse(cx-2, 141, 52 if side else 63, 41, "#d3ab70", None)
        p.hatch(cx-36,177,7,-15,8)
        p.line([(cx-12,171),(cx-8,179),(cx-2,183)], wood, 2)
        _face(p, cx+4 if side else cx, 136, 31 if side else 36, pose, side)
    # Old mahogany branches break through the new leaf canopy.
    _pair(p, "M 61 90 L 41 63 L 19 56 L 21 46 L 41 48 L 36 22 L 50 19 L 58 46 L 87 71 Z", wood)
    _pair(p, "M 60 64 L 48 50 L 44 29", None, tan, 4)
    p.path("M 20 139 L 28 102 L 16 110 L 33 82 L 57 72 C 75 24 181 17 207 78 "
           "L 237 97 L 224 98 L 238 135 L 204 121 L 210 135 L 183 100 "
           "L 163 122 L 132 98 L 93 118 L 96 109 L 70 104 L 46 139 L 46 125 Z", moss)
    p.path("M 29 109 Q 24 80 72 70 C 93 34 160 24 198 70 Q 223 72 223 111 "
           "Q 208 113 183 90 Q 160 105 130 86 Q 88 108 71 90 Q 45 115 29 109 Z", leaf, None)
    cx = 150 if side else 123
    p.path(f"M {cx} 76 Q {cx-54} 65 {cx-50} 23 Q {cx-5} 15 {cx} 76 Z", leaf)
    p.path(f"M {cx} 76 Q {cx-4} 9 {cx+55} 14 Q {cx+53} 60 {cx} 76 Z", sun)
    p.line([(cx-38, 35), (cx, 76), (cx+40, 27)], moss, 4)
    p.path(f"M {cx} 62 Q {cx+23} 83 {cx+1} 109 Q {cx-24} 91 {cx} 62 Z", sun, INK, 4)
    p.line([(cx, 72), (cx+1, 96)], leaf, 4)
    for x, y, r in ((61, 82, 10), (76, 68, 8), (83, 85, 9)):
        p.ellipse(x, y, r, r, "#bd5945", INK, 3)
        p.ellipse(x-2, y-3, 3, 2, CREAM, None)
    for x, y in ((33,116),(84,98),(145,99),(187,90),(202,109)):
        p.hatch(x,y,7,-16,6,color="#37412c")
    p.hatch(cx+8,54,3,-16,7,color="#586333")
    p.hatch(51,142,6,-16,4,color=bark)
    p.c.restore()


def _lavae(p, side, back, pose):
    ember, tangerine, yellow = "#893f33", "#d26a38", "#e5a958"
    soot = "#4d3933"
    if side:
        p.path("M 72 201 Q 15 216 14 149 L 19 145 L 13 117 L 27 124 Q 20 94 47 82 "
               "Q 39 111 56 112 L 57 103 Q 81 151 65 157 Z", ember)
        p.path("M 22 163 L 21 134 L 32 139 Q 26 113 40 102 Q 37 124 53 120 L 58 153 Z", tangerine, None)
        p.path("M 27 152 L 37 129 L 43 138 L 47 129 L 52 144 Z", yellow, None)
        p.hatch(18,169,3,-11,4)
    for x in ((58, 104, 150, 192) if side else (80, 117, 152, 184)):
        p.poly([(x-9,192),(x-14,221),(x-17,231),(x,228),(x+8,230),(x+13,214),
                (x+6,188)], soot, INK, 4)
        p.line([(x-10,215),(x+5,218)], ember, 3)
    p.ellipse(107 if side else 128, 168, 83, 46, ember)
    p.ellipse(132, 170, 57, 40, yellow, INK, 4)
    p.path("M 82 172 Q 135 188 183 169 M 88 186 Q 135 202 176 183", None, "#8e4f2b", 3)
    p.hatch(104,202,5,-16,10)
    p.hatch(67,196,4,-11,6)
    if side:
        p.path("M 62 144 Q 47 176 71 204 M 91 156 Q 78 191 95 204", None, soot, 4)
        p.hatch(41,196,6,-16,7)
    p.c.save()
    p.c.translate(18,2)
    p.c.scale(.86,.88)
    cx = 148 if side else 128
    p.path(f"M {cx-79} 153 L {cx-93} 120 L {cx-83} 119 L {cx-100} 81 L {cx-86} 88 L {cx-61} 61 L {cx-65} 36 "
           f"Q {cx-43} 38 {cx-31} 60 L {cx-18} 24 L {cx-16} 40 Q {cx+3} 15 {cx+30} 13 "
           f"Q {cx+15} 36 {cx+38} 58 L {cx+67} 36 Q {cx+60} 59 {cx+73} 77 "
           f"Q {cx+107} 127 {cx+70} 156 Q {cx+10} 200 {cx-79} 153 Z", ember)
    p.path(f"M {cx-75} 142 Q {cx-87} 89 {cx-36} 67 L {cx-26} 78 "
           f"Q {cx-17} 42 {cx+14} 29 Q {cx+4} 53 {cx+32} 77 L {cx+55} 62 "
           f"Q {cx+95} 107 {cx+68} 141 Q {cx+6} 187 {cx-75} 142 Z", tangerine, None)
    p.path(f"M {cx-17} 86 Q {cx-26} 73 {cx+7} 45 Q {cx+3} 64 {cx+19} 72 "
           f"Q {cx+23} 89 {cx-17} 86 Z", yellow, None)
    _pair(p, "M 54 115 Q 40 100 23 98 Q 18 134 48 142 Z", soot)
    for x,y in ((cx-62,80),(cx-26,65),(cx+25,76),(cx+42,84)):
        p.hatch(x,y,4,-14,5)
    if back:
        for x, y, r in ((78, 109, 11), (184, 101, 10), (105, 88, 6), (161, 123, 7)):
            p.ellipse(x, y, r, r, yellow, None)
        p.path("M 109 211 Q 78 191 88 156 L 105 169 Q 101 138 143 103 "
               "Q 135 134 157 146 L 168 131 Q 191 177 151 210 Z", ember)
        p.path("M 126 205 Q 96 196 103 177 L 118 183 L 134 141 Q 168 185 144 202 Z", yellow, None)
        p.ellipse(130, 193, 9, 11, CREAM, None)
        p.hatch(97,175,8,-13,4)
        p.c.restore()
        return
    fx = cx+11 if side else cx
    p.path(f"M {fx-69} 133 Q {fx-67} 79 {fx-28} 88 Q {fx} 100 {fx+28} 88 "
           f"Q {fx+65} 78 {fx+67} 135 Q {fx+63} 183 {fx} 181 Q {fx-65} 183 {fx-69} 133 Z",
           yellow, INK, 4)
    p.ellipse(fx, 137, 61, 39, "#e7bc7c", None)
    p.hatch(fx-36,163,5,-12,8)
    p.hatch(fx+19,162,3,-8,5)
    _face(p, fx+4 if side else fx, 131, 33 if side else 36, pose, side)
    for x, y in ((cx-67, 83), (cx-56, 73), (cx+61, 82)):
        p.ellipse(x, y, 3, 4, CREAM, None)
    for x in (cx-55, cx+52):
        p.poly([(x-12,163),(x+7,166),(x+12,185),(x+5,203),(x-6,197),
                (x-11,200),(x-13,178)], soot, INK, 4)
        p.poly([(x-9,167),(x+5,168),(x+8,183),(x-9,186)], tangerine, None)
        p.hatch(x-7,183,2,-11,4)
    p.c.restore()


_PAINTERS = {"rook": _rook, "rocky": _rocky, "leif": _leif, "lavae": _lavae}


def draw(p, species, view, pose):
    _PAINTERS[species](p, view == "side", view == "back", pose)
