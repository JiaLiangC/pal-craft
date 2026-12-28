"""Original ink plates for each of the native six-facing bovine sockets."""
from PIL import Image, ImageChops, ImageDraw
from coat_art import Canvas, master, INK, EDGE, IVORY, JADE, GOLD
from vanilla_skin import braid, moon

# Match appearance.Beefalo: keep the painted charge at its authored size,
# then align the base skin using the visible body, not the attachment slots.
CHARGE_RATIO = 611 / 455
BASE_RATIO = CHARGE_RATIO * 399 / 573

# Two open-mouth variants still use their own animated jaw and nose.
def mouth(c, index):
    shape = [(23,30),(39,25),(67,29),(84,39),(91,48),(81,63),(68,73),(74,91),
             (58,85),(53,78),(49,91),(35,79),(18,61),(13,47)]
    c.vignette(shape,"#735644","#402a22",INK,2.3)
    c.line([(16,45),(23,40),(45,39),(66,43),(80,49)],INK,2.2)
    for i in range(5):
        x=30+i*8
        c.line([(x,47),(x+2,51),(x+7,55+i*2)],"#89654c",.9)
    c.oval((19,34,76,61),"#281b18",INK,1.5)
    c.oval((26,50,73,61),"#a35549",EDGE,1.5)
    nose(c,(24 if index == 8 else 13,6,88,34))


def nose(c,b):
    x,y,r,d=b
    def v(i,j): return x+(r-x)*i, y+(d-y)*j
    c.poly([v(.03,.79),v(.19,.08),v(.52,.27),v(.82,.06),v(.98,.77),v(.64,.99),
            v(.28,.96)],"#967456",INK,1.8)
    for l in (.16,.57):
        c.poly([v(l,.67),v(l+.07,.31),v(l+.29,.49),v(l+.28,.81)],"#1b130f",INK,.7)


def eye(c,index):
    if index in (2,4):
        c.arc((10,-34,93,75),9,169,"#1f1614",8)
        c.arc((17,-17,84,89),37,131,"#efce93",2)
        return
    c.oval((14,18,85,80),"#e7c097","#704735",3)
    c.oval((22,24,79,74),"#fffaf0",None)
    if index>2: c.line([(7,8),(61,32),(87,31)],INK,7)


