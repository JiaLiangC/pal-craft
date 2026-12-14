"""Brush shapes for the orchard crew, in the companion atlas' 256-unit space."""
import re
from math import sin, pi
from random import Random


INK = "#261d1a"
MILK = "#dec59b"


def _pair(p, path, color, stroke=INK, width=3.8):
    """Draw a left feature and its counterpart across the meridian."""
    p.path(path, color, stroke, width)
    mirror = re.sub(r"(\d+) (\d+)", lambda m: f"{256-int(m[1])} {m[2]}", path)
    p.path(mirror, color, stroke, width)


def _features(p, side, pose, height, distance, radius):
    left, right = (128, 128 + distance * 1.69) if side else (128-distance, 128+distance)
    for x, sign in [(left, -1), (right, 1)]:
        p.eye(x, height, radius * (.84 if side and sign == 1 else 1), pose)
        p.hatch(x-5, height+radius+7, -4, 5, 4)
        if pose == "effort":
            p.line([(x-11, height-radius-6+sign*5), (x+9, height-radius-6-sign*4)], INK, 3.2)
        else:
            p.path(f"M {x-12} {height-13} Q {x-6} {height-20} {x+12} {height-14} Q {x-4} {height-17} {x-12} {height-13} Z", INK, None)


def _paws(p, side, coat, hoof):
    for x in ((92, 186, 43, 139) if side else (79, 155)):
        p.path(f"M {x-12} 175 L {x+13} 181 L {x+10} 212 L {x+14} 219 L {x-12} 224 L {x-10} 208 Z", coat, INK, 3.5)
        p.path(f"M {x-11} 211 L {x+9} 207 L {x+24} 218 L {x+26} 228 L {x+9} 229 L {x+4} 221 L {x+3} 231 L {x-16} 229 Z", hoof, INK, 4)
        p.path(f"M {x-10} 217 L {x+4} 216 L {x+1} 229 L {x-15} 227 Z", INK, None)
        p.hatch(x-9, 214, 4, -8, 5)
        p.line([(x+11, 216), (x+17, 219)], coat, 1.7)


