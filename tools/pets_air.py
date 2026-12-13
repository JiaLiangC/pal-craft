"""Original companion plumage and wings, drawn in 256px model coordinates."""
import re


INK = "#251b1a"
CREAM = "#e4cda2"
GOLD = "#d4a45a"
ORANGE = "#945236"


def _pair(p, outline, fill, stroke=INK, width=5):
    """Reflect the absolute control points around the breastbone."""
    p.path(outline, fill, stroke, width)
    coords = iter(re.findall(r"[A-Z]|-?\d+", outline))
    mirror = []
    for token in coords:
        if token.isalpha():
            mirror.append(token)
        else:
            mirror.extend((str(256 - int(token)), next(coords)))
    p.path(" ".join(mirror), fill, stroke, width)


def _shade(p, x, y, dx, dy, n=5, color="#46302a", gap=3):
    for i in range(n):
        off = (i % 3) - 1
        p.line([(x+i*gap, y+off), (x+i*gap+dx, y+dy-off)], color, 1.3)


def _eyes(p, left, right, y, size, pose):
    for x, sign in ((left, -1), (right, 1)):
        r = size - (1 if sign == 1 and left + right > 270 else 0)
        p.eye(x, y, r, pose)
        if pose != "sleep":
            brow = y-r-5
            slant = 7 if pose == "effort" else -2
            p.poly([(x-sign*r, brow+slant), (x-sign*2, brow-4),
                    (x+sign*(r+2), brow+1), (x+sign, brow-1)], INK, None)
        p.line([(x+sign*(r-2), y+9), (x+sign*(r+4), y+13)], "#4a322b", 1.5)
        p.line([(x+sign*(r-5), y+11), (x+sign*r, y+16)], "#4a322b", 1)


def _beak(p, x, y, pose, side, size=1):
    def at(points):
        return [(x + a*size, y + b*size) for a, b in points]
    if pose == "effort":
        p.ellipse(x, y + 8, 11*size, 16*size, "#542c26", INK, 4)
        p.ellipse(x, y + 14, 7*size, 5*size, "#bc6953", None)
    else:
        p.poly(at([(-12, 1), (0, 14), (14, 1)]), ORANGE, INK, 4)
    p.poly(at([(-17, 0), (-4, -10), (7, -8), (23 if side else 17, 0),
               (1, 6)]), GOLD, INK, 4)
    p.line(at([(-5, -3), (0, -5), (4, -4)]), "#ecd096", 2)
    p.line(at([(-8, -1), (-5, -2)]), INK, 2)


def _feet(p, side):
    for x in ((92, 161) if side else (93, 163)):
        d = 1 if side or x > 128 else -1
        p.poly([(x-9*d, 212), (x+6*d, 211), (x+11*d, 219), (x+25*d, 219),
                (x+34*d, 226), (x+15*d, 224), (x+20*d, 232), (x+3*d, 226),
                (x-17*d, 230), (x-7*d, 220)], "#a66842", INK, 3.5)
        p.line([(x, 216), (x+7*d, 222)], "#4d2c22", 2)