class BaseCoat:
    """Register the shared coat to the existing six-way animation sockets."""

    def __init__(self, sheet):
        self.parts = []
        with Image.open(sheet) as atlas:
            if atlas.mode != "RGBA" or atlas.size != (1536,1536):
                raise ValueError("Expected nine registered base coat plates")
            for i in range(9):
                x, y = i%3*512, i//3*512
                piece = atlas.crop((x,y,x+512,y+512))
                box = piece.getchannel("A").getbbox()
                if not box:
                    raise ValueError(f"Missing coat piece {i}")
                self.parts.append(piece.crop(box))

    def __call__(self, key, index, size):
        c = Canvas(size)
        def plate(number, bounds, region=(0,0,100,100)):
            c.inlay(self.parts[number], region, bounds)

        def trim(contour):
            mask = Image.new("L", c.image.size)
            ImageDraw.Draw(mask).polygon(c.path(contour),fill=255)
            c.image.putalpha(ImageChops.multiply(c.image.getchannel("A"),mask))

        def crest(points):
            # The cropped top is a junction with the shoulder, not a flat edge.
            c.line(points, INK, .82)

        # The normal three-quarter head is shared by front and side idle.
        # Keep a single blank face under the two animated eye symbols.
        if key == "beefalo_headbase":
            if index == 3:
                plate(3, (5,2,97,98), (8,25,100,96))
                top = [(20,10),(27,8),(25,12),(40,6),(38,8),(52,7),(58,8),
                       (57,7),(65,9),(63,6),(71,10)]
                trim(top+[(84,16),(82,12),(93,24),
                      (98,54),(90,78),(84,88),(64,96),(33,97),(21,86),
                      (12,79),(8,67),(12,69),(6,52),(11,21)])
                crest(top)
            elif index == 1:
                plate(0, (7,3,96,96), (25,14,98,96))
                trim([(37,5),(56,6),(64,11),(73,13),(78,18),(85,25),(92,36),
                      (94,73),(81,85),(74,92),(36,92),(21,82),(13,69),
                      (7,42),(15,25),(13,21),(26,14),(25,11)])
            else:
                plate(0, (6,2,97,98), (19,19,100,96))
                # The same hood peeks out on reverse walks. An untrimmed edge
                # would expose the straight crop where the shoulder used to be.
                top = [(24,11),(32,7),(30,11),(40,8),(39,11),(47,8),
                       (54,11),(51,7),(65,9),(63,7),(72,11)]
                trim(top+[(81,13),
                      (79,17),(91,17),(88,21),(95,30),(98,59),(88,77),(89,72),
                      (84,86),(66,96),(33,97),(20,91),(13,84),(16,84),
                      (8,74),(10,64),(7,53),(10,39),(7,34),(13,30),
                      (9,23),(14,16),(18,17),(16,14)])
                crest(top)
                if index == 0:
                    # The empty undercoat is visible from behind during attack.
                    for x in (40,48,57,66):
                        c.line([(x,44),(x+4,50),(x+6,59),(x+12,51)],"#47302a",.8)
        elif key == "beefalo_facebase":
            if index == 2:
                plate(4, (12,13,94,81))
            else:
                plate(1, (12,12,91,87))
        elif key == "beefalo_eye" and index in (0,1):
            cx = 70 if index == 0 else 30
            c.oval((cx-26,23,cx+26,74), "#ba8961", "#38221d", 3)
            c.oval((cx-18,28,cx+18,67), "#fff8df", None)
        elif key == "beefalo_mouthmouth" and index in (0,9,11,12):
            if index == 0:
                plate(2, (12,4,83,79))
            elif index == 11:
                c.printed(self.parts[1],(25,23,79,74),
                          [(1,28),(15,26),(23,23),(31,21),(58,30),(52,54),
                           (31,62),(10,61),(0,49)], "#533529",INK,1.2)
                plate(2,(10,14,90,76))
            elif index == 9:
                plate(2,(16,6,81,94))
                c.oval((27,43,71,66),"#291813",INK,2)
                c.oval((35,56,64,64),"#a45a4e",EDGE,1)
                c.poly([(30,47),(42,45),(61,45),(59,51),(38,53)],IVORY,INK,.8)
            else:
                plate(5, (27,11,81,93))
        elif key == "beefalo_nose":
            plate(2, (7,10,93,93), (8,0,93,32))
        elif key == "beefalo_jowls" and index == 0:
            plate(1, (7,3,93,96))
            plate(2, (19,51,81,100), (11,37,91,80))
        elif key == "beefalo_beard" and index == 0:
            # Grazing lowers the separate beard socket below the ground.
            # Only its short taper should project below the lower jaw.
            plate(2, (23,0,80,34), (29,68,82,100))
        elif key == "beefalo_hoof":
            root=[(1,4),(24,1),(48,3),(49,28),(61,31),(68,50),(86,64),
                  (62,78),(32,79),(12,68),(3,34)]
            c.printed(self.parts[6],(42,55,66,82),root,"#624130",INK,2.6)
            shoe=[(7,61),(24,52),(33,64),(42,55),(70,55),(85,64),(97,84),
                  (86,91),(69,88),(63,98),(31,95),(13,89)]
            c.printed(master("beefalo_base"), (17,81,30,99), shoe, "#362525",INK,3)
            c.line([(62,93),(57,76)],INK,3)
        elif key == "beefalo_antler":
            if index == 2:
                plate(8, (28,8,88,94))
            else:
                # Extend just the root under the mane, not the hooked tip.
                root=[(42,79),(55,78),(72,77),(89,76),(96,79),(96,92),
                      (83,95),(63,96),(49,93)]
                c.printed(self.parts[8], (49,75,89,91), root, "#c2a783", INK, 1.7)
                plate(8, (3,17,68,96) if index == 1 else (6,14,71,96))
                if index == 1:
                    trim([(0,0),(99,0),(99,99),(46,99),(39,98),(36,86),(0,77)])
            return c.finish(index == 1)
        elif key in ("beefalo_body","beefalo_body_heat"):
            if index in (0,7,3,4):
                if index in (0,7):
                    # The trailing hoof reaches this outer tuft on atk F09-12.
                    # Print fur inside each tuft's own bounds, not across the
                    # whole torso: otherwise only an empty corner lands here.
                    rear = [(5.3,82),(12.6,82),(9,90),(5,92.4),(5.3,88.4),
                            (2.5,90.2),(3.3,85.2)]
                    chest = [(75,63),(92,58),(96,66),(95,61),(98,78),
                             (96,76),(96,92),(92,88),(89,93),(85,88),
                             (82,92),(78,89),(75,79)]
                    for points, crop, rect, line in (
                        (rear, (18,52,41,81), (2,81,13,93), .95),
                        (chest, (42,30,81,85), (75,57,99,94), 1.3),
                    ):
                        c.poly(points, "#54352b", None)
                        c.inlay(self.parts[6], crop, rect, cut=points)
                        c.line(points+[points[0]], INK, line)
                    c.line([(10,83),(8,87),(6,90)], "#cb9563", .7)
                    c.line([(89,67),(91,78),(94,88)], "#bc8552", 1)
                    c.line([(85,79),(88,87),(89,91)], "#40271e", .65)
                plate(6,(6,1,97,96))
                if index in (0,7):
                    # The cord is visible from behind but covered by the front mane.
                    braid(c.draw,(c.w*.16,c.h*.34,c.w*.84,c.h*.40))
            else:
                plate(7,(6,3,95,98))
                moon(c.draw,(c.w*.178,c.h*.52),min(c.w,c.h)*.082,"#315951",False)
        else:
            # Keep the existing blink, lip and tail variants as independent sockets.
            detail(c, key, index)
        return c.finish()