def _pig_other(p, back, pose, hatch):
    skin, shade, dark, cream = "#c68c70", "#945e50", "#4f332e", "#ead0a0"
    if back:
        p.path("M 87 143 Q 123 157 171 146 Q 198 208 128 206 L 124 209 L 117 204 Q 103 209 86 195 Z", shade, None)
        twist = "M 134 168 Q 133 180 115 179 C 91 177 103 193 113 190 Q 126 183 111 171 Q 100 163 92 175"
        p.path(twist, None, INK, 8)
        p.path(twist, None, skin, 3.8)
        hatch(142, 204, 5, -10)
    _pair(p, "M 78 60 Q 65 32 18 34 L 23 51 L 18 51 Q 27 78 67 91 Z", skin, INK, 4)
    if not back:
        _pair(p, "M 72 64 Q 56 41 28 42 Q 34 66 66 78 Z", "#7f4133", None)
        _pair(p, "M 30 43 Q 44 45 56 53 M 41 63 L 49 70", None, INK, 1.5)
    p.path("M 61 63 Q 75 40 109 37 L 94 29 L 111 31 Q 107 22 92 14 Q 116 15 129 29 Q 141 14 160 16 L 145 27 L 158 27 L 149 36 Q 186 40 197 66 L 203 63 L 200 78 L 204 77 Q 224 121 192 134 L 194 140 L 158 149 L 157 153 L 145 149 Q 117 156 88 143 L 86 147 L 62 132 L 59 135 L 46 114 L 51 115 L 48 98 L 54 99 Q 47 78 61 63 Z", skin, INK, 4.3)
    p.path("M 63 65 L 64 87 L 69 84 Q 67 132 149 140 L 180 134 L 188 136 L 160 145 Q 108 156 85 135 L 84 140 L 58 118 L 59 108 L 52 103 Z", shade, None)
    p.path("M 82 51 L 110 39 L 99 28 L 122 37 L 149 35 L 141 42 L 165 49 L 123 47 L 128 52 Z", "#e2b18a", None)
    p.path("M 57 76 Q 63 51 88 49 L 83 57 L 103 54 L 89 65 L 91 69 L 77 69 L 65 82 Z", "#774033", None)
    p.path("M 113 24 L 128 34 L 142 22 M 131 31 L 135 25 M 118 64 L 134 61", None, dark, 1.7)
    hatch(60, 104, 5, -12, 5)
    hatch(172, 137, 7, -10, 6)
    hatch(101, 144, 5, -8, 7)
    if back:
        p.path("M 78 95 Q 82 104 99 110 L 97 100 Q 123 124 146 104 L 137 119 L 163 117 Q 97 145 78 95 Z", shade, None)
        hatch(114, 127, 5, -12, 7)
        return
    _pair(p, "M 76 124 Q 94 148 128 137 L 128 132 L 97 132 Z", dark, None)
    _pair(p, "M 78 109 Q 73 128 99 136 L 108 131 Q 85 124 84 115 L 82 118 Z", cream, INK, 2.8)
    _pair(p, "M 70 95 L 79 96 M 72 101 L 77 100 M 83 125 L 85 127", None, dark, 1.4)
    _pair(p, "M 73 73 Q 86 57 102 65 Q 86 64 73 73 Z" if pose != "effort"
          else "M 72 60 Q 84 62 101 72 L 99 75 Z", INK, None)
    for x in (90, 166):
        p.eye(x, 83, 10, pose)
        p.ellipse(x-4, 106, 1.75, 1.75, dark, None)
        p.ellipse(x+3, 102, 1.5, 1.5, dark, None)
    p.path("M 89 105 Q 92 89 117 89 Q 144 86 166 101 Q 170 131 136 135 Q 91 138 89 105 Z", "#dda981", INK, 3)
    p.path("M 94 115 Q 118 133 164 115 Q 156 131 128 134 Q 100 134 94 115 Z", shade, None)
    p.path("M 97 108 C 97 79 157 79 158 107 Q 161 128 129 128 Q 97 128 97 108 Z", "#b46959", INK, 3.4)
    p.path("M 102 101 Q 111 82 150 97 Q 110 95 102 101 Z", "#d99273", None)
    p.path("M 103 115 Q 128 123 155 112 Q 151 126 132 126 Q 110 126 103 115 Z", "#874236", None)
    for x in (115, 141):
        p.ellipse(x, 108, 4.5, 7.3, INK, None)
    hatch(103, 129, 4, -5, 5, 2.1)