def _crow(p, view, pose):
    side = view == "side"
    _feet(p, side)
    for x in (93, 163):
        p.line([(x-5, 190), (x, 214)], INK, 9)
        p.line([(x-4, 200), (x-2, 213)], "#a67c57", 3)
    if side:
        p.path("M 91 175 L 17 158 L 34 177 L 13 178 L 59 199 L 90 195 Z", "#322e39")
        p.path("M 25 164 L 61 174 L 79 186 L 43 178 Z", "#676271", None)
        _shade(p, 39, 184, 8, 7, 6, INK)
    p.path("M 79 99 Q 52 124 56 151 L 45 160 L 59 158 Q 58 182 84 196 "
           "L 82 203 L 110 199 L 126 209 L 134 202 Q 200 202 200 155 L 208 151 L 198 138 Q 195 102 167 91 Z",
           "#35303a")
    if view != "back":
        p.path("M 92 131 Q 158 109 189 128 L 196 154 Q 198 175 179 188 L 177 181 L 159 195 "
               "L 161 187 L 137 200 L 130 190 L 114 192 Q 90 177 92 131 Z", "#534e58", None)
        for x, y in ((125, 161), (151, 168), (170, 154), (165, 181)):
            p.poly([(x-8, y-5), (x, y), (x+5, y-8), (x+2, y+4)], "#a19885", None)
        _shade(p, 107, 182, 10, 12, 6, INK)
    else:
        p.path("M 101 152 L 82 216 L 112 211 L 121 219 L 126 204 L 139 221 L 171 211 L 153 154 Z", "#403843")
        p.line([(127, 172), (123, 198)], INK, 3)
        _shade(p, 96, 202, 7, -25, 6, INK)
    wing = "M 76 110 Q 27 142 26 201 L 48 187 L 45 200 L 70 184 L 70 192 Q 103 168 104 116 Z"
    if side:
        p.path("M 130 128 Q 106 112 72 123 L 25 181 L 47 178 L 32 190 L 65 185 "
               "L 55 196 Q 121 182 130 128 Z", "#484552")
        p.path("M 47 173 Q 81 133 101 142 L 125 136 L 112 154 L 94 154 L 76 169 L 82 158 Z", "#757785", None)
        p.path("M 45 180 L 92 161 M 66 185 L 104 166", None, INK, 2)
        _shade(p, 89, 129, -14, 14, 9, INK)
    else:
        _pair(p, wing, "#454250")
        _pair(p, "M 43 174 Q 52 135 91 132 L 77 155 L 71 151 L 58 167 L 59 158 Z", "#6d727f", None)
        _pair(p, "M 49 186 L 71 158 M 69 183 L 86 155", None, INK, 2)
        _shade(p, 50, 153, 11, -19, 6, INK)
    p.path("M 92 44 L 62 23 L 102 30 L 89 12 L 128 26 L 164 12 L 148 33 L 175 28 "
           "L 158 44 Q 204 53 200 101 L 214 113 L 196 114 L 207 130 L 178 127 "
           "Q 158 150 130 142 L 121 153 L 110 140 L 98 145 L 92 133 L 56 140 "
           "L 64 126 L 38 126 L 55 107 L 42 110 Q 46 54 92 44 Z", "#37333c")
    p.path("M 54 93 Q 65 53 104 48 L 82 31 L 115 40 L 103 23 L 130 36 L 152 23 L 135 44 "
           "Q 175 44 191 77 L 169 66 L 170 76 L 137 64 L 133 73 L 106 62 Z", "#605e66", None)
    p.path("M 69 74 L 93 54 L 126 49 L 111 57 L 121 58 Z", "#958f89", None)
    _shade(p, 59, 112, 13, -22, 5, "#211a1f")
    _shade(p, 100, 133, 14, -14, 8, INK)
    if view == "back":
        _pair(p, "M 74 94 L 98 107 L 101 98 L 113 127 L 85 111 Z", "#666370", None)
        return
    x = 160 if side else 128
    for eye in ((125, 184) if side else (96, 160)):
        p.path(f"M {eye-17} 89 Q {eye-10} 73 {eye+12} 79 L {eye+14} 96 "
               f"L {eye+2} 103 L {eye-15} 97 Z", "#756b67", None)
    _eyes(p, 125 if side else 96, 184 if side else 160, 89, 13, pose)
    if side:
        p.path("M 145 104 Q 183 84 229 116 L 202 116 L 178 126 Z", "#ae8751", INK, 4)
        p.path("M 152 105 Q 176 95 217 112 L 178 109 Z", "#e4c184", None)
        p.line([(157, 111), (184, 113), (221, 115)], INK, 2)
        p.line([(161, 103), (167, 102)], INK, 3)
        if pose == "effort":
            p.poly([(155, 110), (211, 117), (182, 136)], "#844339", INK, 3)
    else:
        _beak(p, x, 109, pose, side, 1.42)


