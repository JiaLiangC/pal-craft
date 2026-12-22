"""Original fur engravings and articulated details for Pal-Craft's hounds."""
from typing import NamedTuple

from coat_art import Canvas, INK, IVORY, GOLD, JADE, mix


class Study(NamedTuple):
    coat: str
    sheen: str
    nose: str
    mantle: tuple
    braid: tuple
    tail: tuple
    locks: tuple


# Percentages of each alpha-trimmed illustration. Keep the master's eye and
# mouth outside every print: their animation sockets move independently.
STUDIES = {
    "base": Study("#564034", "#b5a89d", "#bf7e78",
                  (8, 36, 72, 87), (16, 15, 78, 31), (0, 41, 18, 61), (52, 42, 68, 69)),
    "fire": Study("#932f23", "#ee8558", "#e5a698",
                  (14, 34, 76, 88), (33, 16, 78, 33), (0, 49, 19, 72), (49, 37, 68, 67)),
    "ice": Study("#7889a7", "#f5efe4", "#52627a",
                 (6, 38, 80, 87), (36, 19, 86, 34), (0, 49, 16, 76), (40, 39, 61, 74)),
    "split": Study("#ba3926", "#ff9062", "#996356",
                   (7, 35, 75, 85), (24, 14, 83, 31), (0, 37, 21, 62), (53, 37, 69, 70)),
    "alpha": Study("#604a38", "#c59d78", "#c89084",
                   (9, 36, 67, 80), (37, 11, 91, 31), (0, 30, 23, 63), (50, 39, 65, 67)),
    "chef": Study("#963624", "#ffc66e", "#e7a798",
                  (10, 15, 67, 84), (50, 14, 88, 31), (0, 18, 23, 64), (52, 45, 69, 70)),
    "warden": Study("#8994a8", "#f4efe3", "#454859",
                    (12, 34, 82, 84), (49, 14, 91, 31), (0, 36, 22, 86), (35, 38, 50, 73)),
    "flame": Study("#8b3928", "#ffad45", "#513e33",
                   (17, 35, 72, 76), (51, 15, 91, 32), (0, 18, 30, 62), (56, 40, 69, 65)),
    "lunar": Study("#a89990", "#ffefdf", "#543d34",
                   (15, 39, 77, 77), (43, 18, 90, 35), (0, 31, 28, 59), (54, 41, 70, 67)),
    "shadow": Study("#45323c", "#93758d", "#402e2c",
                    (14, 39, 74, 79), (49, 17, 90, 35), (0, 28, 31, 66), (57, 42, 72, 64)),
    "ash": Study("#55403a", "#d58a50", "#544037",
                 (13, 37, 75, 77), (42, 17, 91, 34), (0, 33, 27, 64), (48, 41, 62, 66)),
    "fang": Study("#8391a4", "#e4f6ff", "#4e4b55",
                  (12, 36, 75, 77), (49, 18, 90, 34), (0, 32, 20, 66), (51, 40, 67, 62)),
    "keeper": Study("#b4513e", "#fdc18b", "#594638",
                    (12, 38, 75, 83), (42, 18, 94, 34), (0, 32, 28, 65), (52, 40, 70, 69)),
}