def _pig(p, side, back, pose):
    rng = Random(64)
    ink = "#261d1a"
    dark = "#4f332e"
    shade = "#945e50"
    skin = "#c68c70"
    lit = "#e2b18a"
    cream = "#ead0a0"

    def shape(path, color, weight=3.6, edge=ink):
        p.path(path, color, edge, weight)

    def wash(path, color):
        p.path(path, color, None)

    def stroke(path, w=1.5, color=ink):
        shape(path, None, w, color)

    def hatch(x, y, dx, dy, n=5, gap=2.4, color=dark):
        for i in range(n):
            a, b = x+gap*i+rng.uniform(-.4,.4), y+rng.uniform(-1.8,1.8)
            t = .52+.48*sin(pi*(i+1)/(n+1))
            p.poly([(a,b),(a+dx*t,b+dy*t),(a+rng.uniform(.8,1.65),b+.4)],color,None)

    # Curled tail, bent back leg, mismatched split hooves.
    curve = "M 82 189 C 63 189 57 169 44 168 C 25 166 28 188 42 185 C 57 181 46 156 27 164 Q 21 166 19 173"
    if side:
        stroke(curve,8,ink)
        stroke(curve,3.6,skin)
        stroke("M 22 168 Q 30 158 41 167",1,lit)
    shape("M 134 187 L 174 180 Q 176 200 166 211 L 171 222 L 138 224 L 140 207 Z",shade)
    shape("M 139 211 Q 155 215 166 207 L 181 217 L 184 225 L 166 227 L 160 221 L 160 227 L 135 228 Z",dark)
    wash("M 141 217 L 157 217 L 159 226 L 136 227 Z",ink)
    stroke("M 166 212 L 178 218 M 146 216 L 153 215",1.9,shade)
    shape("M 78 178 L 119 192 Q 104 206 106 214 L 110 224 L 79 226 L 81 210 Q 69 204 78 178 Z",skin)
    wash("M 76 190 L 111 194 L 105 212 L 98 209 L 91 215 L 82 210 Z",shade)
    shape("M 80 211 Q 92 217 105 212 Q 120 214 122 229 L 105 231 L 99 223 L 98 232 L 73 230 Z",dark)
    wash("M 78 219 L 98 218 L 96 232 L 74 230 Z",ink)
    stroke("M 83 217 L 92 218 M 106 217 L 114 221",2,shade)
    hatch(79,210,4,-7,5)
    # Tuck both forelegs under the load in the carrying frames.
    c = p.c
    busy = p.action in ("timber", "bundle", "load", "chop_up", "chop_down")
    c.save()
    if busy:
        c.translate(-27, -19)
    # Far arm.
    shape("M 156 119 Q 194 131 195 158 L 200 156 L 194 168 L 196 178 L 173 188 L 149 149 Z",shade)
    shape("M 174 174 L 195 169 Q 206 183 197 193 L 191 187 L 189 196 L 178 197 Z",dark)
    hatch(188,170,-4,-10,3)
    c.restore()
    # Pear-shaped torso and a pale, irregular chest blaze.
    shape("M 86 113 Q 112 103 156 117 Q 175 130 176 151 C 202 187 171 207 146 209 L 147 213 L 131 209 L 126 213 L 123 208 Q 83 209 69 194 L 66 197 L 67 186 L 60 190 Q 73 157 68 142 Z",skin,4.4)
    wash("M 76 140 Q 123 145 163 138 L 169 160 L 161 156 L 163 162 L 155 157 Q 96 156 104 181 Q 117 211 168 201 Q 134 215 97 203 L 68 193 Z",shade)
    wash("M 149 147 Q 177 151 179 176 Q 184 201 148 206 Q 118 205 119 180 L 122 184 L 122 173 L 127 175 Q 130 153 149 147 Z","#d6ab82")
    stroke("M 142 186 Q 148 190 151 184 M 145 187 L 147 190",1.7,dark)
    hatch(117,202,-7,-10,7,2.2)
    hatch(154,205,6,-7,5,2.1,shade)
    wash("M 88 126 Q 143 158 174 144 Q 155 169 103 153 L 88 164 Z",dark)
    c.save()
    if busy and not p.action.startswith("chop"):
        c.translate(300, 0)
    elif busy:
        c.translate(80, 145)
        c.rotate(-1.15)
        c.translate(-80, -145)
    # Tufted, weight-bearing forearm.
    shape("M 80 120 Q 63 125 58 147 L 53 145 L 56 159 L 51 156 L 57 168 Q 56 180 68 190 L 92 183 Q 105 173 98 149 L 103 153 L 98 137",skin,3.8)
    wash("M 65 134 L 84 133 L 97 148 Q 80 139 69 155 L 65 152 L 66 173 L 59 167 Z",shade)
    wash("M 69 145 Q 74 134 88 143 L 78 145 L 73 151 Z",lit)
    stroke("M 68 160 L 67 170 M 73 162 L 74 167 M 90 164 L 94 159",1.1,dark)
    shape("M 58 175 Q 71 183 94 173 Q 103 188 92 201 L 81 193 L 79 203 Q 58 201 58 175 Z",dark,3.4)
    wash("M 60 179 L 73 188 L 79 200 L 66 198 Z",ink)
    stroke("M 70 184 L 75 186 M 87 181 L 93 185",1.6,shade)
    hatch(69,180,5,-10,6)
    c.restore()
    if not side:
        _pig_other(p, back, pose, hatch)
        return

    # Far ear with a torn tip.
    shape("M 154 54 Q 167 22 210 25 L 206 38 L 199 38 L 204 43 L 188 69 L 164 78 Z",skin)
    wash("M 167 56 Q 179 35 201 32 L 189 55 L 177 65 Z","#814233")
    stroke("M 175 46 Q 192 30 205 31 M 191 45 L 185 54",1.6,dark)
    # Skull, crown, jowls.
    head = "M 68 84 Q 59 47 104 37 L 94 29 L 111 31 Q 107 22 92 14 Q 116 15 129 29 Q 141 14 160 16 L 145 27 L 158 27 L 149 36 Q 179 37 188 66 L 193 62 L 191 76 L 197 74 L 195 87 Q 210 105 202 122 Q 198 139 168 144 L 156 151 L 155 147 Q 125 154 101 141 L 99 146 L 83 135 L 81 139 L 63 119 L 58 122 L 61 109 L 53 111 Q 56 99 68 84 Z"
    shape(head,skin,4.5)
    wash("M 69 87 L 84 65 Q 73 100 94 108 L 89 110 Q 115 140 170 134 L 193 126 Q 169 151 125 146 L 114 141 L 112 144 L 91 131 L 85 133 L 67 116 L 61 118 L 65 106 L 58 108 Z",shade)
    wash("M 104 41 Q 123 36 139 41 L 140 33 Q 171 36 181 63 L 172 58 Q 162 44 139 50 L 145 45 Q 123 48 101 58 Z",lit)
    wash("M 94 28 L 113 32 L 101 17 L 119 30 L 129 36 L 108 36 Z",dark)
    wash("M 73 59 Q 81 40 102 40 L 110 45 L 106 49 L 115 47 Q 109 64 96 66 L 99 70 L 83 67 Z","#7a4436")
    stroke("M 85 43 L 103 35 M 109 34 L 101 30 M 117 22 L 126 32 M 137 29 L 145 22",1.2)
    hatch(90,65,4,-13,6,2.5,dark)
    hatch(85,130,9,-12,9,2.2)
    hatch(102,139,8,-8,6,2)
    hatch(128,146,3,-6,7,2, dark)
    # Near ear.
    shape("M 85 64 Q 73 38 26 38 L 33 55 L 26 54 Q 36 82 58 88 L 73 97 L 72 87 L 84 88",skin,4.1)
    wash("M 34 45 Q 68 48 79 79 L 72 76 L 70 87 Q 49 84 34 45 Z","#974c40")
    wash("M 40 49 Q 63 52 77 73 Q 62 62 59 75 Z","#672f2b")
    stroke("M 39 48 Q 66 53 74 69 M 72 79 L 78 84 M 27 37 L 50 38",1.6)
    hatch(47,76,-4,-11,5,2.4)
    # Small ink eyes under asymmetrical eyebrows; no gloss, cheeks or heart.
    for x,y,rx in [(113,82,9),(176,78,7.5)]:
        if pose in ("blink", "sleep"):
            stroke(f"M {x-rx} {y-1} Q {x} {y+9} {x+rx} {y-1}", 2.8)
            continue
        p.ellipse(x,y+1,rx+2,12,shade,None)
        p.ellipse(x,y,rx,10.5,"#f2dfb7",ink,2.6)
        p.ellipse(x+2.2,y+.6,rx*.6,7.9,ink,None)
        p.ellipse(x+1,y-3.1,1.6,1.6,"#f9ebc8",None)
    if pose == "effort":
        wash("M 96 59 Q 113 65 125 74 L 116 73 Z", ink)
        wash("M 165 71 Q 175 60 188 56 L 173 68 Z", ink)
    else:
        wash("M 95 75 Q 104 59 125 65 Q 111 65 95 75 Z",ink)
        wash("M 166 62 Q 182 58 186 72 Q 180 65 166 62 Z",ink)
    stroke("M 97 87 L 103 90 M 99 94 L 104 93 M 135 66 L 145 64 M 99 69 L 104 65",1.25)
    for x,y,rz in [(103,106,1.8),(109,102,1.3),(114,106,1.6),(86,98,1.1),(94,102,1.2)]:
        p.ellipse(x,y,rz,rz,dark,None)
    # Wide crooked grin and chipped ivory tusks.
    wash("M 104 115 Q 135 137 197 114 Q 169 137 135 132 Q 117 129 104 115 Z",ink)
    stroke("M 102 118 L 106 113 M 144 137 Q 156 141 170 136",1.55,dark)
    shape("M 176 124 Q 193 115 198 101 Q 201 125 189 128 Z",cream,2.8)
    shape("M 119 127 Q 110 121 114 105 L 118 113 L 120 111 Q 124 122 136 127 Q 129 132 119 127 Z",cream,2.8)
    stroke("M 117 119 L 121 124 M 193 120 L 189 124",1.1,shade)
    # Muzzle with angled nose plate.
    shape("M 124 104 Q 127 88 150 86 L 169 87 L 194 95 L 187 112 Q 174 126 147 121 L 129 114",lit,2.5)
    wash("M 125 104 L 157 109 L 182 113 L 169 123 Q 140 126 125 112 Z",shade)
    shape("M 149 106 Q 146 88 161 84 Q 184 78 199 89 Q 211 101 197 116 Q 180 126 161 118 Q 151 116 149 106 Z","#b46959",3.4)
    wash("M 152 103 Q 154 84 174 86 Q 194 84 199 95 Q 181 87 158 98 Z","#d99273")
    wash("M 154 110 Q 173 119 198 105 Q 196 120 175 119 Q 157 120 154 110 Z","#874236")
    for x,y in [(165,102),(190,99)]:
        p.ellipse(x,y,4.1,7.4,ink,None)
        stroke(f"M{x-4} {y+5} L{x-3} {y+7}",1.4,lit)
    stroke("M 134 98 L 140 96 M 135 102 L 144 99 M 171 85 L 183 84",1.4,dark)
    hatch(131,116,6,-6,7,2.3)


