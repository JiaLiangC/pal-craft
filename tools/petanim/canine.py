"""Articulated canids and catcoons. All landmarks are in left-facing art space."""
from dataclasses import dataclass, replace
from math import cos, hypot, pi, sin

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageOps

from .catalog import timing
from .core import Frame, canvas, cut, erase, ink, joint, smooth, pulse, transform
from .deform import Ribbon
from .dynamics import Gait, gait, ring
from .mechanics import Path


@dataclass(frozen=True)
class Coat:
    # Crown to throat; above the tail to below it; then the belly from left to right.
    neck: tuple
    tail: tuple
    hem: tuple
    shoulder: tuple
    hip: tuple
    eye: tuple
    paw: tuple
    jaw: tuple
    rear_paw: tuple = ()
    cat: bool = False


_HOUND = Coat(
    ((330, 119), (303, 137), (284, 137), (307, 172), (266, 147), (286, 186),
     (246, 162), (259, 209), (228, 180), (231, 216), (208, 189), (199, 229),
     (188, 206), (164, 251), (168, 221), (132, 262), (135, 228), (81, 267), (51, 242)),
    ((331, 150), (309, 189), (323, 209), (315, 207), (341, 238), (337, 235), (358, 255)),
    ((66, 297), (103, 302), (118, 317), (118, 306), (150, 326), (149, 308),
     (179, 333), (175, 316), (201, 326), (196, 310), (235, 338), (228, 313),
     (262, 328), (253, 306), (294, 324), (281, 303), (319, 318), (313, 304), (365, 329)),
    (155, 259), (293, 262), (131, 141, 28, 17), (166, 347, 221, 380),
    ((41, 183), (74, 187), (102, 198), (136, 200), (163, 227), (91, 225), (47, 209)),
)
_FIRE = Coat(
    ((285, 71), (282, 125), (256, 138), (289, 166), (243, 143), (254, 174),
     (223, 154), (239, 204), (207, 172), (219, 215), (184, 180), (188, 217),
     (165, 195), (148, 243), (143, 211), (113, 246), (115, 224), (64, 239)),
    ((322, 192), (316, 234), (322, 250), (341, 266), (333, 265), (364, 290)),
    ((56, 288), (86, 291), (113, 330), (117, 308), (148, 337), (145, 309),
     (171, 326), (168, 311), (213, 339), (205, 311), (247, 328), (235, 310),
     (277, 329), (269, 311), (309, 336), (303, 317), (352, 338)),
    (153, 262), (288, 268), (129, 147, 28, 26), (164, 349, 212, 380),
    ((45, 176), (78, 175), (94, 187), (122, 199), (133, 229), (80, 225), (34, 202)),
)
_ICE = Coat(
    ((312, 133), (286, 150), (252, 146), (281, 165), (229, 148), (242, 182),
     (211, 158), (208, 210), (189, 179), (175, 220), (162, 191), (143, 236),
     (137, 208), (118, 246), (105, 219), (82, 245), (72, 221), (39, 243)),
    ((323, 188), (320, 234), (327, 262), (342, 298), (339, 297), (382, 328)),
    ((58, 320), (89, 298), (111, 331), (107, 308), (147, 343), (142, 314),
     (167, 341), (173, 306), (192, 328), (206, 304), (231, 341), (228, 310),
     (261, 331), (251, 307), (296, 339), (280, 304), (355, 340)),
    (150, 256), (281, 266), (118, 162, 27, 23), (164, 349, 216, 380),
    ((36, 201), (56, 202), (81, 211), (112, 214), (108, 236), (66, 236), (31, 217)),
)
_DUAL = Coat(
    ((303, 123), (275, 135), (249, 134), (287, 157), (244, 138), (263, 179),
     (226, 154), (239, 192), (201, 173), (201, 210), (176, 185), (166, 221),
     (151, 186), (131, 219), (126, 194), (101, 216), (98, 203), (69, 224), (42, 208)),
    ((309, 134), (301, 176), (322, 201), (299, 192), (342, 225), (333, 224), (385, 252)),
    ((66, 297), (102, 310), (111, 294), (149, 326), (146, 300), (180, 323),
     (174, 301), (210, 326), (202, 303), (237, 326), (232, 307), (278, 328),
     (264, 303), (310, 325), (301, 300), (375, 326)),
    (153, 255), (293, 255), (120, 135, 25, 17), (160, 345, 220, 380),
    ((41, 172), (68, 179), (93, 184), (127, 191), (137, 209), (70, 208), (39, 191)),
    (288, 340, 346, 374),
)
_ALPHA = Coat(
    ((312, 108), (290, 160), (248, 171), (274, 194), (220, 176), (235, 192),
     (187, 184), (213, 211), (165, 203), (191, 226), (149, 221), (169, 247),
     (139, 237), (146, 269), (121, 265), (75, 313), (28, 317)),
    ((295, 128), (301, 184), (320, 207), (329, 229), (315, 222), (366, 267)),
    ((53, 281), (109, 273), (127, 299), (126, 278), (153, 315), (151, 286),
     (195, 330), (181, 289), (218, 311), (209, 284), (261, 304), (249, 272),
     (293, 300), (278, 266), (331, 296), (326, 274), (372, 302)),
    (119, 245), (294, 243), (111, 165, 30, 16), (44, 331, 134, 379),
    ((15, 202), (30, 213), (43, 211), (60, 242), (90, 248), (105, 217),
     (121, 245), (124, 275), (90, 294), (71, 314), (18, 276)),
)
_CHEF = Coat(
    ((209, 35), (222, 92), (207, 119), (205, 152), (186, 158), (211, 179),
     (169, 169), (193, 196), (150, 186), (166, 220), (131, 200),
     (137, 232), (118, 226), (75, 294), (12, 280)),
    ((306, 82), (301, 124), (315, 154), (315, 190), (313, 208), (318, 236), (337, 267), (392, 285)),
    ((64, 294), (92, 310), (100, 292), (123, 309), (121, 282), (162, 330),
     (157, 297), (188, 328), (182, 296), (219, 316), (205, 287), (246, 318),
     (233, 291), (279, 323), (269, 289), (318, 320), (307, 289), (375, 327)),
    (137, 239), (288, 251), (103, 164, 26, 18), (91, 344, 148, 377),
    ((19, 204), (41, 211), (62, 215), (70, 241), (89, 244), (98, 217),
     (116, 241), (126, 268), (85, 277), (68, 295), (17, 264)),
)
_WARDEN = Coat(
    ((250, 78), (223, 124), (203, 144), (203, 166), (237, 189), (193, 178),
     (213, 197), (178, 189), (191, 219), (155, 206), (161, 228), (120, 245),
     (102, 262), (86, 246), (62, 266), (26, 258)),
    ((314, 168), (302, 213), (313, 243), (306, 242), (325, 280), (316, 274), (338, 322), (391, 351)),
    ((45, 311), (95, 332), (111, 320), (143, 340), (134, 314), (165, 344),
     (180, 315), (200, 331), (213, 306), (235, 336), (232, 314), (264, 339),
     (254, 312), (298, 342), (282, 306), (349, 340)),
    (145, 263), (278, 265), (108, 184, 25, 22), (160, 346, 216, 380),
    ((32, 213), (55, 215), (83, 224), (103, 227), (94, 249), (58, 244), (35, 229)),
)
_KEEPER = Coat(
    ((269, 64), (281, 123), (247, 135), (279, 161), (225, 144), (247, 169),
     (196, 152), (216, 186), (176, 159), (188, 193), (156, 173),
     (158, 204), (133, 186), (121, 217), (92, 229), (69, 253), (19, 261)),
    ((259, 65), (267, 120), (284, 161), (301, 200), (275, 197), (308, 226),
     (301, 216), (331, 247), (392, 270)),
    ((46, 268), (93, 288), (99, 269), (136, 306), (134, 285), (162, 331), (175, 289),
     (203, 311), (201, 286), (242, 316), (236, 292), (278, 311), (263, 279),
     (309, 312), (297, 278), (368, 306)),
    (123, 234), (286, 242), (98, 151, 25, 13), (43, 328, 127, 379),
    ((30, 196), (49, 193), (56, 214), (66, 194), (76, 208), (91, 201), (100, 203),
     (116, 205), (103, 226), (76, 238), (65, 259), (34, 250)),
    (282, 323, 359, 375),
)
_FLAME = Coat(
    ((273, 69), (258, 122), (221, 147), (261, 172), (201, 159), (230, 184),
     (178, 165), (200, 198), (153, 176), (164, 201), (124, 189), (143, 215),
     (102, 202), (77, 219), (60, 242), (11, 237)),
    ((265, 94), (281, 174), (288, 213), (322, 231), (294, 225), (355, 261), (392, 265)),
    ((61, 267), (94, 288), (103, 268), (138, 295), (131, 274), (166, 301), (164, 263),
     (201, 291), (189, 269), (229, 296), (220, 263), (271, 283), (264, 257),
     (304, 287), (289, 253), (353, 276)),
    (141, 232), (275, 232), (87, 160, 23, 11), (148, 345, 210, 380),
    ((39, 202), (46, 200), (54, 211), (59, 198), (65, 206), (85, 191),
     (97, 201), (86, 213), (60, 235), (46, 233)),
)
_LUNAR = replace(
    _FLAME, eye=(100, 148, 22, 12), paw=(160, 342, 224, 380),
    neck=((279, 86), (285, 143), (246, 147), (274, 171), (218, 154), (246, 184),
          (193, 159), (224, 194), (161, 164), (187, 202), (143, 178), (140, 209),
          (112, 194), (86, 210), (63, 239), (9, 242)),
    tail=((285, 126), (286, 193), (316, 215), (290, 209), (332, 242), (375, 267)),
    jaw=((44, 203), (50, 194), (56, 206), (63, 191), (69, 200), (93, 178),
         (107, 194), (80, 210), (67, 237), (43, 220)),
)
_SHADOW = replace(
    _FLAME, eye=(93, 162, 25, 13), paw=(150, 343, 209, 380),
    neck=((275, 72), (266, 121), (233, 141), (261, 172), (208, 154), (240, 186),
          (185, 166), (212, 201), (151, 174), (169, 205), (131, 182), (138, 207),
          (111, 192), (89, 216), (71, 249), (11, 250)),
    tail=((274, 88), (265, 146), (288, 190), (312, 219), (290, 209), (337, 250), (392, 272)),
    jaw=((44, 215), (54, 211), (61, 218), (69, 206), (76, 212), (95, 190),
         (106, 202), (87, 222), (72, 247), (45, 241)),
)
_ASH = replace(
    _LUNAR, eye=(110, 151, 26, 14), paw=(171, 341, 228, 380),
    tail=((289, 114), (283, 181), (315, 210), (285, 199), (348, 250), (392, 262)),
    jaw=((50, 204), (58, 196), (67, 211), (77, 195), (82, 201), (103, 184),
         (114, 194), (99, 211), (80, 242), (51, 227)),
)
_FANG = replace(
    _LUNAR, eye=(87, 172, 27, 13), paw=(160, 344, 227, 380),
    neck=((272, 111), (257, 153), (228, 145), (210, 163), (249, 187), (200, 172), (230, 204),
          (171, 179), (198, 205), (139, 187), (152, 220), (113, 194), (114, 220),
          (80, 260), (12, 262)),
    tail=((295, 129), (304, 194), (316, 214), (328, 224), (347, 237), (355, 284), (394, 292)),
    jaw=((61, 228), (69, 215), (75, 226), (100, 198), (114, 207),
         (93, 232), (79, 261), (63, 250)),
)
_CAT = Coat(
    ((224, 146), (205, 177), (213, 188), (178, 210), (145, 217), (147, 228),
     (136, 220), (151, 247), (142, 241), (149, 270), (128, 259), (119, 273),
     (104, 262), (98, 271), (41, 273)),
    ((244, 108), (265, 222), (292, 262), (304, 310), (298, 350), (275, 382)),
    ((70, 270), (99, 304), (101, 292), (124, 318), (122, 309), (154, 328),
     (169, 314), (182, 320), (225, 312), (268, 330), (294, 319), (305, 301)),
    (131, 274), (260, 273), (64, 220, 23, 19), (127, 358, 163, 380), (), cat=True,
)
_STEWARD = Coat(
    ((232, 82), (207, 132), (206, 155), (185, 180), (153, 176), (166, 199),
     (157, 196), (162, 216), (146, 208), (152, 234), (125, 220), (119, 233),
     (101, 219), (84, 229), (42, 222)),
    ((221, 31), (222, 139), (251, 203), (282, 233), (302, 286), (307, 328),
     (294, 356), (274, 388)),
    ((52, 255), (96, 298), (103, 289), (124, 309), (145, 302), (157, 319),
     (189, 301), (215, 310), (257, 319), (286, 309), (324, 291)),
    (129, 252), (256, 262), (68, 181, 24, 19), (125, 354, 161, 380), (), cat=True,
)
_COATS = {
    "pet_hound_base": _HOUND, "pet_firehound_base": _FIRE, "pet_icehound_base": _ICE,
    "pet_frostfire_hound": _DUAL, "pet_hound_alpha": _ALPHA, "pet_hound_shiny": _ALPHA,
    "pet_firehound_chef": _CHEF, "pet_firehound_shiny": _CHEF,
    "pet_icehound_warden": _WARDEN, "pet_icehound_shiny": _WARDEN,
    "pet_evo_frostfirehound_dual_temperature_keeper": _KEEPER, "pet_frostfirehound_shiny": _KEEPER,
    "pet_evo_hound_flame_wolf": _FLAME, "pet_evo_hound_lunar_wolf": _LUNAR,
    "pet_evo_hound_shadow_hound": _SHADOW, "pet_evo_firehound_ash_hound": _ASH,
    "pet_evo_icehound_frost_fang": _FANG, "pet_catcoon": _CAT,
    "pet_evo_catcoon_warehouse_steward": _STEWARD, "pet_catcoon_shiny": _STEWARD,
}