def _penguin(p, view, pose):
    side = view == "side"
    _feet(p, side)
    _pair(p, "M 76 96 Q 19 119 17 190 L 36 183 L 41 189 L 71 156 Z", "#343841")
    _pair(p, "M 24 178 Q 36 129 61 122 L 45 154 L 51 148 Z", "#677275", None)
    p.path("M 96 36 L 85 18 L 115 26 L 112 12 L 135 23 L 166 14 L 152 32 "
           "Q 196 44 192 100 L 206 121 L 195 115 L 203 138 L 197 135 Q 222 204 157 217 "
           "L 129 215 L 117 221 L 86 211 Q 37 204 56 141 L 49 146 L 59 118 L 48 121 "
           "L 62 97 Q 60 54 96 36 Z", "#2f353e")
    p.path("M 67 80 Q 74 42 116 37 L 106 28 L 125 32 L 146 25 L 138 34 "
           "Q 177 38 184 65 L 157 52 L 132 64 L 108 48 Z", "#59686b", None)
    p.path("M 79 59 Q 98 40 130 40 L 111 46 L 115 50 Z", "#8a9b96", None)
    _shade(p, 62, 161, 5, 14, 5, INK)
    if view == "back":
        p.path("M 76 102 L 94 114 L 100 109 L 117 139 L 96 130 L 78 136 Z", "#586065", None)
        p.path("M 112 182 L 91 210 L 116 206 L 128 223 L 157 208 L 139 181 Z", "#29272f")
        _shade(p, 86, 204, 10, -18, 6, INK)
        _shade(p, 153, 188, 10, -13, 5, INK)
        return
    if side:
        p.path("M 104 114 Q 79 75 122 64 Q 142 62 159 80 Q 183 56 189 88 L 190 113 L 196 130 "
               "L 190 127 Q 221 194 164 211 Q 101 222 85 190 L 96 146 L 89 149 Z", "#ad9580", None)
        p.path("M 106 110 Q 87 78 122 68 L 142 71 L 161 86 Q 178 64 186 86 L 184 113 "
               "Q 213 173 176 195 L 156 202 L 160 195 Q 119 215 98 184 L 111 130 Z", CREAM, None)
        p.path("M 85 118 Q 42 134 54 197 Q 84 184 100 148 L 91 151 L 101 130", "#3e4650")
        _shade(p, 61, 178, 6, -17, 5, INK)
    else:
        p.path("M 128 74 Q 83 42 69 87 L 73 114 L 62 132 L 70 130 Q 39 197 102 210 L 124 216 "
               "Q 216 208 185 133 L 193 139 L 183 110 Q 194 40 128 74 Z", "#b29981", None)
        p.path("M 128 80 Q 89 47 78 83 L 81 103 L 72 118 L 78 119 Q 58 171 92 191 L 91 184 "
               "Q 120 218 159 193 L 154 202 Q 202 186 176 121 L 184 126 L 177 104 Q 195 48 128 80 Z",
               CREAM, None)
        _shade(p, 74, 173, 8, 18, 4)
    x = 156 if side else 128
    _eyes(p, 127 if side else 97, 176 if side else 159, 100, 12, pose)
    _beak(p, x, 114, pose, side, .99)
    _shade(p, x-25, 128, 6, 6, 6, "#805f47")
    _shade(p, x-22, 193, 10, 12, 8, "#795944")
    p.path(f"M{x-14} 153 L{x-5} 160 L{x+4} 151 M{x+9} 169 L{x+14} 174 L{x+20} 165",
           None, "#876549", 2)


