"""Original ink plates for each of the native six-facing bovine sockets."""
from math import sin
from coat_art import Canvas, master, mix, INK, EDGE, IVORY, JADE, GOLD
from vanilla_skin import braid, moon, leaf

# Percentages are relative to each transparent-trimmed master. The front plate
# deliberately stops before the cheek; eyelids, muzzle and chin move separately.
FRONTS = {
    "base": dict(fleece=(27,22,88,81), face=(36,43,80,68), fringe=(16,16,85,78),
                 flank=(8,23,32,92), topline=(29,7,65,27), horn=(3,0,22,31),
                 beard=(50,59,76,90), leg=(17,81,30,99), tone="#946546", cream="#e8c797"),
    "caravan": dict(fleece=(34,19,87,76), face=(47,38,76,58), fringe=(33,15,86,74),
                    flank=(7,22,40,92), topline=(42,1,69,22), horn=(19,0,39,34),
                    beard=(55,51,72,76), leg=(29,83,42,99), tone="#b09872", cream="#eed8a4"),
    "iron": dict(fleece=(29,16,85,79), face=(41,39,76,57), fringe=(31,13,87,75),
                 flank=(7,29,29,91), topline=(37,7,65,22), horn=(9,1,31,33),
                 beard=(53,51,73,75), leg=(17,82,31,99), tone="#916146", cream="#ebc4a3"),
}
SHAG = [(6,37),(9,25),(19,12),(38,9),(34,6),(58,10),(74,6),(70,12),
        (83,15),(87,23),(93,31),(96,48),(93,58),(95,68),(90,64),(84,77),(80,76),
        (71,86),(65,84),(59,88),(42,91),(26,87),(22,81),(17,84),(15,76),(9,72),(6,61),(3,64)]
FUR = [(7,32),(8,19),(16,10),(14,8),(27,6),(38,4),(53,4),(52,3),(69,6),
       (79,12),(80,10),(86,19),(92,35),(94,51),(97,69),(93,65),(95,82),
       (88,77),(88,90),(81,84),(77,91),(74,87),(66,94),(64,88),(56,96),
       (53,88),(48,93),(46,86),(38,95),(33,91),(31,95),(28,88),(20,92),(22,85),
       (12,92),(14,85),(6,90),(8,81),(3,83),(6,69),(6,51)]


def leaf_knot(c, tone):
    # The visible knot belongs on the head, not on either independently moving horn.
    c.poly([(27,26),(20,22),(16,15),(16,6),(24,10),(29,17),(29,23)],
           JADE, INK, 1.3)
    c.line([(17,8),(23,15),(27,24)], INK, .95)
    c.line([(20,17),(25,20),(25,13)], "#7f9970", .9)
    c.poly([(27,26),(19,28),(12,25),(7,18),(15,17),(22,20)], GOLD, INK, 1.4)
    c.line([(9,19),(17,22),(25,26)], EDGE, .9)
    for x in (15,19):
        c.line([(x-2,24),(x+1,22),(x,20)], EDGE, .77)
    c.oval((23,22,32,32), INK, None)
    c.oval((24,23,31,30), JADE, None)
    c.arc((25,23,31,31), 175, 299, mix(tone,IVORY,.55), .89)


def forelock(c,p,im,side,style):
    c.printed(im,p["fringe"],SHAG,p["tone"])
    # Only the face socket supplies the eyes and expression.
    c.oval((16,23,84,82),"#694c38",None)
    locks = [(3,55),(6,38),(11,28),(22,18),(32,18),(26,28),(22,42),
             (21,57),(26,70),(34,84),(26,81),(30,90),(17,80),(17,86),
             (8,75),(5,67),(5,72),(2,59)]
    for mirror in (False,True):
        def sweep(points):
            return [(100-x if mirror else x,y) for x,y in points]
        c.vignette(sweep(locks),p["cream"],mix(p["tone"],IVORY,.27),INK,1.45)
        c.poly(sweep([(5,51),(11,34),(20,26),(15,40),(12,57),(17,73),
                      (12,69),(14,75),(8,65)]), mix(p["cream"], IVORY,.7), None)
        for j in range(7):
            x = 5+j*2.1
            y = 75 + (j*7+int(mirror)*3)%10
            line = [(x+10,23),(x+2,38),(x,51),(x+1,62),(x+4,70),(x+10,y)]
            c.poly(sweep(line[2:] + [(x+6,73),(x+2,70)]),
                   mix(p["tone"],IVORY,.52 if j%2 else .12),None)
            c.line(sweep(line),mix(p["tone"],IVORY,.8 if j%2 else .18),1.1)
            c.line(sweep([(x+2,60),(x+4,69),(x+10,y)]),EDGE,.86)
        c.line(sweep([(8,46),(11,34),(20,26)]),IVORY,1.5)
    w,h=c.image.size
    braid(c.draw,(w*.14,h*.215,w*.86,h*.305),ornate=style=="caravan",iron=style=="iron")
    leaf_knot(c,p["tone"])
    if side:
        c.line([(18,27),(11,40),(7,48)],EDGE,1.6)
    if style=="iron":
        for x in (16,84):
            c.line([(x,25),(x-1,32),(x+1,38)],GOLD,1.1)
            c.poly([(x-3,38),(x,34),(x+3,38),(x+2,46),(x-2,44)],JADE,EDGE,.8)


