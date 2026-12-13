"""Original, gear-free coat paintings for the four pups and jumping spider."""

INK = "#271d20"
MILK = "#e8d5ad"
COATS = {
    # main fur, underside, tips, inner ear, pale bib
    "hound": ("#966f57", "#553e39", "#c09768", "#a85842", "#d5af7c"),
    "firehound": ("#bd5d3d", "#79372c", "#dc8c42", "#b96242", "#e9b76a"),
    "icehound": ("#829da8", "#415467", "#b0c9c7", "#627582", "#d4dacc"),
    "frostfirehound": ("#756779", "#403748", "#caa383", "#9a706d", "#dbc2a1"),
}


def _shape(p, cx, sign, drawing, color, edge=None, weight=5):
    """Paint one side of a paired feature, in coordinates relative to the crown."""
    words = drawing.split()
    x = True
    for i, value in enumerate(words):
        if value in ("M", "C", "Q", "L", "Z"):
            continue
        if x:
            words[i] = str(cx + sign * int(value))
        x = not x
    p.path(" ".join(words), color, edge, weight)


def _ear(p, cx, sign, species, back):
    fur, shade, tip, inner, bib = COATS[species]
    def paint(path, color, edge=None, width=5):
        _shape(p, cx, sign, path, color, edge, width)

    if species == "hound":
        paint("M 23 72 C 54 31 89 43 95 61 C 98 82 115 122 94 132 "
              "Q 79 145 64 110 L 42 93 Z", shade, INK, 6)
        paint("M 33 75 Q 60 32 88 58 C 89 69 65 62 63 101 Z", fur)
        paint("M 57 57 Q 69 49 81 59 Q 72 56 60 66 Z", tip)
        if not back:
            paint("M 68 114 Q 83 106 93 85 Q 104 118 92 122 Q 75 125 68 114 Z", fur)
    elif species == "firehound":
        paint("M 17 74 Q 34 41 48 41 Q 73 34 70 14 C 86 24 90 40 88 53 L 98 43 "
              "Q 101 71 76 96 Z", shade, INK, 6)
        paint("M 34 63 C 48 40 71 49 76 26 Q 90 47 74 69 L 91 57 Q 87 76 70 80 Z", tip)
        paint("M 51 68 Q 72 55 74 41 Q 79 60 66 70 Z", bib if back else inner)
    else:
        paint("M 24 70 L 41 40 L 53 45 L 77 15 Q 82 13 83 20 L 89 57 L 82 82 L 60 95 Z",
              fur, INK, 6)
        paint("M 50 54 L 79 22 L 83 53 L 72 64 L 70 51 L 62 59 Z", bib)
        paint("M 57 63 L 75 42 L 73 76 Z", tip if back else inner)
        paint("M 72 76 L 84 55 L 80 76 Z", shade)


def _tail(p, species, view):
    fur, shade, tip, _, bib = COATS[species]
    x = 177 if view == "back" else (108 if view == "side" else 126)
    def paint(path, color, edge=None):
        _shape(p, x, -1, path, color, edge, 6)

    if species == "hound":
        paint("M 20 214 C 100 230 104 157 65 149 C 37 141 25 174 47 182 "
              "Q 57 184 61 171 Q 77 198 20 193 Z", fur, INK)
        paint("M 33 213 C 76 218 95 191 84 172 Q 85 205 31 203 Z", shade)
        paint("M 53 176 Q 32 164 55 153 Q 70 148 81 164 L 68 161 L 70 169 "
              "Q 55 160 53 176 Z", bib)
    elif species == "firehound":
        paint("M 23 210 C 71 235 112 196 85 156 L 81 170 Q 74 162 78 137 "
              "C 46 153 65 177 39 182 L 28 178 Z", shade, INK)
        paint("M 31 206 Q 77 226 87 176 L 76 188 Q 66 177 69 151 "
              "C 61 172 59 186 43 188 Z", tip)
        paint("M 33 204 Q 67 220 73 191 L 61 199 L 59 187 Z", bib)
    elif species == "icehound":
        paint("M 23 214 Q 54 226 84 205 L 77 200 L 95 185 L 83 182 "
              "L 87 151 L 60 162 L 56 155 L 37 181 Z", shade, INK)
        paint("M 31 210 Q 67 212 85 187 L 64 191 L 79 161 L 57 170 L 56 163 L 35 192 Z", tip)
        paint("M 38 203 L 60 174 L 57 194 L 71 194 Z", bib)
    else:
        paint("M 24 213 C 72 238 113 187 78 147 Q 78 160 68 163 L 51 149 "
              "L 49 171 L 23 186 Z", shade, INK)
        paint("M 39 213 C 77 221 101 193 81 162 Q 75 179 58 180 Z", "#bd6640")
        paint("M 40 210 Q 72 218 81 183 Q 66 204 54 193 Z", "#e7af65")
        paint("M 35 203 L 34 182 L 54 174 L 55 160 L 67 171 Q 73 186 35 203 Z", "#779ba7")
        paint("M 40 201 L 61 175 L 60 188 Z", "#cedecc")