def _horns(p, goat, back):
    if goat:
        _pair(p, "M 64 87 L 20 39 L 45 44 L 34 12 L 89 44 L 72 50 L 89 80 Z", "#966037")
        _pair(p, "M 61 71 L 31 46 L 54 51 L 41 20 L 77 42 L 62 46 L 74 68 Z", "#e0b34b", None)
        _pair(p, "M 42 22 L 61 37 L 52 36 L 55 48 Z", MILK, None)
    else:
        _pair(p, "M 69 107 C 38 108 9 81 17 34 Q 31 67 66 63 L 82 75 Z", "#a4764e")
        _pair(p, "M 55 94 Q 26 92 20 50 Q 31 68 65 66 Z", MILK, None)
        _pair(p, "M 42 63 Q 42 74 34 79", None, "#a26644", 3)
        _pair(p, "M 54 66 Q 54 80 45 89", None, "#a26644", 3)
    _pair(p, "M 75 103 Q 51 75 20 99 Q 36 131 63 126 Z", "#674735" if not goat else "#829292")
    if not back:
        _pair(p, "M 63 108 Q 47 93 30 102 Q 41 115 55 116 Z", "#ae7660", None)


def _herd(p, side, back, pose, goat):
    light, fur, shade, muzzle, nose = (("#e8d5ad", "#a3b4a6", "#597777", "#e1c4a2", "#3d3431") if goat
                                        else ("#dab075", "#966035", "#603730", "#d5a676", "#50372e"))
    _paws(p, side, shade, nose)
    if side:
        p.path("M 77 144 Q 51 118 29 141 Q 23 148 27 181", None, INK, 11)
        p.path("M 77 144 Q 51 118 29 141 Q 23 148 27 181", None, fur, 4)
        p.path("M 27 163 Q 10 173 23 196 Q 50 186 27 163 Z", shade, INK, 4)
    p.path("M 46 136 Q 58 91 134 101 Q 213 105 209 162 L 215 188 L 203 183 Q 193 207 168 212 L 173 202 L 132 219 L 128 208 Q 91 225 75 205 L 63 210 L 52 199 L 43 205 Q 34 165 46 136 Z", shade)
    p.path("M 53 133 Q 111 91 201 147 L 202 178 L 192 171 L 164 198 L 155 190 L 132 206 L 128 195 L 102 207 L 89 197 L 76 200 L 69 188 L 55 193 L 49 169 L 44 175 Z", fur, None)
    if side or back:
        p.path("M 56 144 Q 58 160 69 165 L 71 156 L 80 168 Q 91 158 92 143 Z", light, None)
    p.hatch(67, 205, 6, -15, 6)
    p.hatch(112, 212, 5, -13, 8)
    p.hatch(164, 206, 9, -16, 4)
    _horns(p, goat, back)
    _pair(p, "M 24 101 L 41 106 M 39 114 L 48 115", None, INK, 1.3)
    _pair(p, "M 46 62 L 42 70 M 49 65 L 46 72 M 53 65 L 50 75", None, INK, 1.2)
    if not goat:
        p.path("M 52 83 Q 49 41 92 35 Q 123 11 156 34 Q 208 37 207 97 L 220 141 L 207 136 L 210 170 L 194 163 L 183 187 L 171 179 L 145 200 L 126 186 L 106 199 L 92 182 L 75 188 L 63 167 L 45 173 L 49 144 L 35 150 Z", shade)
    else:
        p.path("M 44 115 Q 42 67 93 57 Q 139 30 190 66 Q 221 92 207 133 L 222 139 Q 213 163 181 158 Q 174 179 151 178 L 130 204 L 109 178 Q 81 181 73 164 L 49 165 L 55 151 L 36 152 Z", shade)
    if back:
        p.path("M 54 123 Q 65 45 121 48 Q 204 35 201 121 L 187 111 L 184 147 L 164 133 L 146 161 L 122 143 L 108 164 L 92 140 L 74 153 L 75 129 Z", fur, None)
        p.path("M 96 90 Q 111 111 129 100 L 143 117 L 168 95", None, shade, 4)
        p.path("M 109 152 Q 130 128 148 153 L 144 189 L 127 212 L 114 185 Z", light, INK, 4)
        p.path("M 110 158 L 126 184 L 145 157 L 142 188 L 127 207 L 116 185 Z", fur, None)
        return
    x = 158 if side else 128
    p.ellipse(x, 121, 67 if not side else 48, 58, "#cccab0" if goat else "#613930", None)
    if goat:
        p.path(f"M {x-21} 159 L {x+21} 159 Q {x+26} 183 {x-7} 201 L {x-3} 188 Q {x-27} 178 {x-21} 159 Z", light, INK, 4)
        p.path(f"M {x-28} 88 L {x+18} 84 L {x-2} 108 L {x+12} 108 L {x-11} 138 L {x-6} 116 L {x-23} 116 L {x-9} 97 Z", "#b2853d", None)
    else:
        p.ellipse(x, 126, 63 if not side else 46, 46, "#895443", None)
    _features(p, side, pose, 116, 36, 9)
    p.path(f"M {x-38} 151 Q {x-33} 128 {x-9} 131 L {x+14} 130 Q {x+35} 132 {x+37} 149 L {x+41} 151 L {x+38} 153 Q {x+34} 173 {x+9} 173 L {x+6} 178 L {x-11} 173 Q {x-34} 172 {x-38} 151 Z", muzzle, INK, 3.6)
    p.path(f"M {x-35} 148 Q {x-17} 163 {x+33} 157 Q {x+20} 177 {x-19} 169 Z", "#b78f6f", None)
    p.hatch(x-25, 164, 6, -8, 6)
    p.hatch(x-14, 174, 5, -4, 6)
    p.hatch(50, 159, 6, -17, 6)
    p.hatch(83, 175, -8, -12, 5)
    if goat:
        p.path(f"M {x-12} 144 Q {x} 138 {x+12} 144 Q {x} 162 {x-12} 144 Z", nose, None)
        p.path(f"M {x-12} 155 Q {x-5} 162 {x} 153 Q {x+6} 162 {x+12} 155", None, nose, 3)
    else:
        for dx in (-14, 14):
            p.ellipse(x+dx, 149, 6, 5, nose, None)
        p.path(f"M {x-8} 161 Q {x} 169 {x+8} 161", None, nose, 3)