def _tallbird(p, view, pose):
    side = view == "side"
    for x in (91, 160):
        p.line([(x+8, 131), (x-9, 178), (x, 218)], INK, 12)
        p.line([(x+8, 131), (x-9, 178), (x, 218)], "#b07644", 6)
        for y in (162, 170, 191, 198, 206):
            p.line([(x-10, y), (x-3, y-2)], INK, 1.8)
    _feet(p, side)
    p.path("M 119 48 Q 63 18 74 12 L 110 22 L 109 12 L 128 39 Q 143 8 175 13 L 156 33 L 183 27 L 146 52 Z", "#47706a")
    p.line([(91, 21), (116, 37)], "#b5b178", 3)
    p.line([(161, 20), (139, 40)], "#b5b178", 2)
    if side:
        p.path("M 74 109 L 18 82 L 38 113 L 11 116 L 44 135 L 35 147 L 88 131 Z", "#41554e")
    p.path("M 66 73 Q 88 35 124 44 L 146 38 L 140 44 Q 187 45 196 79 L 214 73 L 201 96 "
           "L 219 99 L 206 110 L 215 123 L 185 120 Q 174 145 146 148 L 151 157 L 132 151 "
           "L 117 160 L 113 150 L 78 152 L 81 144 L 43 132 L 58 128 L 36 107 L 49 107 "
           "L 43 86 L 71 91 L 54 71 Z", "#955537")
    p.path("M 67 93 Q 76 55 123 49 L 162 50 L 155 54 Q 185 56 192 95 L 201 114 L 189 110 "
           "Q 180 134 157 138 L 160 129 L 127 150 L 101 137 L 102 144 Q 70 133 67 93 Z",
           "#c18848", None)
    p.path("M 71 85 Q 92 52 148 53 L 117 65 L 102 62 L 107 68 Z", "#eac078", None)
    _shade(p, 80, 131, 9, 12, 6)
    _shade(p, 149, 142, 7, -9, 5)
    if view == "back":
        _pair(p, "M 76 84 Q 29 88 26 142 L 43 132 L 42 146 Q 88 127 84 101 Z", "#374e4c")
        p.path("M 92 114 L 123 107 L 165 116 L 171 155 L 144 144 L 128 166 L 109 147 L 88 153 Z", "#48635a")
        p.poly([(110, 123), (128, 131), (147, 123), (128, 146)], "#8b9e82", None)
        return
    if side:
        p.path("M 93 79 Q 50 84 25 148 L 46 137 L 44 151 L 85 126 L 81 132 L 104 107", "#374e4c")
        p.path("M 42 132 Q 64 94 94 96 L 74 115 L 77 105 Z", "#8a9b7c", None)
        _shade(p, 48, 129, 12, -13, 4, INK)
    else:
        _pair(p, "M 71 90 Q 42 77 20 151 L 40 137 L 39 148 Q 65 136 76 113", "#374e4c")
        _pair(p, "M 37 126 Q 57 88 66 100 L 52 119 L 50 113 Z", "#839185", None)
    x = 151 if side else 128
    p.path(f"M{x-34} 106 L{x-16} 97 L{x+31} 98 L{x+39} 119 L{x+7} 139 L{x+11} 131 "
           f"L{x-8} 139 L{x-37} 115 Z", "#dcb174", None)
    _eyes(p, 117 if side else 96, 179 if side else 160, 87, 14, pose)
    _beak(p, x, 108, pose, side, 1.32)


def _antennae(p, x, y, color):
    for d in (-1, 1):
        end = x + d*40
        p.path(f"M {x+d*16} {y} L {x+d*21} {y-27} L {end} {y-43}", None, INK, 4)
        p.ellipse(end, y-43, 5, 7, color, INK, 3)
        p.ellipse(end-1, y-46, 2, 2, CREAM, None)


def _smile(p, x, y, pose):
    if pose == "effort":
        p.ellipse(x, y, 7, 5, "#9a5143", INK, 3)
    elif pose != "sleep":
        p.path(f"M {x-9} {y} Q {x+2} {y+6} {x+9} {y-3}", None, INK, 3)