def mantle(c,p,im):
    # The wide front and back share a print. The flank carries the moon;
    # propagate only the colours of the undercoat across this central panel.
    c.vignette(FUR,p["tone"],"#533626")
    for j in range(14):
        x = 10+j*6
        bend = 5*sin(.89*j) - 4
        top, tip = 22 + 8*sin(j*1.9), 81 + 6*sin(j*1.72)
        c.poly([(x,top),(x+6,top+14),(x+8+bend,51),(x+6+bend,66),
                (x+bend,tip),(x+bend,tip-9),(x+bend-3,tip-4),(x-2,61),(x,43)],
               mix(EDGE,p["tone"],.52+.26*sin(2.5*j)),None)
        c.line([(x+2,top+9),(x+4,46),(x+5+bend,58),(x+2+bend,tip-9)],
               mix(p["tone"],p["cream"],.58-.21*sin(j)),1.35)
        c.line([(x+6+bend,61),(x+4+bend,72),(x+bend,tip)],INK,1)
    c.poly([(17,66),(22,79),(32,88),(33,76),(42,92),(49,79),(54,90),
            (61,76),(64,88),(74,75),(76,84),(87,65),(83,80),(72,89),
            (62,87),(57,93),(44,88),(39,92),(29,86),(20,88)],
           mix(INK,p["tone"],.32),None)
    c.inlay(im,p["topline"],(8,0,92,38),[(10,28),(12,12),(39,3),(58,4),(84,11),(91,29),(73,26),
                                          (78,31),(68,27),(62,32),(55,25),(44,28),(28,24),(22,29)])
    c.line(FUR+[FUR[0]],INK,1.5)


def body(c,p,im,i,style):
    if i in (0,7,3,4):
        mantle(c,p,im)
        if i in (0,7):
            w,h=c.image.size
            braid(c.draw,(w*.16,h*.34,w*.84,h*.40),ornate=style=="caravan",iron=style=="iron")
        if style=="caravan":
            c.inlay(im,(44,66,72,95),(17,63,78,96),[(20,67),(74,67),(65,88),(50,95),(27,86)])
        return
    edge=[(9,53),(18,31),(36,14),(47,9),(70,5),(86,9),(95,19),(92,37),(81,57),
          (65,78),(56,89),(48,85),(41,94),(37,89),(28,94),(30,88),(19,91),
          (18,81),(9,85),(12,75),(7,68)]
    if i in (2,6):
        edge=[(6,48),(10,31),(18,27),(32,18),(54,11),(77,7),(90,9),(93,23),(91,69),
              (94,93),(86,88),(82,95),(72,91),(69,94),(59,79),(37,68),(26,59),(13,54)]
    c.printed(im,(7,63,29,89) if style=="base" else p["flank"],edge,p["tone"])
    w,h=c.image.size
    x,y=w*.192,h*.51
    if style == "caravan":
        c.inlay(im,(13,23,33,79),(16,26,58,79),[(29,28),(55,28),(53,71),(40,78),(18,65),(17,42)])
    moon(c.draw,(x,y),min(w,h)*.102,JADE if style!="caravan" else "#f1c470",style!="base")
    if style=="iron":
        for flip in (-1,1):
            leaf(c.draw,x+flip*w*.086,y+h*.074,w*.078,flip)


def antler(c,p,im,index,style):
    # Mirrored UV footprints do not have identical clearance at the tip
    # or the inside bend. Keep both outlines within their shared extent.
    path=[(22,16),(24,32),(32,48),(32,40),(35,52),(46,62),(58,69),
          (54,63),(70,71),(86,80),(94,84),(94,91),(82,95),(64,92),(43,84),
          (28,73),(19,60),(13,43),(17,31)]
    if index==2:
        path=[(37,5),(39,21),(49,38),(54,58),(67,76),(87,83),(84,94),(49,88),
              (27,71),(17,52),(20,24)]
    c.vignette(path,"#fff9e5","#c8af8c",INK,2.5)
    if index!=2:
        c.poly([(21,24),(24,41),(31,58),(45,71),(72,83),(59,82),
                (36,72),(23,57),(18,40)], "#fff5dd",None)
        c.line([(17,44),(23,59),(36,71),(55,81)],"#8b745b",1.3)
        for j in range(4):
            c.line([(39+j*4,75+j*1.6),(44+j*3,70+j*2)],"#79614e",.7)
        if style=="caravan":
            c.line([(34,75),(41,69),(47,64)],GOLD,3.7)
    if style=="iron" and index!=2:
        c.poly([(16,51),(33,41),(41,53),(49,63),(35,73),(24,63)],"#594239",INK,2)
        c.line([(18,53),(32,47),(39,44)],GOLD,1.8)
        c.oval((24,54,31,61),GOLD,INK,1)
        c.oval((34,50,41,57),GOLD,INK,1)