def cut_badge(c, art, contour, dest):
    # Percentages refer to the trimmed portrait, not the destination socket.
    mask = Image.new("L", art.size)
    outline = [(round(x*art.width/100), round(y*art.height/100)) for x,y in contour]
    ImageDraw.Draw(mask).polygon(outline, fill=255)
    box = mask.getbbox()
    tile = art.crop(box)
    tile.putalpha(ImageChops.multiply(tile.getchannel("A"), mask.crop(box)))
    left, top, right, bottom = c.box(dest)
    c.image.alpha_composite(tile.resize((right-left, bottom-top), Image.Resampling.LANCZOS), (left, top))


def dress(piece, key, index, style, source):
    """Decorate the shared coat from the branch portrait, never replace the face."""
    # The rolled map and lantern may extend beyond the old hide. Keep their
    # margins in local coordinates so changing the silhouette never moves the ox.
    pack = style == "caravan" and key == "beefalo_body" and index in (0,7)
    pad_x, pad_y = (60,45) if pack else (0,0)
    c = Canvas((piece.width+pad_x, piece.height+pad_y))
    n = c.w // c.size[0]
    c.image.alpha_composite(piece.resize((piece.width*n, piece.height*n), Image.Resampling.LANCZOS),
                            (pad_x*n, pad_y*n))
    art = master(source)
    iron = style == "iron"
    if key == "beefalo_headbase":
        side = index == 3
        x = 58 if side else 51
        if iron:
            cut_badge(c, art, [(30,32),(32,28),(35,27),(29,20),(33,12),(43,16),(47,21),
                      (48,28),(52,27),(62,23),(66,25),(68,18),(75,11),(79,19),(78,27),
                      (81,29),(85,36),(81,39),(73,36),(65,36),(63,40),(60,37),(54,36),
                      (48,37),(37,38),(30,39)], (x-33,2,x+27,36))
        else:
            cut_badge(c, art, [(40,26),(48,29),(45,16),(54,20),(58,30),(61,26),
                      (66,30),(68,22),(76,16),(74,25),(71,28),(77,27),(80,34),(77,37),
                      (68,34),(64,34),(62,37),(59,34),(55,34),(48,37),(43,37)], (x-28,4,x+27,35))
    elif key == "beefalo_antler":
        # Dress the same bend on the two opposite-facing horn paintings.
        if index == 1:
            c.image = c.image.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            c.draw = ImageDraw.Draw(c.image)
        if iron:
            c.printed(art,(16,19,35,38),[(32,75),(40,64),(54,57),(69,70),(87,76),
                      (95,86),(81,95),(57,95),(42,87)], "#564e4a", INK, 1.7)
            for x,y in ((36,80),(53,91)):
                arc=[(x,y),(x+4,y-9),(x+10,y-15),(x+19,y-18)]
                c.line(arc,INK,5.2)
                c.line(arc,GOLD,2.5)
            c.oval((53,72,59,78),IVORY,INK,1.4)
        else:
            c.line([(39,81),(45,73),(56,67)], INK, 7)
            c.line([(39,81),(45,73),(56,67)], GOLD, 4.3)
        return c.finish(index == 1), 0, 0
    elif key == "beefalo_body":
        if index in (0, 7):
            if iron:
                braid(c.draw, c.box((16,34,84,40)), iron=True)
            else:
                cut_badge(c,art,[(6,28),(9,22),(15,20),(16,18),(22,18),(25,26),
                          (26,30),(29,33),(27,34),(9,34),(7,32)], (20,1,71,27))
                c.line([(28,24),(19,31),(14,46)], INK, 2.6)
                c.line([(28,24),(19,31),(14,46)], GOLD, 1.1)
                cut_badge(c,art,[(6,36),(11,36),(9,42),(13,46),(13,55),(9,59),
                          (8,57),(4,56),(5,47),(4,47),(7,42)], (6,43,25,70))
                if index == 7:
                    cut_badge(c,art,[(55,72),(59,71),(61,74),(60,79),(63,85),(65,90),
                              (61,92),(58,93),(52,91),(52,88),(55,85),(55,80),(57,79)], (51,39,68,61))
        elif index not in (3,4):
            if iron:
                c.printed(art, (10,44,30,68), [(8,40),(18,32),(37,28),(44,41),(36,63),
                          (22,67),(10,59)], "#594435", INK, 1.2)
            else:
                c.printed(art, (11,38,26,74), [(10,38),(22,28),(38,22),(42,60),(23,70),
                          (11,64)], JADE, INK, 1.2)
                c.line([(11,60),(23,66),(42,56)], GOLD, 1.3)
            moon(c.draw, c.xy(18,51), min(c.w,c.h)*.075, JADE if iron else GOLD, not iron)
    else:
        raise ValueError(f"No {style} patch for {key}")
    return c.finish(), pad_x, pad_y