class HoundPlate:
    def __init__(self, style, art):
        self.style = style
        self.art = art
        self.study = STUDIES[style]
        self.coat, self.light = self.study.coat, self.study.sheen
        self.dark = mix(self.coat, INK, .53)
        self.pack = style in ("base", "alpha")
        self.wolf = style in ("flame", "lunar", "shadow", "ash", "fang", "keeper")
        self.bicolor = style in ("split", "keeper")
        self.frost = style in ("warden", "ice", "fang", "lunar")

    def __call__(self, symbol, index, size):
        c = Canvas(size)
        getattr(self, symbol.removeprefix("hound_"))(c, index)
        return c.finish()

    def tuft(self, c, x, y, w, h, color, edge=INK):
        def points(*coords):
            return [(x+w*u/10, y+h*v/10) for u, v in coords]
        c.poly(points((0, 0), (5, 1), (10, 0), (8, 4), (5, 7), (-2, 10),
                      (0, 7), (1, 4)), color, None)
        c.line(points((10, 0), (8, 4), (5, 7), (-2, 10), (0, 7), (1, 4)), edge, 1.1)
        c.line(points((5, 3), (4, 5), (1, 8)), mix(color, IVORY, .38), .9)

    def crystal(self, c, x, y, w, h):
        c.poly([(x, y), (x-w*.6, y-h*.55), (x-w*.45, y-h), (x+w*.44, y-h*.55),
                (x+w*.55, y-h*.22)], "#99b6c3", INK, 1.2)
        c.poly([(x, y), (x-w*.6, y-h*.55), (x-w*.45, y-h), (x-w*.22, y-h*.5)],
               "#e7fbfb", None)
        c.line([(x, y), (x-w*.22, y-h*.5), (x+w*.44, y-h*.55)], "#506270", .9)

    def body(self, c, i):
        facing = i in (1, 2, 8, 12, 13)
        if facing:
            rim = [(7, 44), (12, 28), (21, 17), (19, 10), (31, 13), (33, 3),
                   (42, 8), (44, 2), (57, 9), (61, 3), (68, 13), (74, 9),
                   (83, 21), (90, 33), (92, 46), (98, 57), (93, 56), (97, 73),
                   (89, 70), (91, 81), (80, 77), (83, 89), (72, 85), (70, 95),
                   (62, 99), (56, 96), (51, 99), (46, 96), (36, 99), (31, 94), (18, 92),
                   (21, 81), (9, 84), (14, 72), (7, 74), (10, 62), (2, 64)]
        elif i == 6:
            rim = [(3, 74), (9, 52), (18, 47), (13, 31), (27, 32), (20, 20),
                   (34, 20), (26, 8), (48, 12), (41, 2), (65, 8), (75, 14),
                   (85, 28), (83, 41), (98, 48), (90, 48), (97, 68), (86, 63),
                   (91, 85), (80, 82), (79, 97), (69, 92), (62, 98), (49, 91),
                   (39, 98), (36, 86), (21, 92), (28, 76), (9, 85)]
        else:
            rim = [(5, 62), (17, 51), (15, 39), (31, 30), (27, 21), (49, 18),
                   (39, 8), (61, 11), (52, 2), (81, 7), (89, 2), (98, 16),
                   (99, 41), (96, 56), (99, 75), (94, 73), (98, 96), (92, 92),
                   (83, 99), (75, 94), (68, 98), (64, 93), (52, 94), (53, 85),
                   (38, 97), (41, 86), (24, 95), (27, 80), (13, 88), (17, 72),
                   (2, 81), (8, 67), (2, 70)]
        back = "#adc6ce" if self.bicolor else self.light
        c.vignette(rim, self.coat, self.dark)
        # The printed flank is continuous from the spine to the belly. The
        # upper crown has its own register so its braid clears the moving eye.
        c.inlay(self.art, self.study.locks, (0, 0, 100, 60), cut=rim)
        c.inlay(self.art, self.study.mantle, (0, 16, 100, 100), cut=rim)
        c.line([*rim, rim[0]], INK, 1.9)
        if self.frost or self.style == "keeper":
            self.crystal(c, 27, 33, 10, 16)
            self.crystal(c, 18, 43, 8, 12)
        elif self.style in ("flame", "chef"):
            c.poly([(19, 40), (16, 32), (18, 26), (16, 21), (23, 26), (25, 33),
                    (27, 26), (25, 18), (34, 24), (36, 31), (32, 35)], "#b63a23", INK, 1.5)
            c.poly([(20, 37), (20, 30), (24, 35), (28, 33), (29, 26), (32, 31),
                    (30, 35)], "#ffb743", None)
        else:
            self.tuft(c, 24, 24, 18, 13, mix(back, self.coat, .35))
        for x, y in ((34, 12), (49, 6), (62, 10)):
            self.tuft(c, x, y, 16, 13, mix(back, self.coat, .64))
        if self.pack:
            # The crest flows backwards, separate from the moving ear sockets.
            for x, y in ((37, 20), (50, 13), (63, 9)):
                c.poly([(x+9,y+5), (x+3,y-2), (x-12,y-5), (x-4,y+1),
                        (x-9,y+2), (x-2,y+5), (x+6,y+7)],
                       mix(self.light, self.coat, .32), INK, 1.25)
                c.line([(x-5,y-2), (x+2,y), (x+6,y+4)], self.light, .9)
            if not facing:
                for x, y in ((26,43), (18,52), (31,56), (47,76), (60,81)):
                    self.tuft(c,x,y,13,16,mix(self.coat, self.light, .43 if x<36 else .1))
        if facing:
            c.inlay(self.art, self.study.braid, (12, 6, 87, 24), cut=rim)
        else:
            c.inlay(self.art, self.study.braid, (36, 5, 100, 23), cut=rim)
        if self.pack:
            l = 29 if facing else 52
            for offset, colour in ((-18, GOLD), (-9, JADE)):
                c.poly([(l,22), (l+offset,19), (l+offset-4,14 if offset<-10 else 7),
                        (l-3,16), (l+4,23)], colour, INK, 1.05)
            c.oval((l-3,20,l+4,25), GOLD, INK, 1.3)
        self.tuft(c, 17, 41, 9, 16, mix(back, self.coat, .28))
        for x, y in ((34, 80), (57, 79), (70, 78)):
            self.tuft(c, x, y, 10, 14, mix(self.coat, self.dark, .35))
        if self.style == "warden" and not facing:
            cord = [(42, 31), (51, 44), (65, 53), (79, 45)]
            c.line(cord, INK, 5)
            c.line(cord, JADE, 3)
            for x, y in ((46, 38), (53, 45), (60, 50), (71, 49)):
                c.line([(x-1, y+1), (x+2, y-2)], GOLD, 1.7)
            self.bell(c, 65, 53, 9, 20)

    def bell(self, c, x, y, w, h):
        edge = [(x, y), (x+w*.5, y+h*.2), (x+w*.68, y+h*.5),
                (x+w, y+h*.8), (x+w*.26, y+h*.84), (x, y+h),
                (x-w*.26, y+h*.84), (x-w, y+h*.8), (x-w*.68, y+h*.5),
                (x-w*.5, y+h*.2)]
        c.inlay(self.art, (69.5, 63, 81, 81), (x-w, y, x+w, y+h), cut=edge)
        c.line([*edge, edge[0]], INK, 1)

    def eye(self, c, i):
        if i == 1:
            # Only the native sleeping pose uses this tucked eyelid.
            c.oval((9, 32, 91, 77), mix(self.coat, self.light, .4), None)
            c.arc((5, 15, 95, 75), 15, 165, INK, 14)
            c.arc((10, 23, 90, 82), 30, 150, IVORY, 6)
            return
        if self.pack:
            c.oval((17, 28, 83, 87), self.dark, None)
            c.oval((25, 34, 73, 79), "#fff8e5", INK, 4.5)
            c.oval((42, 40, 67, 66), "#bc8546", INK, 3)
            c.oval((46, 43, 65, 63), INK, None)
            c.oval((47, 43, 55, 51), "#fff9ed", None)
            c.arc((11, 23, 82, 71), 189, 325, INK, 7)
            c.arc((12, 18, 83, 66), 196, 316, mix(self.light,self.coat,.38), 3)
            return
        c.oval((13, 26, 76, 87), "#fff8e5", INK, 5.6)
        iris = "#7ab8be" if self.frost else "#d49b45"
        c.oval((34, 40, 65, 71), iris, INK, 3)
        c.oval((38, 42, 63, 67), INK, None)
        c.oval((42, 43, 51, 51), "#ffffff", None)
        c.arc((5, 14, 78, 64), 198, 330, INK, 5)
        c.arc((8, 9, 76, 56), 212, 316, self.light, 2.7)

    def ear(self, c, i):
        if self.pack:
            # Low, swept silver guard hairs instead of a tall pink inner ear.
            edge = [(7,44),(34,55),(53,59),(47,51),(68,61),(88,76),(92,95),
                    (59,88),(61,97),(22,89),(26,78),(11,63),(28,69)]
            c.vignette(edge, self.light, self.dark, INK, 4)
            c.line([(19,52),(39,65),(74,80)], mix(self.light,IVORY,.48), 3.8)
            c.line([(28,69),(39,78),(66,87)], self.dark, 4)
            return
        edge = [(17, 98), (10, 66), (4, 50), (13, 27), (9, 3), (48, 19),
                (76, 40), (92, 66), (87, 95), (68, 88), (47, 97), (42, 86)]
        c.vignette(edge, self.light, self.dark, INK, 7)
        c.poly([(18, 19), (66, 47), (74, 77), (46, 72), (23, 79), (30, 57)],
               "#b77967" if not self.frost else "#acb5c2", INK, 4)
        c.line([(30, 32), (54, 49), (58, 64)], self.dark, 5)
        c.line([(47, 83), (35, 66), (65, 78)], self.light, 6)

    def nose(self, c, i):
        snout = self.study.nose
        if i == 1:
            box = (5, 32, 95, 82 if self.wolf else 93)
            c.oval(box, snout, INK, 5)
            for x in (30, 70):
                c.oval((x-8, 48, x+8, 65 if self.wolf else 75), INK, None)
            c.arc((19, 38, 85, 73), 204, 328, mix(snout, IVORY, .52), 3)
            c.line([(49, 77), (49, 84)], INK, 3)
        elif self.wolf:
            c.poly([(17, 45), (34, 32), (75, 29), (94, 36), (89, 51), (67, 68),
                    (45, 61), (43, 53), (23, 54)], snout, INK, 5.2)
            c.oval((52, 40, 84, 52), INK, None)
            c.line([(30, 43), (43, 36), (73, 34)], mix(snout, IVORY, .55), 3)
        else:
            rim = [(6, 56), (28, 40), (58, 25), (77, 19), (91, 23),
                   (96, 46), (89, 64), (71, 76), (42, 77), (12, 73)]
            study = {"base": (81, 26, 100, 47), "fire": (81, 23, 100, 42),
                     "ice": (85, 30, 100, 48), "split": (83, 25, 100, 44),
                     "warden": (86, 30, 100, 46)}.get(self.style)
            c.vignette(rim, mix(snout, IVORY, .3), mix(snout, INK, .45), INK, 5)
            if study:
                c.inlay(self.art, study, (6, 18, 97, 77), cut=rim)
                c.line([*rim, rim[0]], INK, 4)
            else:
                c.oval((58, 22, 95, 70), snout, INK, 4)
                c.oval((68, 30, 86, 65), INK, None)
                c.line([(21, 53), (49, 38), (32, 60), (47, 50)], mix(snout, INK, .65), 3)
            c.line([(24, 48), (57, 30), (72, 25)], mix(snout, IVORY, .7), 2)

    def tooth(self, c, x, y, w, h):
        ice = self.style == "fang" and abs(h) >= 18
        c.poly([(x-w, y), (x-.8*w, y+h*.4), (x+w*.2, y+h),
                (x+w*.6, y+h*.37), (x+w, y)], "#d6f3ff" if ice else IVORY, INK, 1.9)
        c.line([(x-w*.48, y+h*.13), (x, y+h*.61)], "#887557", 1.2)

    def upperjaw(self, c, i):
        if i in (1, 2):
            rim = [(2, 29), (15, 20), (13, 7), (30, 13), (44, 3), (54, 12),
                   (72, 4), (78, 13), (95, 16), (92, 30), (99, 45), (91, 43),
                   (97, 70), (88, 60), (85, 69), (73, 64), (63, 62), (49, 61),
                   (32, 62), (22, 65), (13, 73), (18, 55), (4, 69), (9, 44), (1, 50)]
            c.printed(self.art, self.study.locks, rim, self.coat, INK, 2.2)
            c.oval((18, 44, 82, 65), mix(self.light, self.coat, .72), INK, 2)
            for x in (28, 34, 66, 72):
                y = 53 if x in (28, 72) else 57
                c.oval((x-1, y-1.5, x+1, y+1.5), self.dark, None)
            if i == 1:
                teeth = ((28,13),(72,13)) if self.pack else (
                    (22,26),(32,16),(42,12),(56,13),(66,19),(79,11))
                for x, h in teeth:
                    self.tooth(c, x, 61, 4.7, h)
                c.line([(16, 66), (22, 61), (47, 60), (52, 60), (78, 61), (85, 65)], INK, 3)
            return
        if i == 3:
            rim = [(3, 2), (48, 6), (76, 18), (94, 30), (98, 70), (62, 51),
                   (43, 33), (25, 36), (7, 30)]
            c.printed(self.art, self.study.locks, rim, self.coat, INK, 2)
            for x, y in ((51, 31), (64, 40), (75, 46), (88, 54)):
                self.tooth(c, x, y, 6, 15)
            return
        rim = [(3, 15), (19, 13), (15, 4), (33, 6), (48, 15), (63, 13),
               (72, 29), (93, 33), (97, 56), (87, 64), (66, 63), (41, 68),
               (23, 78), (10, 93), (12, 69), (1, 76), (8, 45)]
        c.printed(self.art, self.study.locks, rim, self.coat, INK, 2.6)
        l, t, r, d = self.study.braid
        c.inlay(self.art, (l+(r-l)*.59, t, r, d), (1, 2, 54, 20), cut=rim)
        if self.pack and i == 0:
            # This socket spans the resting muzzle AND the attack prelude.
            # Preserve the joint; close the resting silhouette with the ruff.
            beard = [(3,37),(29,39),(58,44),(92,51),(89,62),(76,72),(72,86),
                     (64,82),(57,98),(53,92),(43,99),(38,93),(26,99),
                     (20,95),(7,99),(10,85),(2,90)]
            c.printed(self.art, self.study.locks, beard, self.dark, INK, 2.4)
            c.line([(18,55),(31,63),(47,67),(72,66),(87,61)], INK, 3)
            c.line([(32,53),(43,55),(54,54)], mix(self.light,self.coat,.35), 2)
            c.line([(22,59),(32,69),(33,77),(29,87)], self.light, 1.4)
            c.line([(36,66),(44,73),(45,80),(41,91)], self.coat, 2.4)
            c.line([(46,66),(57,71),(56,80),(51,88)], self.dark, 2.2)
            self.tooth(c, 70, 65, 5, 12 if self.style=="base" else 19)
            if self.style=="alpha":
                self.tooth(c, 53, 67, 4, 13)
            return
        c.poly([(21, 64), (43, 51), (56, 43), (82, 39), (92, 56),
                (80, 64), (53, 63), (37, 67), (18, 80), (25, 67)],
               mix(self.coat, self.light, .45), None)
        c.line([(25, 61), (48, 50), (67, 46)], self.light, 1.8)
        c.line([(27, 63), (44, 56), (59, 54)], self.dark, 1.3)
        c.line([(37, 53), (48, 47), (60, 45)], self.dark, 1.5)
        c.line([(25, 69), (44, 61), (64, 58), (81, 60), (93, 56)], INK, 3)
        for x, y, s, h in ((34, 65, 7, 18), (47, 61, 6, 13),
                            (59, 60, 7, 14), (72, 60, 8, 24), (84, 59, 5, 13)):
            if self.style == "fang" and x == 72 and i == 0:
                x, h = 68, 37
            self.tooth(c, x, y, s, h)
        for x, y in ((48, 55), (56, 52), (61, 55)):
            c.oval((x-1, y-1, x+1, y+1), INK, None)

    def lowerjaw(self, c, i):
        if self.pack and i in (0,1):
            # The biting jaw (index 2) has a separate, extended attack silhouette.
            if i == 0:
                # In idle and run the far foreleg meets the hinge, not the
                # torso. Bridge it with the chest ruff, not a second muzzle.
                rim = [(2,22),(14,18),(27,23),(36,18),(46,33),(56,41),
                       (72,49),(66,47),(77,58),
                       (65,58),(65,69),(53,66),(52,89),(40,77),(39,96),
                       (29,73),(18,85),(12,78),(4,88),(7,63),(1,60)]
                c.vignette(rim,self.coat,self.dark,INK,1.3)
                c.inlay(self.art,self.study.locks,(2,0,76,97),cut=rim)
                c.line([(5,35),(15,47),(18,61),(14,77)], self.coat, 1.5)
                c.line([(22,50),(31,66),(37,89)], INK, 1.7)
                c.line([(40,32),(47,47),(44,69),(50,82)], self.dark, 2.1)
                c.line([(43,39),(53,48),(62,54)], self.coat, 1.5)
                c.line(rim[3:14], INK, 1.7)
                return
            rim = [(3,44),(18,49),(31,54),(47,62),(55,57),(75,54),(96,39),
                   (89,61),(77,67),(74,80),(63,68),(50,87),(45,79),
                   (29,85),(31,75),(16,82),(19,69),(5,78)]
            c.printed(self.art, self.study.locks, rim, self.dark, INK, 2.5)
            c.line([(7,50),(23,56),(48,64),(77,56),(94,44)], self.dark, 2.3)
            return
        if i in (1, 3):
            rim = [(2, 42), (10, 50), (22, 56), (52, 57), (81, 56), (98, 42),
                   (95, 72), (84, 70), (85, 89), (66, 81), (58, 93), (49, 86),
                   (33, 97), (35, 86), (16, 91), (19, 73), (5, 80)]
            teeth = [(6, 51, 4, -30), (20, 58, 5, -8), (30, 58, 5, -19),
                     (41, 59, 5, -9), (58, 59, 5, -9), (69, 58, 5, -18),
                     (81, 57, 5, -14), (93, 51, 4, -30)] if i == 1 else []
        elif i == 4:
            rim = [(4, 61), (27, 53), (32, 38), (58, 31), (87, 16), (95, 39),
                   (73, 48), (63, 68), (48, 64), (41, 94), (31, 76), (6, 97)]
            teeth = [(44, 39, 6, -12), (65, 29, 7, -16), (81, 21, 7, -18)]
        elif i == 2:
            rim = [(2, 47), (16, 55), (36, 58), (68, 48), (90, 34), (98, 26),
                   (95, 55), (84, 61), (78, 72), (71, 66), (64, 84), (55, 73),
                   (38, 97), (36, 81), (20, 86), (24, 72), (6, 95)]
            teeth = [(14, 54, 5, -24), (23, 55, 5, -12), (43, 57, 5, -13),
                     (56, 53, 5, -18), (67, 49, 5, -22), (79, 42, 5, -24),
                     (91, 34, 5, -30)]
        else:
            rim = [(2, 40), (13, 51), (33, 58), (57, 56), (73, 47), (94, 30),
                   (98, 48), (87, 58), (84, 71), (74, 68), (67, 84), (56, 79),
                   (51, 97), (40, 84), (27, 94), (25, 81), (5, 90), (9, 69)]
            teeth = [(7, 48, 5, -20), (30, 58, 6, -25), (43, 58, 6, -15),
                     (56, 57, 6, -22), (68, 53, 6, -19), (80, 46, 6, -22),
                     (90, 39, 7, -31)]
        c.printed(self.art, self.study.locks, rim, self.dark, INK, 2.5)
        if teeth:
            c.line(rim[:6], INK, 6)
            for tooth in teeth:
                self.tooth(c, *tooth)
        if self.style == "warden" and i == 1:
            c.line([(16, 62), (50, 72), (84, 62)], INK, 6)
            c.line([(16, 62), (50, 72), (84, 62)], JADE, 3)
            self.bell(c, 50, 66, 8, 29)

    def maw(self, c, i):
        if self.pack and i == 0:
            rim = [(1,4),(42,9),(85,24),(97,29),(96,67),(82,75),
                   (69,83),(59,79),(49,92),(23,80),(3,67)]
            c.printed(self.art,self.study.locks,rim,self.dark,INK,1.8)
            return
        if self.pack and i == 1:
            rim = [(7,15),(26,8),(73,7),(95,15),(93,57),(83,76),(66,83),
                   (57,92),(52,88),(38,95),(14,81),(6,65)]
            c.printed(self.art, self.study.locks, rim, self.dark, INK, 2)
            c.line([(19,49),(36,57),(62,57),(81,49)], INK, 3)
            return
        if self.pack and i == 2:
            rim = [(5,7),(38,4),(68,21),(45,50),(50,67),(83,77),
                   (97,87),(56,89),(26,78),(8,65)]
            c.vignette(rim, self.dark, "#572f2b", INK, 4)
            c.poly([(10,31),(31,54),(44,64),(71,73),(62,77),
                    (31,70),(19,58)], "#944e44", INK, 2)
            self.tooth(c, 83, 78, 8, -9)
            return
        if i == 1:
            rim = [(12, 23), (25, 9), (80, 11), (90, 26), (95, 52), (92, 67),
                   (81, 82), (50, 92), (17, 81), (8, 67), (6, 52)]
            c.vignette(rim, INK, "#612938", INK, 4)
            c.oval((24, 56, 77, 81), "#b55650", INK, 2.5)
            c.line([(50, 57), (49, 66)], "#75332f", 2)
            c.arc((30, 59, 71, 76), 202, 301, "#e38871", 1.4)
        else:
            rim = [(7, 17), (42, 8), (60, 19), (47, 53), (63, 74), (91, 83),
                   (87, 95), (40, 91), (8, 76)]
            c.vignette(rim, INK, "#60242b", INK, 4)
            c.poly([(17, 29), (25, 49), (48, 69), (82, 81), (65, 86),
                    (25, 76), (12, 66)], "#b45751", INK, 3.4)
            c.line([(24, 60), (34, 71), (57, 76)], "#e69678", 2.6)

    def cheek(self, c, i):
        c.printed(self.art, self.study.locks, [(7, 27), (49, 5), (90, 25),
                  (69, 34), (97, 53), (71, 58), (81, 87), (52, 72), (39, 96),
                  (11, 78)], self.dark, INK, 3)

    def tongue(self, c, i):
        # The six death poses unroll from the mouth to the ground.
        spine = [
            [(30, 24), (48, 44), (60, 74)],
            [(74, 94), (67, 60), (43, 40), (25, 12)],
            [(50, 93), (49, 58), (52, 29), (71, 8)],
            [(52, 12), (67, 38), (41, 64), (38, 83)],
            [(86, 19), (71, 56), (55, 72), (18, 64)],
            [(84, 20), (69, 48), (57, 71), (14, 76)],
        ][i]
        for color, width in ((INK, 45), ("#bb5751", 35), ("#df8b78", 14)):
            c.line(spine, color, width)
            x, y = c.xy(*spine[-1])
            r = c.width(width/2)
            c.draw.ellipse((x-r, y-r, x+r, y+r), color)

    def tail(self, c, i):
        edge = [(97, 79), (82, 91), (57, 96), (36, 89), (38, 97), (17, 79),
                (6, 59), (18, 64), (7, 47), (11, 30), (19, 36), (22, 22),
                (33, 12), (50, 7), (65, 11), (72, 18), (54, 18), (45, 26),
                (43, 42), (49, 55), (60, 65), (80, 67), (96, 60)]
        fur = "#93a9b5" if self.bicolor else self.coat
        c.vignette(edge, mix(fur, IVORY, .42), mix(fur, INK, .4))
        c.inlay(self.art, self.study.tail, cut=edge)
        c.line([*edge, edge[0]], INK, 4)
        c.line([(52, 14), (36, 23), (26, 40), (31, 57), (47, 70)],
               mix(fur, IVORY, .65), 2.8)
        c.line([(24, 60), (38, 77), (57, 83), (75, 79)], INK, 2.2)
        if self.style in ("flame", "chef"):
            c.poly([(63, 86), (36, 79), (22, 61), (33, 65), (20, 46), (20, 29),
                    (25, 36), (36, 19), (53, 12), (35, 36), (36, 59), (50, 69),
                    (62, 71), (52, 74)], "#e9692d", "#78271c", 2)
            c.line([(36, 29), (28, 45), (31, 55), (44, 70)], "#ffe77a", 3.5)
        elif self.style == "keeper":
            self.crystal(c, 29, 67, 23, 34)
            self.crystal(c, 42, 78, 18, 26)

    def leg(self, c, i):
        # Short, weight-bearing shanks. The running paws do not all point
        # down: 5 sweeps left, 6 kicks right and 7 lands on the opposite heel.
        if i == 5:
            edge = [(95, 6), (98, 31), (77, 44), (70, 66), (46, 71), (40, 87),
                    (11, 92), (4, 66), (11, 47), (31, 36), (42, 41), (59, 17)]
            toe, foot, step, sign = 38, 71, -12, -1
        elif i in (2, 7):
            edge = [(31 if i == 2 else 56, 5), (95, 10), (87, 40), (96, 56),
                    (71, 52), (71, 75), (60, 91), (16, 94), (5, 81),
                    (8, 63), (26, 49), (30, 36)]
            toe, foot, step, sign = 61, 78, -18, -1
        elif i in (3, 4, 8, 9):
            edge = [(7, 10), (71, 5), (70, 31), (74, 52), (92, 67), (96, 85),
                    (78, 93), (32, 91), (24, 73), (9, 68), (17, 56), (5, 43)]
            toe, foot, step, sign = 34, 75, 19, 1
        else:
            edge = [(5, 9), (63, 6), (72, 32), (88, 47), (82, 56), (95, 69),
                    (94, 91), (36, 92), (26, 68), (13, 72), (16, 54), (4, 46)]
            toe, foot, step, sign = 41, 77, 18, 1
        rear = self.bicolor and i in (2, 3)
        if self.pack and i == 1:
            edge[:2] = [(1,1),(66,2)]
        shared = self.bicolor and i in (5, 6, 7)
        fur = "#a0bac8" if rear else self.coat
        shade = mix(fur, INK, .37 if i in (1, 3) else .14)
        c.vignette(edge, fur, shade)
        c.inlay(self.art, (19, 54, 31, 74) if rear else self.study.locks,
                (0, 0, 100, 71), cut=edge)
        if shared:
            # These three drawings alternate between the front and back pair
            # during a single run cycle. Carry both colours across the joint.
            seam = {5: [(96, 14), (84, 41), (60, 46), (65, 36), (41, 50), (53, 25)],
                    6: [(9, 15), (41, 21), (46, 35), (34, 30), (54, 51), (34, 45), (23, 63)],
                    7: [(57, 11), (88, 17), (79, 24), (80, 46), (70, 39), (60, 62),
                        (59, 50), (39, 56)]}[i]
            c.inlay(self.art, (20, 53, 32, 76), cut=seam)
            c.line(seam[1:], INK, 1.5)
        c.line([*edge, edge[0]], INK, 3.9)
        claw = IVORY if self.wolf else mix(self.study.nose, IVORY, .18)
        if self.pack:
            claw = mix(self.coat, self.light, .18)
        for j in range(3):
            x, y = toe+step*j, foot-3*(j == 1)
            c.oval((x-13, y-13, x+13, y+15), shade, INK, 2.7)
            c.poly([(x-8*sign, y+1), (x+sign, y-4), (x+10*sign, y+1),
                    (x+16*sign, y+18), (x-4*sign, y+10)], claw, INK, 3)