def _body(p, species, view):
    side = view == "side"
    fur, shade, tip, _, bib = COATS[species]
    if side:
        _tail(p, species, view)
    # Staggered paws and a narrow hock keep the side view legible in motion.
    def paw(x, sign, near):
        _shape(p, x, sign, "M -11 183 L -14 208 L -10 215 L -15 229 L 1 231 L 5 228 "
               "L 7 232 L 23 231 Q 24 221 12 217 L 12 189 Z", shade, INK, 4)
        _shape(p, x, sign, "M -9 191 L 9 196 L 6 213 L -6 217 L -10 210 Z", fur if near else shade)
        _shape(p, x, sign, "M -7 220 L 8 217 L 18 225 L 7 223 L -10 226 Z", tip if near else fur)
        _shape(p, x, sign, "M 4 229 L 5 224 M 12 228 L 11 225", None, INK, 2)
        p.hatch(x-9, 210, 3, 8, 4)
    if side:
        paw(98, 1, False)
        paw(177, 1, False)
    else:
        paw(80, -1, False)
        paw(176, 1, False)
        if view == "front":
            _tail(p, species, view)
    cx = 119 if side else 128
    _shape(p, cx, 1, "M -60 191 L -73 198 L -68 175 L -75 179 Q -70 149 -42 135 "
           "Q -10 117 32 124 L 54 132 L 69 176 L 63 175 L 68 193 L 61 190 "
           "Q 44 217 13 212 L 7 217 L 2 211 Q -28 216 -60 191 Z", shade, INK, 5)
    _shape(p, cx, 1, "M -63 177 L -68 179 Q -61 148 -30 142 L 54 148 L 52 191 "
           "L 40 204 L 25 198 L 18 205 L 15 200 Q -32 210 -51 187 Z", fur)
    _shape(p, cx, 1, "M -46 149 L -23 138 L 30 153 L 19 178 L 13 172 L 9 184 "
           "L 0 174 L -19 179 L -15 169 L -36 170 Z", shade)
    p.hatch(cx-39, 192, -5, 9, 9)
    p.hatch(cx+16, 203, 4, 6, 5)
    if view == "back":
        _tail(p, species, view)
        return
    mx = 155 if side else 128
    if side:
        paw(67, 1, True)
        p.path("M 54 198 Q 36 181 57 158 L 66 162 L 83 151 L 89 156 Q 109 171 92 195 "
               "L 96 203 L 78 200 L 72 206 Z", fur, INK, 4)
        p.path("M 53 180 Q 52 163 71 162 L 67 168 L 84 158 L 91 166 L 76 166 Z",tip,None)
        p.hatch(55, 184, 4, 12, 6)
    for x in ([137] if side else [101, 155]):
        paw(x, 1 if side or x > 128 else -1, True)
    _shape(p,mx,1,"M -38 145 L 37 144 L 45 174 L 37 169 L 37 184 L 29 180 "
           "L 23 197 L 15 193 L 2 207 L -10 193 L -22 194 L -21 185 L -36 181 "
           "L -33 174 L -47 176 Z",bib,INK,4)
    _shape(p,mx,1,"M -39 153 L 30 153 L 36 170 L 22 166 L 18 174 L 9 170 "
           "L -10 178 L -8 169 L -29 173 Z",tip)
    p.hatch(mx-27, 169, 5, 9, 6)
    p.hatch(mx+6, 185, 4, 6, 3)