_INK = "#211b19"
_FANG_BONE = "#d6c6a4"
_OPEN = (_ALPHA, _CHEF, _KEEPER, _FLAME, _LUNAR, _SHADOW, _ASH, _FANG)

# The back edge sits beneath the animated crown, not across it. Keep the bell,
# crystals, saddle and steam attached to the trunk even during a full lunge.
_COLLARS = {
    _HOUND: ((321, 189), (271, 170), (245, 148), (175, 132), (155, 189), (110, 215), (49, 231)),
    _FIRE: ((304, 158), (253, 157), (202, 133), (144, 143), (133, 187), (84, 208), (54, 221)),
    _ICE: ((303, 165), (253, 154), (205, 149), (162, 154), (141, 187), (97, 217), (34, 245)),
    _DUAL: ((296, 159), (242, 141), (178, 132), (143, 177), (92, 199), (29, 214)),
    _ALPHA: ((316, 197), (240, 171), (149, 164), (122, 227), (112, 265), (65, 313)),
    _CHEF: ((208, 148), (166, 150), (118, 184), (116, 235), (79, 280)),
    _WARDEN: ((231, 102), (221, 147), (202, 152), (180, 170), (140, 181), (113, 215),
              (79, 238), (31, 254)),
    _KEEPER: ((260, 138), (214, 142), (135, 136), (102, 197), (86, 232), (40, 258)),
    _FLAME: ((274, 159), (208, 154), (116, 145), (93, 191), (60, 239)),
    _LUNAR: ((286, 158), (222, 145), (124, 138), (102, 187), (60, 229)),
    _SHADOW: ((268, 157), (188, 147), (115, 149), (100, 195), (65, 247)),
    _ASH: ((289, 158), (218, 143), (138, 143), (105, 190), (77, 244)),
    _FANG: ((257, 148), (226, 151), (210, 163), (177, 172), (126, 155), (105, 204), (66, 267)),
    _CAT: ((194, 177), (156, 195), (109, 225), (97, 248), (55, 260)),
    _STEWARD: ((223, 145), (145, 164), (119, 190), (90, 205), (40, 218)),
}