def _bee(p, view, pose):
    side = view == "side"
    center = 160 if side else 128
    wing = "M 104 137 Q 31 107 15 39 Q 76 26 104 137 Z"
    inner = "M 89 116 Q 41 83 26 49 Q 68 48 89 116 Z"
    veins = "M 26 49 L 69 99 L 58 58 M 52 79 L 34 72 M 69 99 L 83 90"
    if side:
        p.path("M 87 122 Q 66 59 123 23 Q 149 77 103 127 Z", "#889a90")
        p.path(wing, "#9baaa2")
        p.path(inner, "#dbd3b0", None)
        p.path(veins, None, "#575346", 1.8)
    else:
        _pair(p, wing, "#9baaa2")
        _pair(p, inner, "#dbd3b0", None)
        _pair(p, veins, None, "#575346", 1.8)

    for x in ((86, 137) if side else (105, 151)):
        d = -1 if x < 112 else 1
        p.line([(x, 184), (x+15*d, 204), (x+10*d, 222), (x+17*d, 229)], INK, 7)
    if side:
        p.poly([(45, 154), (12, 189), (56, 179)], "#553534", INK, 4)
        p.path("M 28 180 Q 43 119 113 122 Q 183 143 156 183 Q 122 228 28 180 Z", "#423035")
        p.path("M 61 137 Q 38 164 61 193 L 89 201 Q 56 157 85 128 Z", "#bf8343", None)
        p.path("M 108 128 Q 87 161 116 199 L 142 191 L 133 135 Z", GOLD, None)
        _shade(p, 65, 182, 6, 14)
    else:
        p.poly([(106, 196), (128, 231), (150, 193)], "#523643")
        p.path("M 62 128 L 193 128 Q 191 208 128 216 Q 65 205 62 128 Z", "#443033")
        p.path("M 69 144 Q 105 161 186 144 L 181 165 Q 134 187 76 165 Z", GOLD, None)
        p.path("M 86 183 Q 131 200 170 183 Q 128 225 86 183 Z", "#b8793a", None)
        _shade(p, 93, 190, 8, 9)
    p.path(f"M {center-62} 90 Q {center-60} 62 {center-19} 56 L {center-36} 39 "
           f"L {center-7} 49 L {center+8} 34 L {center+15} 50 "
           f"Q {center+59} 52 {center+61} 96 L {center+72} 110 L {center+60} 110 L {center+70} 132 "
           f"L {center+52} 126 L {center+47} 148 L {center+33} 144 L {center+36} 163 L {center+19} 156 "
           f"L {center+6} 164 L {center-11} 155 L {center-27} 162 L {center-29} 151 "
           f"L {center-64} 143 L {center-60} 130 L {center-78} 136 L {center-63} 106 L {center-77} 95 Z", "#a96330")
    p.ellipse(center, 102, 59, 46, "#d39e4f", None)
    p.path(f"M {center-52} 96 Q {center-39} 52 {center+2} 60 L {center-19} 68 "
           f"L {center-9} 69 L {center-32} 76 L {center-31} 81 Z", "#ecd399", None)
    _antennae(p, center, 68, "#935430")
    _shade(p, center-53, 130, 10, 11, 6)
    _shade(p, center+8, 148, 6, -11)
    if view == "back":
        _pair(p, "M 86 103 L 106 121 L 108 110 L 120 135 Z", ORANGE, None)
        return
    x = center + (11 if side else 0)
    _eyes(p, x-28, x+28, 98, 13, pose)
    _smile(p, x, 119, pose)
    for dx in (-10, 0, 10):
        p.ellipse(x+dx, 73 if dx else 68, 2, 3, "#915026", None)
    for d in (-1, 1):
        p.line([(x+d*37, 148), (x+d*51, 161), (x+d*45, 178), (x+d*52, 182)], INK, 7)
        p.ellipse(x+d*49, 169, 5, 9, "#593933", INK, 3)