def _face(p, species, view, pose):
    side = view == "side"
    back = view == "back"
    cx = 140 if side else 128
    x = 165 if side else cx
    fur, shade, tip, inner, bib = COATS[species]
    def paint(drawing, color, edge=None, width=5):
        _shape(p, cx, 1, drawing, color, edge, width)

    for sign in [-1, 1]:
        ear = species
        if species == "frostfirehound":
            ear = "icehound" if (sign < 0) != back else "firehound"
        _ear(p, cx, sign, ear, back)
    ruff = {
        "hound": "Q 93 99 81 120 Q 101 143 77 159",
        "firehound": "Q 84 102 92 102 Q 87 117 79 120 L 96 128 "
                     "Q 92 140 83 141 L 91 146 Q 84 159 77 159",
        "icehound": "L 92 107 L 82 111 L 98 133 L 85 134 L 90 154 L 77 159",
        "frostfirehound": "L 82 118 Q 97 132 97 147 L 86 141 Q 85 157 77 159",
    }[species]
    head = ("M -81 110 Q -80 54 0 53 Q 61 47 79 94 " + ruff +
            " Q 54 188 2 184 Q -48 190 -78 165 L -74 159 Q -91 156 -94 139 L -82 139 "
            "Q -98 121 -94 110 L -81 115 Z")
    paint(head, shade, INK, 6)
    paint("M -77 111 Q -76 59 -3 56 Q 64 50 77 100 L 72 106 Q 91 126 71 150 "
          "Q 38 178 -8 172 Q -73 173 -85 144 L -71 145 Q -88 127 -90 116 L -76 123 Z", fur)
    if species == "firehound":
        paint("M -46 74 C -47 42 -10 41 -21 18 Q 1 24 7 43 L 27 26 "
              "Q 33 49 20 62", fur, INK, 6)
        paint("M -39 70 Q -36 53 -11 35 L -10 49 L 0 42 L -1 59 L 20 42 "
              "Q 15 67 1 84 L -5 69 L -24 83 L -22 65 Z", tip)
        paint("M -13 58 L -11 44 L -26 60 L -16 58 L -19 70 L -7 63 Z", bib)
    elif species == "icehound":
        paint("M -44 69 Q -44 40 -24 45 L -12 31 L 6 45 L 28 42 L 33 65 "
              "L 13 72 L -2 87 L -21 72 Z", tip, INK, 4)
        paint("M -40 64 L -36 48 L -21 51 L -11 38 L -1 54 L 21 46 L 11 60 "
              "L -5 73 L -16 60 L -29 64 Z", bib)
    elif species == "frostfirehound":
        paint("M -34 65 Q -34 42 -9 47 Q -2 42 -10 23 Q 15 26 20 55 L 37 49 "
              "Q 32 76 11 79", fur, INK, 5)
        paint("M -26 66 Q -22 55 -8 55 L -5 47 L 3 63 L 11 55 Q 12 64 -4 86 Z", tip)
        paint("M 9 35 L 18 44 L 24 35 L 18 25 Z", "#dc8c42", INK, 3)
    else:
        paint("M -41 63 Q -31 44 -8 43 Q 13 35 27 48 Q 18 48 16 55 Q 26 50 38 61", fur, INK, 5)
        paint("M -38 74 Q -29 52 -13 52 L -19 59 Q -5 51 4 57 Q -13 58 -23 73 L -22 62 Z", tip)
    if back:
        paint("M -45 91 Q 0 119 42 91 Q 36 111 14 114 L 21 120 "
              "L -3 131 L -24 122 L -12 116 Q -36 111 -45 91 Z", shade)
        for sign in [-1, 1]:
            _shape(p, cx, sign, "M 44 123 Q 68 119 72 109 Q 71 128 58 131 L 63 136 Q 47 143 38 138 Z", tip)
            p.hatch(cx+sign*46-8,145,sign*5,10,9,2,INK)
        p.hatch(cx-22,163,-3,10,12,3,INK)
        return
    if species == "hound":
        for sign in (-1, 1):
            _shape(p, cx, sign, "M 46 61 C 68 50 82 50 89 76 Q 91 120 87 125 "
                   "C 79 139 65 122 66 105 Q 66 75 46 61 Z", shade, INK, 4)
            _shape(p, cx, sign, "M 54 62 Q 86 44 86 97 Q 78 60 54 62 Z", fur)
    eyes = [(x-43, 105, 14), (x+34, 103, 12)] if side else [(x-40, 105, 14), (x+40, 105, 14)]
    for sign, (ex, ey, r) in zip([-1, 1], eyes):
        spot = tip if species != "frostfirehound" else ("#90b5c4" if sign < 0 else "#d27a4c")
        _shape(p, ex, sign, "M -19 100 L -10 89 Q 7 75 25 91 L 23 106 L 32 108 "
               "L 25 117 L 30 122 Q 12 125 -6 123 Z", shade)
        _shape(p, ex, sign, "M -12 81 L 3 71 L 9 76 L 22 73 L 14 88 L 0 82 Z", spot)
        p.eye(ex, ey, r, pose)
        _shape(p, ex, sign, "M -15 94 Q 0 76 21 90 L 8 89 Z" if pose != "effort" else
               "M -18 101 L -18 94 L 23 81 Q 14 92 -18 101 Z", INK)
        _shape(p, ex, sign, "M 15 112 L 25 108 M 17 116 L 22 116", None, INK, 2)
        p.hatch(ex-7,119,-5,8,6,2,INK)
    paint("M -84 128 L -105 117 L -88 142 L -99 146 L -60 165", shade, INK, 4)
    p.hatch(cx-73,138,-6,11,6,2,INK)
    p.hatch(cx-43,160,-5,11,10,2,INK)
    p.hatch(cx+9,170,-4,8,9,2,INK)
    mx = x+14 if side else x
    _shape(p, mx, 1, "M -56 141 Q -23 102 9 117 Q 44 122 45 142 Q 35 172 -5 172 "
           "Q -43 171 -56 141 Z",bib,INK,4)
    _shape(p, mx, 1, "M -55 141 Q -25 162 2 147 Q 22 152 44 142 Q 22 167 -7 166 "
           "Q -40 163 -55 141 Z",shade)
    _shape(p, mx, 1, "M -47 142 Q -19 155 2 142 Q 26 154 43 141 Q 28 163 -5 157 "
           "Q -35 162 -47 142 Z",INK)
    if pose not in ("sleep", "blink"):
        _shape(p, mx, 1, "M -37 149 L -28 150 L -30 159 Z M 28 150 L 37 145 L 34 156 Z",MILK,INK,2)
    _shape(p,mx,1,"M -19 121 Q -15 111 6 114 Q 31 115 17 133 L 5 143 Q -11 141 -19 121 Z",INK,INK,3)
    _shape(p,mx,1,"M -14 121 Q -10 115 9 117 L -5 119 L 1 121 Z","#997662")
    _shape(p,mx,1,"M -3 146 L 4 136 M -30 126 L -38 130 M -28 133 L -38 136",None,INK,2)
    for sign in (-1,1):
        p.ellipse(mx+25*sign,135,1.8,1.8,shade,None)
        p.ellipse(mx+32*sign,140,1.8,1.8,shade,None)
    p.hatch(mx-18,160,-4,7,8,3,INK)