def _shade(image, factor):
    return ImageEnhance.Brightness(image).enhance(factor)


def _connected(image, seed, keep=()):
    # Severing a serrated contour can maroon a tooth or two. Retain the anchored
    # mass and only the deliberately separate sparks, steam and shiny glints.
    alpha = image.getchannel("A")
    flood = alpha.point(lambda a: 255 if a > 64 else 0)
    if not flood.getpixel(seed):
        raise ValueError(f"Lost fur at {seed}")
    ImageDraw.floodfill(flood, seed, 127)
    mask = flood.point(lambda m: 255 if m == 127 else 0)
    d = ImageDraw.Draw(mask)
    for box in keep:
        d.rectangle(box, fill=255)
    image.putalpha(ImageChops.multiply(alpha, mask.filter(ImageFilter.MaxFilter(3))))
    return image


def _split(im, a):
    tail_mask = ((399, 0), (a.tail[0][0], 0), *a.tail, (399, a.tail[-1][1]))
    tail = cut(im, tail_mask)
    torso = erase(im, tail_mask)
    face = ((0, 0), (a.neck[0][0], 0), *a.neck, (0, a.neck[-1][1]))
    head = cut(torso, face)
    body = cut(torso, ((0, 0), (399, 0), (399, a.hem[-1][1]), *reversed(a.hem), (0, a.hem[0][1])))
    collar = _COLLARS[a]
    body = erase(body, ((0, 0), (collar[0][0], 0), *collar, (0, collar[-1][1])))
    if a is _ICE or a is _WARDEN:
        body = erase(body, ((295, 315), (399, 330), (399, 378), (312, 378)))
    if a is _STEWARD:
        bag = ((149, 260), (202, 281), (250, 281), (276, 280), (292, 377),
               (252, 377), (236, 356), (201, 353), (192, 295), (134, 268))
        body.alpha_composite(cut(im, bag), (0, -31))
    if a in (_ALPHA, _ASH, _FANG):
        tail = _connected(tail, (341, 222))
    return ink(body, 1, _INK), ink(head, 1, _INK), ink(tail, 1, _INK)


def _lid(im, eye):
    x, y, w, h = eye
    rx, ry = w // 2 + 4, h // 2 + 5
    lid = canvas()
    patch = im.crop((x + rx, y - ry, x + 3 * rx, y + ry))
    lid.paste(patch, (x - rx, y - ry))
    mask = Image.new("L", lid.size)
    ImageDraw.Draw(mask).ellipse((x - rx, y - ry, x + rx, y + ry), fill=255)
    lid.putalpha(mask)
    d = ImageDraw.Draw(lid)
    d.line(((x - rx, y + 1), (x - 4, y + 4), (x + 5, y + 3), (x + rx + 2, y - 5)),
           fill=_INK, width=4)
    return lid


def _foot(im, box):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    # Preserve the original claws and heel. The point above the toes binds to the hock.
    paw = cut(im.crop(box), ((0, .38*h), (.23*w, .16*h), (.51*w, 0), (.93*w, 0),
                             (w, .25*h), (w, h), (0, h)))
    width = min(70, w)
    height = round(h * width / w)
    paw = paw.resize((width, height), Image.Resampling.LANCZOS)
    out = canvas()
    out.alpha_composite(paw, (200 - round(.63 * width), 200 - round(.31 * height)))
    return ink(out, 1, _INK)