def detail(c, key, index):
    if key=="beefalo_eye": eye(c,index)
    elif key=="beefalo_mouthmouth" and index in (8,10): mouth(c,index)
    elif key=="beefalo_lip_crease": c.line([(30,13),(47,45),(45,87)],INK,22)
    elif key=="beffalo_lips":
        if index==2: c.poly([(5,28),(21,12),(63,13),(92,33),(90,74),(43,81),(10,60)],"#956a4b",INK,4)
        c.arc((5,4,95,84),185,347,INK,9)
    elif key=="beefalo_jowls":
        c.vignette([(13,38),(36,9),(56,2),(76,14),(94,56),(93,79),(80,93),
                    (61,98),(31,94),(11,77),(5,56)],"#81604a","#4c3528",INK,2)
    elif key=="beefalo_beard":
        c.vignette([(4,3),(50,1),(92,9),(82,37),(88,76),(67,66),(56,91),
                    (48,77),(44,86),(24,63),(8,32)],"#674631","#382720",INK,2)
        c.line([(12,12),(18,31),(33,48)],"#9a7654",1.4)
    elif key=="beefalo_tail":
        c.printed(master("beefalo_base"),(0,55,14,93),[(85,6),(92,24),(81,52),(73,69),(54,83),(25,87),
                  (43,77),(12,68),(7,50),(23,57),(40,59),(63,46)],"#946546",INK,2.1)
        c.line([(16,61),(40,63),(61,56),(83,34)],"#deb672",1.7)
    else:
        raise ValueError(f"Unregistered Beefalo detail: {key}[{index}]")