def _fringe(p, side, goat):
    color, shadow = ("#efdfbc", "#9ba8a0") if goat else ("#be864a", "#855338")
    p.path("M 49 103 L 43 90 L 49 93 Q 49 67 61 62 L 56 58 L 67 59 Q 68 42 99 37 L 88 32 Q 106 22 129 33 L 123 18 L 146 30 L 166 25 L 157 32 Q 191 33 199 64 L 205 60 Q 218 84 207 102 L 197 96 L 194 101 L 177 85 Q 166 100 150 94 L 143 87 Q 136 107 100 107 L 109 96 L 92 99 L 96 91 L 66 103 L 68 89 Z", shadow, INK, 4)
    p.path("M 55 88 Q 50 73 77 63 L 68 62 Q 78 46 113 44 L 98 34 Q 120 32 138 42 L 131 26 L 146 35 L 159 29 L 152 38 Q 188 35 192 73 L 202 68 L 203 90 L 180 74 L 165 86 L 142 73 L 139 87 L 115 96 L 121 82 L 103 89 L 104 78 L 81 88 L 85 75 Z", color, None)
    p.path("M 79 61 L 95 48 L 92 53 Q 120 40 131 51 L 114 50 L 117 53 Z", MILK, None)
    p.hatch(57, 89, 4, -11, 6)
    p.hatch(108, 104, 6, -9, 8)
    p.hatch(187, 76, 2, 9, 4, 3)
    x = 147 if side else 116
    p.path(f"M {x-9} 58 Q {x+12} 42 {x+19} 61 Q {x+18} 72 {x+7} 66", None, "#77675b" if goat else "#864831", 4)