def _segment(im, anchor, width, upper):
    # Both segments bind straight down, 64 units long. Fur covers the round joint.
    x, y = anchor
    half = width * (.53 if upper else .35)
    fur = im.crop((x - 19, y - 10, x + 19, y + 46))
    fur = fur.resize((round(half * 2.7), 120), Image.Resampling.BICUBIC)
    texture = canvas()
    texture.paste(fur, (200 - fur.width // 2, 170))
    contour = [(-.94, 2), (-.62, -12), (.05, -16), (.68, -12), (1, 4),
               (.94, 21), (1.17, 35), (.86, 29), (1.07, 52), (.75, 47),
               (.69, 66), (.25, 73), (-.36, 72), (-.68, 63), (-.79, 46),
               (-1.05, 52), (-.86, 37), (-1.14, 43), (-.95, 22)]
    polygon = [(200 + u * half, 200 + v) for u, v in contour]
    mask = Image.new("L", texture.size)
    ImageDraw.Draw(mask).polygon(polygon, fill=255)
    wash = Image.new("RGBA", texture.size, im.getpixel((x, y))[:3])
    wash.alpha_composite(texture)
    wash.putalpha(mask)
    d = ImageDraw.Draw(wash, "RGBA")
    for u, v, tip, end in ((-.72, 11, -.64, 29), (-.51, 25, -.48, 48),
                           (.87, 20, .64, 39), (.62, 31, .46, 54), (.12, 42, .24, 65)):
        d.polygon(((200 + u * half, 200 + v), (197 + u * half, 200 + v + 5),
                   (200 + tip * half, 200 + end)), fill=_INK)
    return ink(_shade(wash, .96 if upper else .86), 2, _INK)


def _mouth(head, a):
    jaw = ink(cut(head, a.jaw), 1, _INK)
    tip = max(a.jaw, key=lambda p: p[0])
    hinge = (tip[0] - 12, tip[1] - (10 if a in _OPEN else 6))
    clearance = (a.jaw[0], *a.jaw[1:5], tip, (tip[0] - 21, 350), (0, 350))
    if a not in _OPEN:
        clearance = (*a.jaw[:5], (tip[0] - 21, 350), (0, 350))
    if a is _FANG:
        clearance = (*a.jaw[:5], (78, 278), (0, 284))
    head = erase(erase(head, a.jaw), clearance)
    if a in _OPEN or a is _DUAL:
        head = _connected(head, a.eye[:2], ((0, 0, 399, a.eye[1] - 26),))
    if a not in _OPEN:
        x, y = a.jaw[1]
        x += 14
        d = ImageDraw.Draw(head)
        d.polygon(((x - 5, y - 2), (x + 6, y), (x, y + 15)),
                  fill=_FANG_BONE, outline=_INK, width=2)
    throat = canvas()
    d = ImageDraw.Draw(throat)
    x, y = hinge
    if a in (_ALPHA, _CHEF):
        x, y = (107, 235) if a is _ALPHA else (97, 225)
        hinge = (x, y)
        jaw = _connected(jaw, (74, 266))
        d.polygon(((x - 50, y - 38), (x + 9, y - 39), (x + 8, y + 23),
                   (x - 51, y + 23), (x - 35, y + 5)), fill="#211815")
        d.polygon(((x - 45, y + 21), (x - 27, y + 10), (x - 13, y + 14),
                   (x - 10, y + 23)), fill="#8d4346")
    elif a not in _OPEN:
        d.polygon(((x - 30, y - 34), (x + 9, y - 42), (x + 16, y + 2),
                   (x - 49, y - 9)), fill="#231915")
    throat.alpha_composite(jaw)
    return head, throat, hinge


def _limbs(r, im, a, side):
    legs = []
    for front, root in ((True, a.shoulder), (False, a.hip)):
        box = a.paw if front or not a.rear_paw else a.rear_paw
        width = min(70, box[2] - box[0])
        sample = root
        if not front and a in (_ICE, _WARDEN):
            sample = (301, 277)
        elif not front and a is _STEWARD:
            sample = (179, 300)
        paw = _foot(im, box)
        upper = _segment(im, sample, width, True)
        lower = _segment(im, sample, width, False)
        for near in (False, True):
            name = ("fore" if front else "hind") + ("_l" if near else "_r")
            z = (-8 if near else -16) + (3 if front else 0)
            if not side:
                z = -5 if front == (r.view == "front") else -15
            for i, (suffix, part) in enumerate((("_arm", upper), ("_shin", lower), ("_paw", paw))):
                art = part if near or not side else _shade(part, .69)
                if not side:
                    if front != (r.view == "front"):
                        art = _shade(art, .74)
                    if near:
                        art = ImageOps.mirror(art)
                r.part(name + suffix, art, (200, 200), z=z + i)
            legs.append((name, front, near, root, paw.getbbox()[3] - 200))
    return legs


def _place_leg(f, name, root, target, front, scale, angle, fold, side):
    # The shoulder slides with the reach, but never with a planted foot. Avoid
    # a square-root IK singularity as the knee straightens at full extension.
    x, y = root
    dx, dy = target[0] - x, target[1] - y
    if side:
        load = smooth((147 - hypot(dx, dy)) / 94)
        bend = (10 + 18*load) if front else -(16 + 21*load)
        normal = hypot(dx, max(49, dy))
        knee = (x + .46*dx + bend*max(49, dy)/normal,
                y + .48*dy - bend*dx/normal)
    else:
        # The far-side upper joint disappears inside the coat when viewed
        # end-on. Keep a little projected length instead of turning it over.
        rise = .5 * (38 - dy + hypot(38 - dy, 9))
        y -= rise
        dy += rise
        root = (x, y)
        knee = x + .49*dx + fold*.17, y + .49*dy
    close = not side and front == (f.rig.view == "front")
    f.fit(name + "_arm", (200, 200), (200, 264), root, knee, scale)
    f.fit(name + "_shin", (200, 200), (200, 264), knee, target, scale)
    if close:
        f.z[name + "_shin"] = .5
    f.set(name + "_paw", target[0] - 200, target[1] - 200, angle, scale, scale,
          z=1 if close else None)


# Withers, pelvis, lumbar bow, extension, fore-aft shift. The forefeet take
# the landing first; the back rounds as the hocks pass beneath the chest.
_BOUND = Path(
    (0, -36, -43,  5,  .14, -5), (.10, -12, -38,  2,  .10, -9),
    (.23, 20, -16, -9, -.04, -5), (.35,  7, -17, -15, -.13, 3),
    (.46, -18, -13, -24, -.18, 7), (.54, -24, -3, -21, -.14, 6),
    (.67, -22, 20, -8, -.03, 1), (.78, -37,  5,  1,  .08, -3),
    (.91, -46, -32, 7, .15, -4), period=1)
_NECK = Path(
    (0, 15,  5, -7, .28), (.13, 12, -6,  -4, .13), (.28, -6,  7,  1, .36),
    (.43, -8, 12,  6, .48), (.58, -2,  2,  4, .40), (.74,  9, -4, -4, .19),
    (.89, 16,  4, -9, .27), period=1)
_WALK = Path(
    (0, -3, 1.2, -2, .01), (.18, 5, -2.1, -4, -.026), (.45, 3, -.4, -1, 0),
    (.72, -6, 2.1, 2, .027), (.88, -7, 1.5, 1, .023), period=1)


def _contact(b, front, near):
    if b.run:
        delay = .070 if b.cat else .106
        return (.115 if front else .602) + (0 if near else delay)
    return (0 if front else .41) + (.5 if near else 0)


def _stride(b, front, near):
    contact = _contact(b, front, near)
    x, y, roll = b.step.step(-contact)
    u = ((b.phase-contact) % 1 - b.step.duty) / (1 - b.step.duty)
    if u <= 0:
        return x, y, 0
    if not b.run:
        return x, y, -roll * (.79 if front else 1)
    # Raise the hocks immediately after push-off and reach with the forepaw
    # before landing. Corrections and their derivatives vanish at both contacts.
    push = pulse(u, 0, .18, .46)
    probe = pulse(u, .51, .82, 1)
    if front:
        x -= 29 * push
        y -= 14*push + 42*probe
        roll += 11*push - 17*probe
    else:
        x += 25 * probe
        y -= 41*push + 9*probe
        roll += 34*push - 6*probe
    # Spread the swing across the passing pose. Without this the leg spins
    # through near-vertical in one exposure, most visibly in the fast cat gait.
    passing = pulse(u, .18, .5, .82)
    x += (180 if b.cat else 225)*(u-.5)*passing
    if b.cat:
        y = y*(.89 if front else .81) + 8*passing
        roll *= .78
    elif near:
        y -= 8*pulse(u, .49, .71, .94)
    if not b.cat:
        y += 4*passing
    return x, y, -roll


# Jaw and muzzle lead the brake. The rib cage keeps travelling after contact;
# the feet then replant independently instead of rewinding the leap.
_LUNGE = Path(
    (0, 0, 0, 0, 0, 0), (.11, 12, 8, -3, -.04, -6),
    (.24, 29, 27, -8, -.13, -13), (.31, 19, 14, -1, -.05, -6),
    (.40, -23, -27, 8, .09, 4), (.50, -74, -33, -2, .14, 9),
    (.56, -83, -12, -7, .09, 2), (.635, -64, 19, -10, -.05, -8),
    (.71, -35, 13, -3, -.09, -13), (.84, -5, -5, 2, .01, -3),
    (.94, 2, -1, 0, .004, 0), period=1)
_BITE = Path(
    (0, 0, 0, 0, 0), (.22, -8, 8, -6, .26), (.31, -3, 9, 0, .72),
    (.41, 18, 0, 7, 1.15), (.46, 24, 1, 2, .92),
    (.50, 25, 6, -5, -.74), (.55, 18, 1, -6, -.56),
    (.64, -5, -4, 2, .13), (.74, -7, 7, 4, .34), (.91, 0, 1, -2, .02), period=1)
_CATCH = Path(
    (0, 0, 0, 0), (.18, 0, 0, 0), (.29, 13, -33, -22),
    (.38, -44, -74, -13), (.48, -138, -77, 14), (.55, -120, -37, 9),
    (.61, -95, 0, 0), (.70, -95, 0, 0), (.81, -42, -34, -22),
    (.92, 0, 0, 0), period=1)
_KICK = Path(
    (0, 0, 0, 0), (.355, 0, 0, 0), (.43, 24, -20, -30),
    (.52, 13, -62, -48), (.60, -18, -45, -23), (.69, -33, 0, 0),
    (.76, -33, 0, 0), (.86, -16, -22, -19), (.95, 0, 0, 0), period=1)
_RAKE = Path(
    (0, 0, 0, 0), (.14, 0, 0, 0), (.25, 4, -37, -29),
    (.39, -106, -124, -25), (.46, -189, -153, 9),
    (.50, -221, -115, 21), (.56, -192, -52, 9), (.64, -91, 0, 0),
    (.71, -91, 0, 0), (.83, -44, -38, -17), (.94, 0, 0, 0), period=1)


@dataclass
class _Beat:
    phase: float
    step: Gait | None = None
    run: bool = False
    strike: bool = False
    cat: bool = False
    x: float = 0
    y: float = 0
    pitch: float = 0
    arch: float = 0
    bow: float = 0
    nod: float = 0
    look: float = 0
    throat: float = 0
    flick: float = 0
    wag: float = 0
    gape: float = 0
    low: float = 0
    fallen: float = 0
    bite: float = 0
    reach: float = 0
    flinch: float = 0
    swipe: float = 0
    brace: float = 0
    blink: bool = False


def _beat(f, a):
    action, t = f.action, f.phase
    b = _Beat(t, cat=a.cat)
    w = 2 * pi * t
    if action in ("walk", "run", "haul"):
        b.run = action == "run"
        cycles = 2 if a.cat else 1
        duty = (.214 if a.cat else .232) if b.run else (.49 if a.cat else .545)
        b.step = gait(f, cycles, duty, 60 if b.run else 32)
        b.phase = u = b.step.phase
        w *= cycles
        if b.run:
            shoulder, rump, b.bow, b.arch, b.x = _BOUND(u)
            b.y = .45 * (shoulder + rump)
            b.pitch = .19 * (rump - shoulder)
            b.look, b.throat, nod, b.gape = _NECK(u)
            b.nod = nod - .70*b.pitch
            # The poll counter-rotates to steady the gaze. The crest and tail
            # respond to the preceding acceleration rather than the current pose.
            b.flick = .38*(_BOUND(u-.086)[0] - shoulder) - .48*nod
            b.wag = 22 + .73*(_BOUND(u-.155)[1] - rump)
            if a.cat:
                b.bow *= 1.24
                b.arch *= 1.13
                b.nod *= .63
                b.wag = 28 + 14*sin(w-1.6)
                b.y = b.y*.88 - 4
        else:
            b.y, b.pitch, b.bow, b.arch = _WALK(2*u)
            lag, tilt, _, _ = _WALK(2*u - .19)
            b.nod = -1.36*tilt
            b.throat = .63*(lag-b.y)
            b.flick = .54*(_WALK(2*u-.34)[0]-lag)
            b.wag = (18 if a.cat else 11)*sin(w-.6) + 4*sin(2*w)
            b.gape = .12 + .1*sin(2*w)
    elif action == "cast":
        # Planted breath attack. The catcoon instead hooks a single forepaw.
        load = pulse(t, .01, .30, .48)
        cast = pulse(t, .31, .50, .79)
        settle = pulse(t, .55, .74, .98)
        b.x = 17*load - 28*cast - 11*settle
        b.y = 12*load - 7*cast + 6*settle
        b.arch = -.052*load + .038*cast
        b.pitch = 4*load - 4*cast
        b.nod = 16*load - 9*cast + 2*settle
        b.look = 18*cast - 4*load
        b.wag = -14*load + 21*cast - 8*settle
        b.gape = .34*load + .98*cast
        b.swipe = cast if a.cat else 0
        b.bow = -9*load + 6*cast
        b.flick = -9*load + 13*cast + 8*ring(f.frame, 12)
    elif action == "guard":
        brace = pulse(t, .01, .41, .98)
        recoil = pulse(t, .48, .57, .77)
        b.brace = brace
        b.x = 9*brace + 13*recoil
        b.y = 18*brace - 9*recoil
        b.pitch = -6*brace + 5*recoil
        b.nod = -8*brace + 4*recoil
        b.look = -8*brace
        b.wag = (39 if a.cat else 16)*brace + 9*recoil
        b.gape = .5*brace
        b.blink = recoil > .8
        b.bow = -14*brace
        b.arch = -.067*brace
        b.flick = 12*brace + 14*ring(f.frame, 12)
        b.swipe = .57*brace if a.cat else 0
    elif action == "attack":
        b.strike = True
        b.x, b.y, b.pitch, b.arch, b.bow = _LUNGE(t)
        b.look, b.throat, b.nod, b.gape = _BITE(t)
        b.bite = pulse(t, .34, .5, .70)
        b.flick = .36*(_LUNGE(t-.065)[1]-b.y) + 12*ring(f.frame, f.count/2)
        b.wag = .66*(_LUNGE(t-.12)[1]-b.y) + 18*ring(f.frame, f.count*.62, 1.1)
        if a.cat:
            b.x *= .79
            b.y -= 19*pulse(t,.24,.44,.64)
            b.bow -= 14*pulse(t,.15,.31,.49)
            b.nod += 7*b.bite
            b.wag *= -.72
    elif action in ("work", "pick", "tend", "dig", "chop", "mine"):
        b.reach = pulse(t, .08, .48, .87)
        scrape = pulse(t, .48, .65, .9)
        b.x = -17 * b.reach + 9 * scrape
        b.y = 14 * b.reach
        b.pitch = -8 * b.reach
        b.nod = -16 * b.reach + 7 * scrape
        b.wag = 13 * sin(w + .4)
        b.gape = .54 * b.reach
        b.bow = -8*b.reach
        b.flick = 7*scrape - 4*b.reach
    elif action in ("hit", "death"):
        b.flinch = pulse(t, .0, .20, .61)
        b.fallen = b.low = smooth((t - .26) / .46) if action == "death" else 0
        bounce = pulse(t, .26, .55, .88)
        b.x = 26 * b.flinch + 5 * bounce
        b.y = -21 * b.flinch + 11 * bounce + 56 * b.low
        b.pitch = 6 * b.flinch - 9 * b.low
        b.nod = 11 * b.flinch - 6 * bounce - 8 * b.low
        b.wag = 24 * b.flinch + 45 * b.low
        b.flick = -14*b.flinch + 8*ring(f.frame, 2)
        b.bow = -13*b.flinch
        b.gape = .84 * b.flinch
        b.blink = b.flinch > .41 or b.low > .3
    elif action.startswith("sleep"):
        b.low = smooth(f.sleep)
        breath = sin(w) if action == "sleep_loop" else 0
        b.y = b.low * (56 + 3 * breath)
        b.pitch = -3 * b.low
        b.nod = (-25 - 1.4 * breath) * b.low
        b.look = -4 * b.low
        b.wag = (41 + 3 * breath) * b.low
        b.bow = (-5 + 2.5*breath)*b.low
        b.flick = -8*b.low
        b.blink = b.low > .45
    elif action != "frozen":
        sniff = pulse(t, .09, .2, .32)
        b.y = 3 * sin(w)
        b.pitch = 1.2 * sin(w - .4)
        b.nod = 2 * sin(w + .34) - 5 * sniff + 4 * pulse(t, .48, .65, .83)
        b.look = 3 * sniff
        b.wag = 11 * sin(2*w - .7) + 4 * sin(w)
        b.gape = .11 * (1 - cos(w))
        b.bow = 3.7*sin(w - .79)
        b.flick = -14*pulse(t, .36, .43, .51) + 6*pulse(t, .44, .51, .59)
        b.blink = .77 <= t < .84
    return b


def _paw_path(b, front, near):
    if b.step:
        return _stride(b, front, near)
    if b.strike:
        if b.cat and front and near:
            return _RAKE(b.phase)
        path = _CATCH if front else _KICK
        x, y, angle = path(b.phase - (0 if near else .043))
        return x*(1 if near else .84), y, angle
    if front:
        x, y, angle = -54*b.low, 0, 0
        if near:
            x -= 86*b.swipe + 14*b.brace
            y -= 62*b.swipe
            angle -= 32*b.swipe
            scratch = pulse(b.phase, .19, .45, .69) if b.reach else 0
            x -= 52 * scratch
            y -= 37 * scratch
            angle -= 26 * scratch
    else:
        x, y, angle = -23*b.low, 0, 0
    if b.fallen:
        x += b.fallen * (36 if near else -25)
        y -= b.fallen * (18 if near else 6)
        angle -= b.fallen * (46 if near else 12)
    return x + 18 * b.flinch, y - 26 * b.flinch, angle + 16 * b.flinch


# Crown landmarks follow the line *above* the braid, so ear motion cannot
# pull a jewel, eyebrow or headband off the skull.
_CROWN = {
    _HOUND: (115, 185, 99), _FIRE: (93, 150, 103), _ICE: (100, 159, 127),
    _DUAL: (90, 151, 94), _ALPHA: (83, 154, 126), _CHEF: (72, 139, 121),
    _WARDEN: (87, 144, 146), _KEEPER: (43, 118, 110), _FLAME: (47, 112, 118),
    _LUNAR: (44, 122, 104), _SHADOW: (46, 113, 111), _ASH: (58, 128, 107),
    _FANG: (56, 128, 131), _CAT: (87, 136, 196), _STEWARD: (86, 136, 157),
}


def _tuft(image, a):
    x, u, y = _CROWN[a]
    ridge = ((x, y-5), (u-24, y+2), (u-16, y-4), (u+9, y+1),
             (u+21, y-5), (u+54, y), (u+73, y-9), (399, y-1))
    top = ((x, 0), (399, 0))
    crest = cut(image, (*top, *reversed(ridge)))
    skull = erase(image, (*top, *((px, py-17) for px, py in reversed(ridge))), 1)
    return skull, crest, (u, y-10)


def _ruff(image, a):
    # Part the bib along a lock of fur, overlapping the inside only. The
    # original lower silhouette must not remain behind the moving lock.
    x, y = a.shoulder
    end = min(174, x+28)
    bib = cut(image, ((0, y-29), (x-11, y-32), (end, y-10), (end-8, y+11),
                      (end+4, y+27), (end-5, y+43), (end+3, 368), (0, 368)))
    image = erase(image, ((0, y-8), (x-25, y-9), (end-24, y+22),
                          (end-30, y+30), (end-16, 370), (0, 370)), 1)
    return image, bib


def _spine(f, strip, a, b):
    # The chest is rigid. The next shared column is the flexible loin; its
    # dorsal edge rises more than the belly as the hind feet gather.
    up = 16 if a not in _OPEN else 5
    base = joint((209, 243), b.x-6, b.y-up, b.pitch, 1.01, 1-.14*b.low-.11*b.fallen)
    shift = (-69*b.arch, -69*b.arch, 9*b.arch, 133*b.arch)
    wave = (0, 0, b.bow, 0)
    columns = []
    for ((x, top), (_, bottom)), dx, bow in zip(strip.bind, shift, wave):
        columns.append((transform(base, (x+dx, top+bow)),
                        transform(base, (x+dx, bottom+.62*bow))))
    strip.deform(f, columns)


def _side(r, im, a):
    body, head, tail = _split(im, a)
    glints = ((259, 124, 284, 151), (53, 302, 79, 325)) if a is _WARDEN else ()
    body = _connected(body, (186, 252), glints)
    legs = _limbs(r, im, a, True)
    x, y = a.eye[:2]
    if not a.cat:
        body, bib = _ruff(body, a)
    top, floor = body.getbbox()[1::2]
    strip = Ribbon(r, "body", body, (0, 181, 241, 399), top-3, floor+3)
    if not a.cat:
        r.part("ruff", bib, (a.shoulder[0]-15, a.shoulder[1]-15), "body", -.5)
    rear = strip.triangles[-1][0]
    r.socket("slot_gear", "body", (a.shoulder[0]+16, a.shoulder[1]-12), 75)
    r.socket("slot_pack", rear, (a.hip[0]-27, a.hip[1]-50), 135)
    tail_root = a.tail[len(a.tail) // 2]
    if a.cat:
        tail_root = (293, 298)
    if a.cat:
        split = 245 if a is _CAT else 219
        tip = cut(tail, ((0, 0), (400, 0), (400, split+7), (0, split+7)))
        tail = erase(tail, ((0, 0), (400, 0), (400, split-9), (0, split-9)), 1)
    r.part("tail", tail, tail_root, rear, -3)
    if a.cat:
        r.part("tail_tip", tip, (304, split), "tail", -3.5)
    if a.jaw:
        head, jaw, hinge = _mouth(head, a)
    head, crest, pivot = _tuft(head, a)
    r.part("head", head, (x + 49, y + 49), "body", 3)
    r.part("crest", crest, pivot, "head", 2.5)
    r.socket("slot_head", "head", (x+14, y-65), 109 if not a.cat else 84)
    r.part("lid", _lid(im, a.eye), (x, y), "head", 5, False)
    if a.jaw:
        r.part("jaw", jaw, hinge, "head", 2)

    def pose(f):
        b = _beat(f, a)
        _spine(f, strip, a, b)
        drop = -2 if a in (_ALPHA, _CHEF) else 42
        f.set("head", -4-b.look, drop*b.low + 11*b.reach + b.throat, b.nod)
        f.set("crest", angle=b.flick)
        tx, ty = f.point(rear, tail_root)
        f.place("tail", joint(tail_root, tx-tail_root[0] - (17 if a is _FANG else 6),
                              ty-tail_root[1] - (11+12*b.low if a.cat else 0),
                              b.pitch + b.wag*(.64 if a.cat else 1), 1, 1))
        if a.cat:
            lag = 10*sin(2*pi*b.phase-1.3) if b.step else -.31*b.wag
            f.set("tail_tip", angle=lag)
        else:
            sweep = _paw_path(b, True, True)[0]
            f.set("ruff", dy=-.18*b.throat, angle=.065*sweep - .49*b.flick)
        f.set("lid", visible=b.blink)
        if a.jaw:
            angle = 9 + 13 * b.low - 17 * b.gape if a in _OPEN else -24 * max(0, b.gape)
            f.set("jaw", angle=angle)
        for name, front, near, root, bottom in legs:
            x, y, toe = _paw_path(b, front, near)
            scale = 1 if near else .88
            spread = (8 if near else -8) if b.step else (25 if near else -27)
            bias = -17 if front else 8
            target = (root[0] + spread + bias + x, 380 + y - bottom * scale - (0 if near else 9))
            sx, sy = f.point("body" if front else rear, root)
            glide = max(-22, min(22, .18*x))
            support = (sx + glide, sy - .18*abs(glide))
            _place_leg(f, name, support, target, front, scale, toe, 0, True)
        if b.strike and a.cat:
            for i, part in enumerate(("arm", "shin", "paw")):
                f.z["fore_l_" + part] = 3.1 + i*.1 if .28 < b.phase < .67 else -5+i
            f.markers["impact"] = f.point("fore_l_paw", (179, 206))
        elif b.strike or f.action == "cast":
            f.markers["impact"] = f.point("head", (a.jaw[0] if a.jaw else (28, a.eye[1]+16)))

    return pose


def _fold(im, seam, sx, left=False):
    # Cut along the projected sagittal plane, not the center of the source PNG.
    half = ImageOps.mirror(im.crop((0, 0, seam, 400))) if left else im.crop((seam, 0, 400, 400))
    half = half.resize((round(half.width * sx), 400), Image.Resampling.LANCZOS)
    out = canvas()
    out.alpha_composite(half, (200, 0))
    out.alpha_composite(ImageOps.mirror(half), (200 - half.width, 0))
    return out


_NOSES = {
    _HOUND: (25, 104, 61, 185), _FIRE: (20, 98, 57, 178),
    _ICE: (20, 137, 55, 203), _DUAL: (23, 105, 60, 176),
    _WARDEN: (19, 165, 53, 216), _ALPHA: (19, 144, 64, 187),
    _CHEF: (19, 134, 62, 182), _KEEPER: (20, 142, 42, 174),
    _FLAME: (19, 153, 39, 179), _LUNAR: (19, 137, 39, 164),
    _SHADOW: (19, 158, 39, 186), _ASH: (28, 143, 50, 170),
    _FANG: (19, 161, 39, 191),
}


def _snout(im, a, head):
    y = a.eye[1]
    open_mouth = a in _OPEN
    broad = not open_mouth or a in (_ALPHA, _CHEF)
    lip = y + (44 if open_mouth else 69)
    color = "#736355" if a in (_ALPHA, _CHEF) else _FANG_BONE
    # A recessed palate and separate mandible let the teeth meet on the bite frame.
    jaw = canvas()
    d = ImageDraw.Draw(jaw)
    d.ellipse((158, lip - 35, 242, lip + 32), fill="#2b1717", outline=_INK, width=4)
    d.ellipse((173, lip + 5, 227, lip + 28), fill="#8d4b49", outline=_INK, width=3)
    d.line(((194, lip + 7), (200, lip + 11), (201, lip + 21)), fill="#542927", width=2)
    chin = cut(im, ((109, 247), (119, 251), (141, 257), (171, 255), (196, 247), (187, 268),
                    (181, 263), (175, 274), (161, 272), (150, 282), (141, 270), (123, 273)))
    jaw.alpha_composite(ink(chin, 2, _INK), (48, lip - 239))
    d = ImageDraw.Draw(jaw)
    for s in (-1, 1):
        x = 200 + 34 * s
        d.polygon(((x - 8, lip + 15), (x + 8, lip + 14), (x + 3 * s, lip - 4)),
                  fill=color, outline=_INK, width=2)
    # A second patch of cheek fur bridges the two planes of the muzzle.
    patch = im.crop((a.eye[0] + 20, y + 7, a.eye[0] + 77, y + 57))
    muzzle = canvas()
    muzzle.alpha_composite(patch, (200, lip - 48))
    muzzle.alpha_composite(ImageOps.mirror(patch), (143, lip - 48))
    muzzle = cut(muzzle, ((143, lip - 17), (166, lip - 40), (200, lip - 48),
                          (234, lip - 40), (257, lip - 17), (249, lip), (217, lip + 1),
                          (200, lip - 7), (183, lip + 1), (151, lip)))
    head.alpha_composite(ink(muzzle, 2, _INK))
    d = ImageDraw.Draw(head)
    for s in (-1, 1):
        for i, h in ((23, 21 if open_mouth else 14), (10, 9 if open_mouth else 4)):
            x = 200 + i * s
            d.polygon(((x - 8, lip - 2), (x + 8, lip - 2), (x + 2 * s, lip + h)),
                      fill=color, outline=_INK, width=2)
    tile = im.crop(_NOSES[a])
    w, h = (38, 50) if broad and not open_mouth else ((36, 39) if broad else (24, 25))
    tile = tile.resize((w, h), Image.Resampling.LANCZOS)
    nose = canvas()
    nose.alpha_composite(tile, (200 - w, lip - h - 9))
    nose.alpha_composite(ImageOps.mirror(tile), (200, lip - h - 9))
    head.alpha_composite(ink(nose, 1, _INK))
    return jaw, (200, lip)


def _axial_head(im, head, a, back):
    x, y = a.eye[:2]
    if a.jaw:
        head = _mouth(head, a)[0]
    if back:
        return _fold(head, x + 33, .94), None, None, None
    seam = x - (35 if a.cat else 44)
    sx = .89 if a.cat or a in (_CHEF, _WARDEN) else .71
    lid = _fold(_lid(im, a.eye), seam, sx)
    head = _fold(head, seam, sx)
    # Keep one crest at the center, with the original tufts breaking symmetry.
    if a in (_HOUND, _FIRE, _DUAL, _CAT, _STEWARD):
        cx = x + (31 if a.cat else 49)
        top = y - (18 if a.cat else 37)
        tuft = cut(im, ((cx - 48, 0), (cx + 72, 0), (cx + 63, top - 13), (cx + 36, top + 5),
                        (cx, top + 12), (cx - 51, top - 4)))
        crown = canvas()
        crown.alpha_composite(ink(tuft, 1, _INK), (200 - cx, 0))
        crown.alpha_composite(head)
        head = crown
    if a.cat:
        d = ImageDraw.Draw(head)
        d.polygon(((179, y + 14), (192, y - 3), (200, y - 6), (212, y - 2),
                   (221, y + 14), (200, y + 25)), fill="#b0a99a")
        d.polygon(((187, y + 9), (213, y + 9), (208, y + 17), (200, y + 21),
                   (192, y + 17)), fill=_INK)
        d.line(((200, y + 21), (200, y + 25)), fill=_INK, width=2)
        return head, lid, None, None
    head = erase(head, ((153, y + 37), (247, y + 37), (238, y + 87),
                        (222, y + 60), (211, 348), (189, 348), (178, y + 60), (162, y + 87)))
    jaw, hinge = _snout(im, a, head)
    return head, lid, jaw, hinge


def _axial_body(body, a, back):
    if back:
        if a is _CHEF:
            return _fold(body, 253, 1.18)
        if a is _STEWARD:
            return _fold(body, 223, 1.19)
        seam = {_HOUND: 236, _FIRE: 256, _DUAL: 240, _KEEPER: 240}.get(a, 211)
        rump = _fold(body, seam, 1.16 if a in (_HOUND, _FIRE) else .99)
        return erase(rump, ((0, 0), (399, 0), (399, 178), (274, 153), (240, 163),
                            (200, 148), (160, 163), (126, 153), (0, 178)))
    if a is _WARDEN:
        return _fold(body, 108, .55)
    if a in _OPEN:
        chest = cut(body, ((78, 224), (136, 176), (229, 169), (238, 291),
                           (202, 318), (157, 333), (87, 305)))
        return ink(_fold(chest, 195, 1.04, True), 1, _INK)
    return _fold(body, a.shoulder[0] + 35, 1, True)


def _axial(r, im, a):
    back = r.view == "back"
    body, head, tail = _split(im, a)
    body = _connected(_axial_body(body, a, back), (200, 252))
    head, lid, jaw, hinge = _axial_head(im, head, a, back)
    legs = _limbs(r, im, a, False)
    r.part("body", body, (200, 250))
    if not a.cat:
        y = a.eye[1]-38
        crown = cut(head, ((0, 0), (400, 0), (400, y), (286, y+5), (202, y-6),
                           (121, y+5), (0, y)))
        head = erase(head, ((0, 0), (400, 0), (400, y-15), (208, y-23), (0, y-15)), 1)
    r.part("head", head, (200, 206), "body", -2 if back else 3)
    if not a.cat:
        r.part("crest", crown, (200, y-10), "head", -2.5 if back else 2.5)
    if lid:
        r.part("lid", lid, (200, a.eye[1]), "head", 5, False)
    if jaw:
        r.part("jaw", jaw, hinge, "head", 2)
    tx, ty = (293, 292) if a.cat else a.tail[len(a.tail) // 2]
    if back and a is _HOUND:
        tail = _shade(tail, 1.25)
    r.part("tail", tail, (tx, ty), "body", 5 if back else -6)

    def pose(f):
        b = _beat(f, a)
        side = 0
        if b.step:
            # Shift the nearer shoulder or hip over its current support.
            for near in (True, False):
                phase = (b.phase - _contact(b, not back, near)) % 1
                load = pulse(phase, 0, .45*b.step.duty, b.step.duty)
                side += (1 if near else -1)*load*(6 if b.run else 11)
        toward = 1 if not back else -1
        zoom = 1 - .0012 * b.x * toward
        base = 13 if a not in _OPEN else 7
        press = -toward*.88*b.pitch if b.step else 0
        f.set("body", side + .11 * b.x, b.y - base + press,
              side * .33 + b.flinch * 6 + 8 * b.fallen, zoom*(1-.21*b.arch),
              zoom * (1 - .12*b.low - .15*b.fallen - .0015*b.bow))
        head_y = -1.4*b.nod + 10*b.reach + 8*b.low + b.throat - 1.1*b.pitch - press
        if back:
            f.set("head", -.5*side, head_y - 8, -b.nod*.17 - .29*side, .95, .95)
        else:
            f.set("head", -.5*side, head_y + b.bite * 13, b.nod*.22 - .27*side,
                  1 + .1 * b.bite, 1 + .07 * b.bite)
            f.set("lid", visible=b.blink)
            if jaw:
                f.set("jaw", dy=29 * b.gape - 8 * b.low - (0 if a in _OPEN else 8))
        if not a.cat:
            f.set("crest", dy=.2*b.flick, angle=toward*.32*b.flick)
        tail_scale = 1.28 if back and a in (_HOUND, _FIRE) else 1
        f.set("tail", (200 if back else 262) - tx, (270 if back else 244) - ty - 29 * b.low,
              (-43 if back else 18) + b.wag * (1.15 if back else .5), tail_scale, tail_scale)
        for name, front, near, root, bottom in legs:
            facing = front != back
            sign = 1 if near else -1
            side_x = 55 if facing else 80
            stride, lift, toe = _paw_path(b, front, near)
            depth = -toward * stride
            if not facing:
                lift *= .57
                depth *= .73
            scale = (.96 if facing else .79) + .001 * depth
            anchor = f.point("body", (200 + sign * (side_x if facing else 62), root[1]))
            floor = (360 if b.step else 378) if facing else 337
            sole = min(378, floor + .178 * depth)
            px = 200 + sign * (side_x + 3 + .09 * depth - .19 * lift)
            target = px, sole - bottom * scale + .77 * lift
            _place_leg(f, name, anchor, target, front, scale, -sign * toe * .23,
                       sign * (abs(lift) + 12), False)
        if b.strike or f.action == "cast":
            f.markers["impact"] = f.point("head", (200, 105 if back else a.eye[1]+69))

    return pose


def facings(species):
    return 4


def build(r):
    view = _side if r.view == "side" else _axial
    a = _COATS[r.key]
    animate = view(r, ImageOps.mirror(r.image), a)
    # Sample the actual muzzle or claw once. The contact doesn't move back
    # with the animal, even when a clip is scrubbed out of order.
    contacts = {}
    for action in ("attack", "cast"):
        count = timing(r.species)[action][0]
        event = Frame(r, action, count//2, count)
        animate(event)
        contacts[action] = event.markers["impact"]

    def pose(f):
        animate(f)
        if f.action not in contacts or f.phase < .5:
            return
        x, y = f.markers["impact"] = contacts[f.action]
        if f.action == "attack" and not a.cat and r.view == "side" and .5 < f.phase < .68:
            hold = smooth((.68-f.phase)/.13)
            f.offset("head", angle=9*hold)
            u, v = f.point("head", a.jaw[0])
            m = f.matrix("head")
            f.place("head", (*m[:4], m[4]+hold*(x-u), m[5]+hold*(y-v)))

    r.action("cast", pose)
    r.action("guard", pose)
    return pose