def _butterfly(p, view, pose):
    side = view == "side"
    x = 156 if side else 128
    back = view == "back"
    outer = "#392c34"
    aqua = "#5a8b7e" if not back else "#5c7579"
    coral = "#995457" if not back else "#83575c"
    if side:
        p.path("M 151 144 Q 173 48 237 31 L 231 53 L 240 47 L 223 94 L 200 129 "
               "Q 242 156 213 179 L 218 219 L 199 187 L 175 185 Z", aqua)
        p.path("M 175 124 L 208 58 L 224 51 L 203 99 Z", "#b1b07d", None)
        p.path("M 172 131 Q 223 145 209 177 L 193 189 Z", coral, outer, 4)

    def wing(path, fill, stroke=INK, width=5):
        if side:
            nums = iter(re.findall(r"[A-Z]|-?\d+", path))
            expanded = []
            for token in nums:
                if token.isalpha():
                    expanded.append(token)
                else:
                    expanded.extend((str(int(token)*5//4), next(nums)))
            p.path(" ".join(expanded), fill, stroke, width)
        else:
            _pair(p, path, fill, stroke, width)
    wing("M 120 122 Q 79 101 20 124 L 30 143 L 20 156 L 47 183 L 36 226 "
         "L 67 190 L 78 201 L 102 176 Z", outer)
    wing("M 108 128 L 35 127 L 43 147 L 33 150 L 57 175 L 49 199 L 66 175 L 78 188 Z",
         coral, None)
    wing("M 101 136 L 36 131 L 50 156 L 69 175 L 86 157 Z", "#b97a51", None)
    wing("M 85 119 C 45 111 13 60 11 24 L 31 29 L 26 20 Q 88 36 114 130 Z", outer)
    wing("M 102 126 Q 49 102 25 38 Q 76 47 96 101 Z", aqua, None)
    wing("M 94 108 L 47 48 Q 79 57 94 108 Z", "#b8b989", None)
    wing("M 107 132 L 69 91 L 45 85 M 69 91 L 66 67 M 110 133 L 70 121 L 41 113 "
         "M 89 133 L 87 159 L 74 180 M 88 155 L 69 175", None, outer, 3)
    wing("M 42 52 L 52 39 L 64 55 L 55 69 Z", "#ca9954", INK, 3)
    wing("M 53 145 Q 64 127 78 140 Q 90 159 68 166 Q 55 164 53 145 Z", outer, None)
    wing("M 61 145 L 69 140 L 76 148 L 68 158 Z", CREAM, None)
    for cx, cy in ((25, 34), (30, 69), (45, 92), (33, 159), (46, 174), (79, 192)):
        for pos in ((cx*5//4,) if side else (cx, 256-cx)):
            p.ellipse(pos, cy, 2, 3, CREAM, None)
    _shade(p, 51, 86, 10, 14, 6, INK)
    _shade(p, 187 if side else 176, 97, 9, -16, 6, INK)
    p.path(f"M {x-21} 129 Q {x-29} 197 {x} 224 Q {x+21} 197 {x+21} 129 Z", "#493438")
    p.path(f"M {x-20} 168 Q {x} 181 {x+18} 168 L {x+16} 182 Q {x} 196 {x-17} 182 Z",
           "#b76c49", None)
    p.path(f"M {x-12} 194 Q {x} 200 {x+12} 194 L {x} 212 Z", "#cc9d61", None)
    _antennae(p, x, 80, "#c68d45")
    p.path(f"M {x-42} 110 Q {x-42} 83 {x-16} 72 L {x-24} 59 L {x-6} 67 L {x+4} 54 L {x+10} 69 "
           f"Q {x+43} 72 {x+43} 114 L {x+49} 129 L {x+38} 128 L {x+30} 148 L {x+17} 144 "
           f"L {x+12} 157 L {x} 151 L {x-15} 158 L {x-20} 147 L {x-39} 139 L {x-35} 130 "
           f"L {x-51} 136 Z", "#6f544f")
    if back:
        p.ellipse(x, 105, 36, 29, "#856963", None)
        _shade(p, x-30, 116, 9, 16)
        return
    x += 5 if side else 0
    p.ellipse(x, 112, 37, 32, "#c29474", None)
    p.ellipse(x, 124, 29, 17, "#dac093", None)
    _eyes(p, x-18, x+18, 108, 10, pose)
    _smile(p, x, 129, pose)
    _shade(p, x-23, 138, 8, 7, 4)
    for d in (-1, 1):
        p.line([(x+d*17, 147), (x+d*28, 164), (x+d*24, 180)], INK, 5)


def draw(p, species, view, pose):
    artists = {"crow": _crow, "penguin": _penguin, "tallbird": _tallbird,
               "bee": _bee, "butterfly": _butterfly}
    artists[species](p, view, pose)