def _rabbit(p, side, back, pose, tall):
    coat, shade, belly = (("#928e91", "#5a4e4f", "#d4bfa2") if tall
                           else ("#c79967", "#925337", "#ead8b9"))
    if tall:
        _pair(p, "M 86 104 Q 35 43 68 15 Q 107 1 114 96 Z", coat)
        _pair(p, "M 89 87 Q 58 47 75 25 Q 96 21 104 89 Z", shade if back else "#b97565", None)
        _pair(p, "M 57 46 L 50 42 L 63 65 L 73 68 Z", belly, INK, 3)
    else:
        p.path("M 136 105 Q 127 25 184 19 Q 224 32 173 111 Z", coat)
        p.path("M 148 98 Q 143 49 180 31 Q 206 38 163 102 Z", shade if back else "#b77869", None)
        p.path("M 73 114 C 60 63 59 32 99 43 Q 119 51 112 104 Z", coat)
    for x in ((69, 144) if side else (88, 168)):
        p.path(f"M {x-19} 212 L {x-11} 194 L {x+13} 198 L {x+16} 214 Q {x+38} 216 {x+28} 229 L {x-6} 231 L {x-23} 226 Z", belly, INK, 3.9)
        p.path(f"M {x-18} 221 L {x-10} 209 L {x+11} 214 L {x+5} 218 L {x+13} 218 L {x+3} 228 Z", shade, None)
        p.line([(x+17, 227), (x+19, 222)], INK, 1.9)
        p.line([(x+23, 229), (x+25, 224)], INK, 1.4)
    p.path("M 78 136 Q 40 167 57 196 L 50 195 L 62 202 L 56 205 Q 77 221 103 215 L 109 221 L 130 216 L 135 220 Q 184 217 188 192 L 193 194 L 184 176 L 188 178 L 165 134 Z", shade, INK, 4)
    p.path("M 82 150 Q 45 168 68 205 L 83 197 L 79 204 Q 131 221 155 207 L 147 207 L 177 188 L 146 150 Z", coat, None)
    if not back:
        p.ellipse(132 if side else 128, 190, 34, 28, belly, None)
        for x in ((98, 165) if side else (81, 175)):
            p.path(f"M {x-10} 164 L {x+14} 172 Q {x+19} 197 {x+6} 207 L {x-1} 204 L {x-4} 209 Q {x-22} 196 {x-10} 164 Z", coat, INK, 3.5)
            p.hatch(x-10, 192, 3, -8)
            p.path(f"M {x-11} 193 L {x+11} 190 Q {x+5} 209 {x-5} 203 Z", belly, None)
    p.hatch(79 if not side else 58, 210, 7, -12, 7)
    p.hatch(137, 216, 5, -9, 6)
    if back or side:
        x = 128 if back else 40
        p.path(f"M {x-15} 201 Q {x-32} 189 {x-19} 175 Q {x-19} 161 {x-6} 165 Q {x+9} 151 {x+16} 169 Q {x+34} 175 {x+21} 194 Q {x+12} 212 {x-15} 201 Z", belly, INK, 4)
        p.hatch(x-8, 201, -6, -12, 6, 2)
    if tall:
        _pair(p, "M 68 20 L 75 37 L 72 30 L 85 48 M 72 59 L 82 77", None, "#65423d", 1.7)
        _pair(p, "M 72 47 L 79 59 M 78 50 L 83 58 M 82 50 L 86 58", None, "#65423d", 1.1)
        p.path("M 53 132 Q 55 79 106 76 L 98 62 Q 110 61 126 70 Q 134 58 153 59 L 147 73 Q 196 72 207 131 L 224 125 L 212 147 L 224 149 L 191 173 L 195 182 L 160 177 L 130 193 L 100 179 L 65 183 L 69 172 L 36 154 L 43 147 L 30 130 Z", coat)
        p.path("M 54 136 Q 66 98 92 85 L 77 111 L 83 110 L 71 128 L 78 140 L 59 150 L 40 137 Z", shade, None)
        p.path("M 59 131 L 67 118 M 63 133 L 71 125 M 71 116 L 83 102 M 98 80 L 103 85", None, INK, 1.2)
        if back:
            p.path("M 57 148 L 79 155 L 71 143 L 110 162 L 124 151 L 147 165 L 187 143 L 177 158 L 202 150 L 184 167 L 156 164 L 132 183 L 104 170 L 77 171 Z", shade, None)
            return
        p.path("M 49 139 L 76 145 Q 73 122 108 125 L 128 140 L 151 120 Q 181 112 193 142 L 211 136 L 198 152 L 211 151 L 182 169 L 189 179 L 158 173 L 130 189 L 102 174 L 70 180 L 77 170 L 45 154 L 60 152 Z", belly, None)
        if side:
            p.path("M 134 79 L 156 91 L 173 83 L 167 101 L 158 110 L 144 100 Z", belly, None)
            p.path("M 109 108 Q 118 99 133 105 M 178 106 Q 190 102 196 112", None, belly, 5)
        else:
            p.path("M 103 76 L 128 91 L 147 74 L 139 99 L 127 110 L 112 100 Z", belly, None)
            _pair(p, "M 75 109 Q 83 98 99 105", None, belly, 6)
    else:
        p.path("M 63 132 Q 62 80 115 74 L 109 62 L 129 72 L 148 59 L 145 74 Q 191 71 201 128 L 208 124 L 206 136 L 212 134 Q 216 173 156 180 L 164 184 L 145 181 L 132 187 L 118 181 Q 71 183 53 155 L 47 157 L 53 140 L 48 138 Z", coat, INK, 4)
        p.hatch(168, 65, 8, -20, 5, 3)
        p.path("M 147 74 L 168 77 Q 183 84 187 98 L 168 86 L 171 92 Z", shade, None)
        if not back:
            p.path("M 65 144 Q 82 130 119 141 Q 135 132 151 140 Q 179 126 202 142 Q 206 180 139 180 Q 72 184 65 144 Z", belly, None)
            p.ellipse(180 if side else 164, 123, 15 if side else 24, 17 if side else 25, shade, None)
        p.path("M 100 61 Q 34 35 29 112 C 25 139 56 160 72 128 Q 73 96 100 61 Z", shade)
        p.path("M 88 65 Q 41 50 35 111 Q 39 131 63 119 Q 66 94 88 65 Z", coat, None)
        p.path("M 41 102 Q 46 70 67 68 M 44 104 L 47 94", None, "#744533", 1.5)
        p.hatch(42, 132, 7, -20, 6, 2.9)
        if back:
            p.ellipse(168, 106, 20, 23, shade, None)
            p.ellipse(190, 130, 8, 7, shade, None)
            return
    p.hatch(71, 166, 7, -8, 6)
    p.hatch(100, 179, 5, -7, 7)
    p.hatch(166, 172, 5, -8, 5)
    _features(p, side, pose, 125, 31 if tall else 29, 9)
    x = 161 if side else 128
    p.path(f"M {x-7} 151 L {x+8} 151 L {x+6} 164 L {x-6} 164 Z", "#e5d6ad", INK, 3)
    p.line([(x, 153), (x, 164)], INK, 2)
    p.path(f"M {x-16} 148 Q {x-6} 158 {x} 146 Q {x+8} 157 {x+16} 148", None, INK, 4)
    p.path(f"M {x-7} 142 Q {x} 138 {x+7} 142 Q {x} 155 {x-7} 142 Z", "#96504b", INK, 2)
    p.line([(x-26, 148), (x-36, 148)], INK, 1.3)
    p.line([(x-24, 151), (x-41, 155)], INK, 1.6)
    if tall:
        _pair(p, "M 62 152 L 31 149 M 64 158 L 42 165", None, INK, 3)


def draw(p, species, view, pose):
    side, back = view == "side", view == "back"
    if species == "pigman":
        _pig(p, side, back, pose)
    elif species in ("beefalo", "lightninggoat"):
        goat = species == "lightninggoat"
        _herd(p, side, back, pose, goat)
        _fringe(p, side, goat)
    elif species in ("rabbit", "bunnyman"):
        _rabbit(p, side, back, pose, species == "bunnyman")
    else:
        raise ValueError(species)