def face(c,index):
    edge=[(3,41),(14,16),(31,8),(47,17),(58,11),(74,7),(87,14),(95,28),
          (95,58),(86,81),(83,73),(69,80),(52,76),(44,84),(27,91),
          (13,84),(6,70)]
    if index==1: edge=[(10,25),(26,11),(44,6),(66,9),(86,16),(94,41),(93,74),(78,81),
                       (67,89),(38,91),(22,83),(11,71),(6,53)]
    c.vignette(edge,"#745742","#52382e",INK,2)
    c.line([(19,22),(29,15),(40,19)],"#af8862",1.2)
    c.line([(7,55),(10,65),(17,71)],"#472e24",1.2)
    if index==0: c.line([(36,12),(49,26),(61,14)],EDGE,.8)


def mouth(c,index,p,im):
    if index<12:
        shape=[(23,30),(39,25),(67,29),(84,39),(91,48),(81,63),(68,73),(74,91),
               (58,85),(53,78),(49,91),(35,79),(18,61),(13,47)]
        if index==0: shape=[(25,29),(45,26),(68,30),(85,41),(75,53),(70,68),(72,77),
                            (65,72),(59,90),(50,76),(47,78),(40,66),(28,58),(18,46)]
        if index==11: shape=[(38,27),(60,31),(78,42),(74,55),(66,70),(75,88),
                             (53,83),(35,63),(23,53),(24,37)]
        c.vignette(shape,"#735644","#402a22",INK,2.3)
        c.line([(16,45),(23,40),(45,39),(66,43),(80,49)],INK,2.2)
        for i in range(4 if not index else 5):
            x=30+i*8
            c.line([(x,47),(x+2,51),(x+7,55+i*2)],"#89654c",.9)
        if index in (8,9,10):
            c.oval((19,34,76,61),"#281b18",INK,1.5)
            c.oval((26,50,73,61),"#a35549",EDGE,1.5)
            if index==9: c.poly([(25,38),(63,38),(76,44),(61,48),(46,45),(33,48)],IVORY,INK,1.6)
        nose(c,(24 if index in (8,9) else 13,6,88,34))
    else:
        # The lowered running head has a wider, shorter muzzle socket.
        c.vignette([(19,35),(34,26),(69,26),(81,46),(71,61),(74,72),(63,68),
                    (56,92),(49,81),(43,85),(36,72),(30,72),(23,57)],
                   "#805b42","#372522",INK,2.4)
        c.line([(27,41),(46,46),(68,43),(77,49)], INK, 2.6)
        for x in (31,38,43,49,55):
            c.line([(x,51),(x+3,59),(x+7,65)],"#b38d6c",1.1)
        nose(c,(29,15,72,42))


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


def paint_plate(style,name,key,index,size):
    c=Canvas(size)
    im=master(name)
    p=FRONTS[style]
    if key in ("beefalo_body","beefalo_body_heat"):
        body(c,p,im,index,style)
    elif key=="beefalo_headbase":
        forelock(c,p,im,index==1,style)
    elif key=="beefalo_antler":
        antler(c,p,im,index,style)
        return c.finish(index==1)
    elif key=="beefalo_facebase": face(c,index)
    elif key=="beefalo_eye": eye(c,index)
    elif key=="beefalo_mouthmouth": mouth(c,index,p,im)
    elif key=="beefalo_nose": nose(c,(1,1,99,99))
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
    elif key=="beefalo_hoof":
        c.printed(im,p["leg"],[(22,8),(44,7),(54,29),(63,43),(76,51),(91,85),(75,87),
                  (61,78),(63,89),(26,87),(20,53)],"#3b2822",INK,3)
        c.line([(44,53),(48,73),(49,85)],"#bd946a",2)
    elif key=="beefalo_tail":
        c.printed(im,(0,55,14,93),[(85,6),(92,24),(81,52),(73,69),(54,83),(25,87),
                  (43,77),(12,68),(7,50),(23,57),(40,59),(63,46)],p["tone"],INK,2.1)
        c.line([(16,61),(40,63),(61,56),(83,34)],"#deb672",1.7)
    return c.finish()