def _spider(p, view, pose):
    back, side = view == "back", view == "side"
    plum, fur, gold = "#3c3039", "#66515a", "#c59257"
    cx = 147 if side else 128
    bx = 100 if side else 128
    _shape(p,bx,1,"M -63 108 L -72 87 L -64 90 Q -61 58 -44 41 L -46 31 L -34 35 "
           "Q -12 17 8 26 L 16 19 L 16 30 L 45 38 L 46 49 Q 71 67 62 104 L 69 99 "
           "L 56 130 Q 0 169 -63 108 Z",plum,INK,6)
    _shape(p,bx,1,"M -53 85 Q -49 40 0 30 Q 45 36 48 77 L 30 69 L 25 76 L 0 69 "
           "L -15 78 L -13 70 Z",fur)
    p.hatch(bx-33,45,-8,16,7,3,INK)
    for s in (-1,1):
        for i, (a,b,x,y) in enumerate([(69,55,104,94),(92,96,106,166),(85,133,102,203),(54,164,66,230)]):
            if side:
                a = int(a * (.78 if s == 1 else 1.16))
                x = int(x * (.8 if s == 1 else 1.16))
            sx = cx + s*a
            ex = cx + s*x
            limb = [(cx+s*39,121+i*13),(sx,b),(ex,y-12)]
            p.line(limb,INK,18 if i > 1 else 14)
            p.line(limb,fur,10 if i > 1 else 6)
            p.poly([(sx-11,b+5),(sx+3*s,b-13),(sx+10,b+4),(sx+4*s,b+10)],gold,INK,4)
            p.line([(sx-4,b+4),(sx+4,b-6)],INK,2)
            p.poly([(ex-8,y-17),(ex+6,y-15),(ex+s*4,y-9),(ex+s*2,y)],INK,INK,3)
            p.hatch(ex-5,y-23,-3,7,4,2,INK)
    _shape(p,cx,1,"M -66 135 L -74 113 L -63 115 L -69 87 L -50 97 Q -41 74 -21 75 "
           "L -36 57 L -4 70 L 12 59 L 7 73 L 22 68 L 20 78 Q 45 80 50 97 L 69 84 "
           "L 60 121 L 74 115 L 67 143 L 76 142 L 54 167 L 59 172 Q 6 202 -53 178 "
           "L -47 172 L -75 151 L -62 150 Z",plum,INK,6)
    _shape(p,cx,1,"M -60 132 L -52 120 L -62 99 L -44 108 L -32 86 L -6 79 L 1 89 "
           "L 11 82 L 39 91 L 48 114 L 59 102 L 54 121 L 62 135 L 58 148 L 40 145 "
           "L 46 152 L 2 166 L -36 147 L -42 154 Z",fur)
    if back:
        for sign in [-1,1]:
            _shape(p,cx,sign,"M 0 123 L 16 103 L 30 109 L 50 97 L 39 137 L 30 135 L 0 155 Z",gold)
            _shape(p,cx,sign,"M 0 130 L 14 119 L 6 132 L 27 121 L 0 149 Z",plum)
            p.hatch(cx+sign*38-10,158,-6,10,8,3,INK)
        return
    x = cx+10 if side else cx
    for sign in [-1,1]:
        ex = x+sign*29
        r = 14 if side and sign == 1 else 17
        p.ellipse(ex,139,r+4,r+4,plum,None)
        p.eye(ex,139,r,pose)
        p.hatch(ex-11,151,-5,9,6,3,INK)
        for i in (0, 1):
            ox, oy = x+sign*(12+i*21),110-i*5
            if pose not in ("blink","sleep"):
                p.ellipse(ox,oy,6,7,gold,INK,3)
                p.ellipse(ox+1,oy,2,4,INK,None)
            else:
                p.line([(ox-4,oy),(ox+4,oy+1)],INK,3)
        _shape(p,x,sign,"M 10 129 Q 25 107 50 119 L 31 118 Z",INK)
        _shape(p,x,sign,"M 4 163 Q 12 153 20 161 Q 27 181 9 192 Q 14 175 4 163 Z",MILK,INK,4)
        _shape(p,x,sign,"M 25 167 Q 41 156 48 170 L 45 178 L 51 178 L 37 200 "
               "L 35 194 L 25 198 L 20 184 Z",fur,INK,4)
        p.hatch(x+sign*34-7,178,2,10,5,2,INK)


def draw(p, species, view, pose):
    if species == "spider_warrior":
        _spider(p, view, pose)
    else:
        _body(p, species, view)
        p.c.save()
        p.c.translate(34 if view == "side" else 19, 5)
        p.c.scale(.85, .85)
        _face(p, species, view, pose)
        p.c.restore()
