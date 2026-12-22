"""Whole new colour plates for the large native rigs, in local 0..100 coordinates.

Only the project's painted portraits supply ink and texture. Positional socket
names determine articulation; each material has its own outline and shading.
"""

from math import cos, pi, sin

from coat_art import EDGE, GOLD, INK, IVORY, JADE, mix


def _tufts(c, color, light, strands, width=6):
    """Taper a dark undercut and an offset hairline along each sweep."""
    for x,y,a,b in strands:
        c.poly([(x-width,y),(x+.25*width,y-3),(a,b),(x-2,y+5)],color,None)
        c.line([(x-2,y),(x*.58+a*.42-1,y*.6+b*.4),(a,b)],light,1.15)


def _stud(c, x, y, r=4):
    c.oval((x-r,y-r,x+r,y+r),GOLD,INK,1.6)
    c.oval((x-.49*r,y-.6*r,x+.18*r,y+.07*r),IVORY,None)


def _stone(p,c,region,shape,tilt=0):
    c.printed(p.im,region,shape,p.mid,INK,2.5)
    c.poly([(9,45),(17,66),(46,83),(72,78),(88,63),(81,81),(47,91),
            (15,74)],mix(p.dark,INK,.23),None)
    c.line([(18,29),(34,17),(65,14),(75,22)],mix(p.light,IVORY,.34),1.8)
    x=43+tilt
    edge=GOLD if "miner" in p.source else mix(INK,p.dark,.28)
    c.line([(x+6,14),(x,26),(x+8,33),(x+4,46)],edge,1.6)
    c.line([(x+1,26),(x-11,28)],edge,1.1)
    for i in range(4):
        c.line([(16+i*4,52+i*3),(20+i*4,46+i*3)],INK,.85)


def _lobster(p,c,k,soft,sprig):
    dark,mid,light=p.dark,p.mid,p.light
    shell=[(3,39),(12,18),(31,7),(72,4),(90,23),(98,51),(87,79),(60,96),
           (31,93),(10,76)]
    armored="guard" in p.source
    crystal="enlightened" in p.source
    if k=="eye":
        if p.shut:
            c.arc((7,6,94,77),8,168,INK,9)
            c.arc((22,10,80,85),25,145,light,3)
        else:
            c.oval((4,10,94,92),dark,INK,5)
            c.oval((17,16,90,77),"#251c22",INK,4)
            c.oval((28,23,55,42),"#e8e2cf",None)
            c.oval((59,46,69,54),light,None)
            c.arc((19,14,83,74),25,115,mix(mid,GOLD,.42),3)
    elif k=="skull":
        # Two nested plates share this socket. The front half must leave the
        # separate stalked eyes uncovered.
        if p.index>=2:
            contour=[(6,30),(12,12),(46,4),(82,12),(95,29),(69,20),(56,28),
                     (43,24),(25,21)]
            c.printed(p.im,(44,29,88,42),contour,mid,INK,2.6)
            c.line([(10,22),(35,13),(73,14),(93,23)],JADE,3.1)
            c.line([(16,25),(41,16),(71,17),(86,23)],GOLD,1.9)
            sprig(c,39,18,.88,p.advanced)
            c.poly([(31,64),(51,57),(68,64),(80,85),(56,93),(33,87)],mid,INK,2)
            c.line([(36,73),(52,78),(69,72)],dark,2)
        else:
            c.vignette(soft(shell,1),light,mid,INK,3)
            c.poly([(12,31),(26,17),(62,10),(41,36),(28,50)],light,None)
            c.line([(6,55),(17,74),(36,85),(68,83),(91,61)],dark,4)
            for i in range(4):
                c.line([(22+i*4,73+i),(18+i*4,63+i)],EDGE,1.4)
    elif k=="tentacles1_art":
        sway=(p.index%5-2)*3
        contour=[(8,4),(47,6),(76,22),(88,46),(79+sway,67),(47+sway,95),
                 (54+sway,71),(45,47),(18,34)]
        c.vignette(soft(contour,1),light,mix(mid,IVORY,.34),INK,4)
        c.line([(22,10),(48,20),(63,39),(69,59)],IVORY,2.4)
        for j in range(3):
            c.line([(41+j*5,34+j*6),(52+j*4,30+j*6)],dark,2)
    elif k in ("claw_big_art","claw_small_art"):
        if k=="claw_big_art" and p.index==0:
            shape=[(9,23),(27,7),(67,4),(91,17),(95,37),(78,49),(86,56),
                   (67,54),(71,69),(53,62),(63,81),(76,94),(49,89),
                   (23,73),(9,53),(3,34)]
            c.printed(p.im,(5,55,50,92),shape,mid,INK,2.7)
            c.line([(10,34),(27,19),(71,13),(86,22)],light,2)
            c.line([(17,52),(29,69),(53,82)],dark,3)
            if armored or crystal:
                c.inlay(p.im,(10,55,44,82),(12,20,79,56),cut=shell)
        else:
            shape=[(28,5),(71,9),(89,24),(86,43),(64,67),(32,89),(8,97),
                   (31,71),(38,54),(19,58),(28,40),(13,27)]
            c.vignette(shape,mix(light,IVORY,.28),mid,INK,3.5)
            c.poly([(29,12),(64,13),(74,26),(53,53),(54,30)],light,None)
            c.line([(16,26),(53,21),(80,33)],dark,2)
    elif k=="shldr_upper":
        area=(1,19,48,49) if p.source=="rocky_base" else (2,20,48,52)
        c.printed(p.im,area,shell,mid,INK,2.4)
        c.line([(6,59),(19,72),(54,82),(92,62)],INK,2.3)
        c.line([(14,63),(22,70),(51,76)],light,2)
    elif k=="chest":
        _stone(p,c,(22,9,61,41),shell,13)
        if p.back:
            c.inlay(p.im,(10,18,43,51),(29,25,73,61),cut=shell)
    elif k=="hips_art":
        c.vignette(soft(shell),mid,dark,INK,2.7)
        for y in (19,38,56,72):
            rim=[(10,y-6),(34,y+2),(70,y),(91,y-7),(83,y+8),(46,y+15),(19,y+10)]
            c.poly(rim,mix(mid,light,.13),INK,2.3)
            c.line([(15,y-2),(32,y+4),(64,y+4)],light,1.5)
            if p.advanced: _stud(c,69,y+5,2.1)
    elif k in ("arm_mid","shldr_under","hump_art","lat","hide_rock"):
        _stone(p,c,(24,5,64,37) if k=="hump_art" else (15,50,42,75),shell,-9)
    elif k=="leg_art":
        shape=[(7,9),(65,5),(92,22),(72,61),(30,96),(15,89),(23,67),(6,33)]
        c.vignette(shape,mid,mix(INK,dark,.63),INK,4)
        c.line([(9,37),(34,42),(78,37)],INK,3)
        c.line([(22,21),(33,30),(31,68)],light,3)
    elif k=="death_puff":
        for j in range(4):
            x,y=13+21*j,75-15*((j+p.index)%4)
            c.poly([(x-8,y),(x+3,y-12),(x+12,y-3),(x+3,y+5)],mid,INK,1.9)


def _brass(c,shape,top,base,w=2.4):
    c.vignette(shape,top,base,INK,w)
    c.line([(x+1,y+2.2) for x,y in shape[1:4]],mix(top,IVORY,.39),1.4)


def _engine(p,c,k,soft,sprig):
    dark,mid,light=p.dark,p.mid,p.light
    advanced=p.advanced or "shiny" in p.source
    shadow="shadow" in p.source
    if k=="eye":
        c.oval((3,6,98,94),GOLD if advanced else dark,INK,6)
        if p.shut or p.index==4:
            c.arc((15,9,85,77),0,175,INK,9)
        else:
            c.oval((13,13,87,84),"#f4d581",INK,5)
            c.oval((28,17,80,73),"#fff1b8",None)
            c.oval((48,19,67,31),"#fff7de",None)
            c.arc((17,15,78,81),83,175,"#9a6c45",3)
    elif k=="horn":
        shaft=[(8,3),(74,3),(83,11),(78,30),(87,47),(95,77),
               (88,96),(22,96),(10,85),(21,66),(19,46),(4,14)]
        area=(63,0,89,61) if not shadow else (63,2,91,49)
        c.printed(p.im,area,soft(shaft,1),mid,INK,3)
        c.line([(30,8),(32,37),(39,71),(40,92)],mix(light,IVORY,.4),1.7)
        for y in (13,56):
            c.poly([(15,y),(79,y-1),(83,y+9),(17,y+11)],mix(mid,GOLD,.55) if advanced else mid,INK,2.5)
            _stud(c,26,y+5,3.5)
            _stud(c,69,y+4,3.6)
        if shadow: sprig(c,55,51,1.45,True)
    elif k in ("pipe1","pipe2"):
        shape=[(11,5),(73,3),(78,47),(95,57),(96,86),(73,94),(25,83),(9,64)]
        _brass(c,soft(shape,1),light,mid,3.4)
        _stud(c,34,25,5)
        c.line([(24,14),(28,45),(40,59)],mix(light,IVORY,.23),3)
        c.line([(13,64),(40,72),(86,74)],dark,2)
    elif k=="head":
        contour=soft([(2,77),(2,29),(11,3),(38,2),(62,6),(88,1),(98,6),(99,53),(91,83),
                      (71,93),(53,82),(20,97),(6,93)],1)
        if p.index==0:
            contour=soft([(1,77),(1,27),(7,7),(16,3),(44,4),(68,6),(83,17),(98,53),(91,83),
                          (71,93),(53,82),(20,97),(6,93)],1)
        _brass(c,contour,mix(mid,light,.57),dark)
        c.inlay(p.im,(9,58,27,78),(1,7,99,91),cut=contour)
        c.line([(18,24),(31,14),(61,12),(75,18)],light,2)
        c.line([(16,25),(29,16),(61,14),(72,21)],INK,1.3)
        c.line([(43,6),(38,29),(39,58),(45,75)],EDGE,1.6)
        for x,y in ((25,26),(40,32),(45,63),(79,49)): _stud(c,x,y,2)
        if p.index==0:
            c.poly([(31,60),(46,47),(65,44),(87,47),(80,82),(47,89),(32,75)],"#281c1a",INK,2)
            for j in range(7):
                x=43+j*6
                c.line([(x+6,49+(2-j)*.8),(x,72)],"#825947",2.6)
                c.line([(x+7,51),(x+4,65)],"#c79f6d",.9)
            sprig(c,35,22,1.14,advanced)
        elif p.index==1:
            c.line([(6,12),(19,18),(32,19)],JADE,4.5)
            c.line([(70,20),(86,18),(95,10)],JADE,4.5)
            sprig(c,21,19,.83,advanced)
        else:
            c.inlay(p.im,(3,50,28,77),(25,22,72,62),cut=contour)
    elif k=="ear":
        contour=[(7,11),(78,3),(87,20),(86,74),(98,91),(95,99),(6,99),(5,77)]
        _brass(c,contour,mix(light,GOLD,.17),"#593d36",4)
        c.oval((11,4,84,24),GOLD if advanced else mid,INK,3.8)
        c.oval((22,8,73,19),INK,None)
        for j in range(3):
            c.line([(27+15*j,32),(32+13*j,68)],INK,2.2)
        c.line([(22,70),(43,77),(79,72)],GOLD,3.4)
        c.line([(9,83),(44,87),(92,84)],INK,3.2)
    elif k=="innerds":
        contour=soft([(18,7),(64,4),(89,23),(97,54),(78,86),(44,96),(12,78),(3,35)],1)
        c.vignette(contour,dark,"#382a29",INK,2)
        for x in range(16,80,9):
            c.line([(x,20),(x+2,48),(x-4,78)],"#a37d5c",1.5)
    elif k=="jaw" and p.index==1:
        c.vignette([(5,9),(86,2),(96,36),(32,97),(25,60)],IVORY,"#a98756",INK,4)
    elif k=="jaw":
        shape=[(4,49),(15,17),(21,27),(39,46),(67,48),(87,39),(93,20),(99,39),
               (96,77),(73,89),(34,98),(8,87)]
        c.printed(p.im,(37,58,100,93),soft(shape,1),mid,INK,2.2)
        c.line([(11,71),(31,80),(75,77),(95,66)],dark,2.4)
        c.line([(15,42),(30,55),(68,59),(90,45)],light,1.2)
        for x in (17,78):
            _stud(c,x,67,2.7)
        for x in (25,27,30,33): c.line([(x,71),(x+5,83)],dark,1)
    elif k=="shoulder":
        c.printed(p.im,(1,49,34,83),soft([(7,22),(23,7),(63,5),(84,21),(96,76),
                  (58,90),(11,83),(4,58)]),mid,INK,3.1)
        c.line([(9,66),(38,74),(91,67)],INK,2.2)
        _stud(c,20,62)
    elif k=="leg":
        _brass(c,[(13,4),(76,6),(88,24),(74,74),(85,91),(20,96),(6,77)],light,dark,3.9)
        for x in (25,39,53,67): c.line([(x,28),(x+1,81)],INK,2)
    elif k=="foot":
        shape=[(14,5),(80,6),(95,64),(98,88),(67,95),(13,91),(4,77)]
        c.printed(p.im,(0,79,28,99),soft(shape,1),mid,INK,4)
        c.line([(5,73),(46,81),(88,75)],INK,3.1)
        c.line([(13,84),(61,88),(88,81)],GOLD if advanced else light,2)
    elif k=="hinge":
        c.oval((3,3,97,97),dark,INK,4)
        c.oval((9,8,86,89),mid,INK,3)
        _stud(c,46,48,23)

def _spider(p,c,k,soft,iris):
    dark,mid,light=p.dark,p.mid,p.light
    plated=p.advanced or "shiny" in p.source
    if k in ("face","happy_face"):
        mask=[(2,29),(8,14),(25,6),(52,2),(72,5),(93,18),(99,48),(89,68),(86,92),
              (71,84),(56,93),(42,92),(28,85),(13,91),(13,68),(4,60)]
        # A single printed mask supplies the eyes, tongue and chelicerae.
        c.printed(p.im,(25,8,75,84),mask,dark,INK,1.6)
        if p.shut or p.index in (4,7):
            for x in (33,66):
                c.oval((x-13,27,x+13,52),mid,INK,1.8)
                c.arc((x-12,26,x+12,45),2,174,INK,4)
                c.line([(x-8,47),(x+4,50)],dark,2)
        elif p.index in (1,2,3):
            c.poly([(25,69),(36,61),(47,72),(57,64),(70,62),(79,79),(60,92),
                    (34,89)],"#471e26",INK,2.1)
            c.poly([(35,86),(51,78),(67,86),(60,89)],"#9b5251",None)
            for x in (29,57):
                c.poly([(x,59),(x+15,59),(x+6,81)],IVORY,INK,1.9)
    elif k=="body":
        edge=[(1,60),(6,32),(10,37),(11,18),(18,25),(24,10),(32,20),(42,3),
              (48,11),(54,2),(61,15),(72,4),(81,26),(88,19),(89,40),
              (95,30),(99,63),(93,58),(91,81),(85,77),(72,93),(66,90),
              (51,97),(25,86),(16,88),(8,64)]
        c.vignette(edge,mid,dark,INK,2.3)
        c.inlay(p.im,(23,60,75,92),(5,65,96,97),cut=edge)
        for side in (-1,1):
            for j in range(4):
                u=.2+j*.31
                x=50+side*(15+29*u)
                y=4+47*u*u
                c.poly([(x,y),(x+side*6,y+22),(x-side*11,y+31)],light,INK,1.3)
        c.inlay(p.im,(29,0,69,14),(15,6,85,23),cut=[(15,17),(27,7),(69,6),(86,18),(62,24),(24,23)])
        if plated:
            c.inlay(p.im,(33,78,64,98),(19,68,80,96),cut=[(19,71),(80,70),(65,92),(52,96),(31,90)])
    elif k=="leg":
        if p.index%2:
            edge=[(1,49),(6,22),(17,13),(23,4),(25,13),(39,10),(57,21),(54,11),
                  (76,39),(99,82),(78,64),(60,60),(44,67),(27,81),(31,93),
                  (12,82),(4,70)]
            c.vignette(edge,light,mid,INK,4.5)
            c.poly([(54,19),(75,38),(99,81),(75,58),(61,60)],dark,INK,2.5)
            c.line([(9,47),(24,30),(47,31),(66,45)],light,3.3)
        else:
            edge=[(0,18),(26,5),(45,13),(55,3),(80,13),(99,24),
                  (99,89),(65,84),(48,69),(41,89),(30,75),(2,79)]
            c.vignette(soft(edge,1),light,mid,INK,5.8)
            c.line([(13,21),(25,17),(42,22),(71,44)],dark,3.8)
        c.line([(20,13),(15,38),(17,62),(27,77)],INK,5)
        if plated: c.line([(22,11),(19,42),(24,71)],GOLD,3.7)
        for j in range(6):
            x=24+j*4
            c.line([(x,61-j*3),(x+9,34-j*2)],dark,2.2)
    elif k in ("eye","eye_small"):
        iris(c,p.shut,hollow=True)
    elif k=="mouth":
        c.oval((5,9,92,93),"#581e27",INK,4)
        for x in (12,56):
            c.poly([(x,28),(x+28,14),(x+17,88)],IVORY,INK,4)
    elif k=="fur":
        c.poly([(6,95),(7,13),(46,44),(57,5),(91,75),(69,89)],mid,INK,4)


def _evergreen(p,c,k,soft,sprig):
    i=p.index
    light,mid,dark=p.light,p.mid,p.dark
    if k=="eye":
        if p.shut:
            c.arc((9,17,93,80),10,170,INK,7)
        else:
            c.poly([(2,9),(81,21),(98,88),(32,84),(6,54)],INK,None)
            c.poly([(9,22),(72,32),(88,76),(33,65)],IVORY,None)
    elif k=="mouth":
        c.poly([(4,13),(26,44),(46,33),(70,47),(97,18),(77,79),(54,90),
                (21,71)],"#352522",INK,3)
        c.line([(7,15),(27,42),(51,34),(72,46),(90,27)],"#9a7951",4)
        for x,y in ((23,41),(61,44)):
            c.poly([(x,y),(x+12,y-2),(x+7,y+17)],"#bbac82",INK,2)
    elif k=="trunk":
        roots=[(10,4),(79,5),(85,49),(96,91),(63,77),(50,92),(38,81),
               (12,92),(20,67),(4,73),(12,47)]
        c.printed(p.im,(29,75,56,100),roots,dark,INK,2.6)
        for x in (19,34,63):
            c.line([(x+4,16),(x,52),(x-8,78)],EDGE,2)
    elif i in (15,19):
        crown=[(2,76),(23,53),(14,56),(35,36),(27,39),(46,17),(53,2),(62,23),
               (72,36),(66,35),(83,51),(74,50),(97,64),(69,57),(56,56),
               (37,68),(27,81),(28,72),(9,87)]
        c.printed(p.im,(20,0,83,44),crown,mid,INK,1.7)
        c.line([(8,64),(35,54),(60,51),(88,54)],GOLD if p.advanced else JADE,3.2)
        c.line([(9,65),(35,55),(60,52),(88,55)],GOLD,1.1)
        sprig(c,47,55,1.25,p.advanced)
    elif i>=16:
        # The torso consists of overlapping boughs. Keep the negative spaces
        # between the main needles instead of printing a tree on every lock.
        fringe=[(2,72),(16,40),(35,12),(49,7),(66,13),(84,47),(97,79),
                (77,61),(82,85),(60,68),(49,96),(42,73),(22,88),(29,64)]
        idx=min(2,(i-16)%4)
        area=(15,51+8*idx,82,70+9*idx)
        c.printed(p.im,area,fringe,mid,INK,1.2)
    else:
        blade=[(8,11),(36,2),(71,8),(82,33),(95,75),(81,62),(86,94),
               (65,85),(52,100),(37,93),(24,99),(12,75),(8,47),(4,56)]
        areas=[(26,51,41,81),(48,65,67,93),(46,54,61,80),(35,69,56,93)]
        c.printed(p.im,areas[i%4],blade,mid,INK,1.6)
        _tufts(c,dark,light,[(23,16,48,66),(60,34,85,85)],5)
        if i==14: c.inlay(p.im,(17,57,36,76),(18,23,69,66),cut=blade)

def _horn(c,charged,night):
    # A tapering helix. Lay short ridges perpendicular to its spine.
    def sweep(t,s):
        twist=(t*4.4-.24)*pi
        x=48+18*sin(twist)+6*t
        return x+s*(6+19*t),3+94*t+s*cos(twist)*2.5
    left=[sweep(i/40,-1) for i in range(41)]
    right=[sweep(i/40,1) for i in range(41)]
    c.vignette(left+right[::-1],"#f1deb4","#86704f",INK,3)
    c.line([sweep(i/40,-.50) for i in range(1,40)],"#fff1bf",3)
    c.line([sweep(i/40,.61) for i in range(2,40)],"#69452e",4)
    for i in range(1,19):
        t=i/20
        c.line([sweep(t,-.93),sweep(t+.013,-.21),sweep(t+.005,.55),sweep(t,.89)],
               "#624326",1.45)
    if charged:
        flash="#f7e4b0" if night else "#ffd181"
        for x in (6,87):
            c.line([(x,13),(x+6,28),(x-3,32),(x+5,45),(x-3,55),
                    (x+4,64),(x-1,70)],flash,1.9)


def _goat(p,c,k,soft,iris,sprig):
    i=p.index
    carrier="carrier" in p.source
    base=p.source=="lightninggoat_base"
    violet=("#434469" if base else "#473a5c") if "shiny" not in p.source else "#39302f"
    light,mid,dark=p.light,p.mid,p.dark
    if k=="horn":
        _horn(c,not base and not carrier,"shiny" in p.source)
    elif k=="eye":
        iris(c,p.shut,hollow=True)
    elif k=="headbase":
        shape=[(4,19),(15,10),(45,6),(61,14),(67,27),(72,48),(95,71),
               (97,88),(82,94),(58,77),(44,73),(34,80),(31,60),
               (18,72),(13,56),(5,59)]
        if i in (2,5):
            c.printed(p.im,(14,60,46,83),soft(shape,1),violet,INK,2.2)
        else:
            c.vignette(soft(shape,1),"#ffeed5","#cfbaa6",INK,2.9)
            crest=[(5,30),(12,15),(49,10),(63,18),(72,51),(94,75),
                   (76,71),(57,55),(50,42),(35,55),(16,47),(9,57)]
            c.poly(crest,violet,INK,2.2)
            _tufts(c,INK,mix(light,IVORY,.18),[(26,17,56,40),(59,30,80,63)],6)
        c.line([(3,21),(26,17),(42,17),(63,22)],INK,8)
        c.line([(3,21),(26,17),(42,17),(63,22)],JADE,5)
        c.line([(12,21),(17,17),(22,21),(29,17),(36,21),(43,18),(51,21)],GOLD,1.7)
        sprig(c,28,20,1.24,not base)
    elif k=="ear":
        plume=[(24,7),(62,4),(97,27),(82,71),(54,93),(49,64),(14,97),
               (19,69),(3,74),(11,31)]
        c.vignette(plume,mix(violet,light,.48),violet,INK,4)
        _tufts(c,INK,light,[(44,12,19,79),(66,15,56,72),(75,18,74,53)],11)
    elif k=="chin":
        shape=[(35,9),(65,5),(83,24),(72,37),(92,48),(75,47),(75,64),
               (48,94),(51,65),(35,82),(40,60),(17,41),(16,16)]
        c.vignette(shape,"#d3b89a",violet,INK,2.5)
        _tufts(c,INK,light,[(39,21,69,54),(49,26,58,76),(67,14,76,46)],10)
    elif k in ("lips","nose"):
        muzzle=[(3,14),(59,5),(90,23),(96,74),(78,94),(24,87),(11,66)]
        c.vignette(soft(muzzle,1),"#f6e7d3","#bda996",INK,4)
        if k=="nose":
            c.poly([(43,22),(66,27),(87,46),(62,40)],INK,None)
        else:
            c.line([(14,31),(32,40),(71,41),(88,36)],INK,4)
    elif k=="mouth_expressions":
        c.oval((23,5,89,65),"#562932",INK,3)
        c.arc((25,27,87,59),14,174,"#d18e76",5)
    elif k=="neck":
        scarf=[(8,5),(59,4),(86,22),(87,61),(99,98),(48,92),(22,86),
               (25,69),(4,81),(12,45)]
        c.vignette(scarf,violet if not base else "#867e8b","#efe1cb",INK,3.7)
        _tufts(c,dark,IVORY,[(31,10,24,47),(47,17,64,56),(31,51,17,77)],9)
    elif k=="body":
        rear=i in (1,4,6,8,10,12)
        shape=[(4,27),(18,9),(51,5),(65,12),(72,4),(89,26),(95,46),
               (88,45),(97,70),(85,62),(80,88),(63,79),(54,95),(40,86),
               (35,96),(17,77),(9,82),(11,58),(4,61)]
        if base:
            region=(1,61,40,90) if rear else (27,58,62,91)
        elif carrier:
            region=(1,39,54,84) if rear else (32,57,68,90)
        else:
            region=(0,56,36,89) if rear else (24,53,67,86)
        c.printed(p.im,region,shape,violet if rear else IVORY,INK,2.1)
        if carrier and rear:
            c.line([(9,22),(42,26),(71,23),(91,16)],EDGE,5.6)
            _stud(c,32,23,5)
        _tufts(c,dark,light,[(14,47,13,65),(74,48,90,74),(48,74,52,89)],3.5)
    elif k=="hoof":
        foot=[(7,6),(68,4),(82,19),(68,59),(74,76),(97,96),(21,96),
              (21,83),(38,71),(26,40)]
        c.vignette(soft(foot,1),dark,"#483b31",INK,4)
        c.poly([(59,79),(89,94),(35,93)],GOLD,INK,3)
        c.line([(28,14),(42,52),(52,70)],light,4)
    elif k=="tail":
        tuft=[(3,9),(32,42),(34,22),(61,48),(97,39),(88,74),(67,91),(27,74)]
        c.vignette(tuft,IVORY,violet,INK,3.8)
        c.line([(14,24),(42,54),(77,64)],light,3)
    elif k=="fx":
        c.line([(5,33),(43,19),(37,66),(95,49)],"#ccb275",3.8)

def _monkey(p,c,k,soft):
    dark,mid,light=p.dark,p.mid,p.light
    pale="shiny" in p.source
    if k=="head":
        head=[(6,28),(19,21),(16,11),(40,15),(54,5),(78,17),(91,30),
              (95,54),(91,57),(92,68),(84,65),(74,89),(61,78),(41,94),
              (31,74),(15,83),(19,67),(7,62)]
        c.vignette(head,mix(mid,light,.3),dark,INK,2.4)
        if p.back or p.index==2:
            c.inlay(p.im,(30,39,61,59),(4,5,95,86),cut=head)
        else:
            area=(60,27,98,52) if not pale else (58,28,100,57)
            c.inlay(p.im,area,(10,22,97,83),
                    cut=[(17,26),(86,23),(94,54),(84,67),(75,88),(59,78),(34,71),(15,58)])
            if p.shut:
                for x in (49,80):
                    c.oval((x-14,37,x+13,62),mid,None)
                    c.arc((x-13,39,x+13,58),4,169,INK,3)
        _tufts(c,INK,light,[(21,29,12,47),(24,42,13,66),(37,71,39,86)],4)
    elif k=="hair":
        hair=[(5,74),(29,39),(11,42),(36,25),(31,7),(52,14),(62,4),
              (81,26),(95,52),(91,85),(55,78),(25,96)]
        c.printed(p.im,(60,9,98,39),hair,dark,INK,2.1)
    elif k=="ear":
        c.vignette(soft([(4,42),(17,18),(45,8),(76,21),(93,55),(80,79),
                         (43,92),(17,68)]),light,mid,INK,3)
        c.arc((17,19,80,79),89,331,dark,5)
        c.line([(24,45),(46,36),(63,47),(57,60)],INK,3)
    elif k=="mouth":
        c.line([(8,41),(37,67),(61,66),(79,53),(94,18)],INK,7)
        c.line([(24,52),(56,62),(78,46)],IVORY,3)
    elif k=="eyebrow":
        c.poly([(4,10),(24,20),(46,61),(55,57),(84,15),(99,19),(87,66),
                (51,83),(15,54)],dark,INK,2.5)
    elif k in ("lowerbody","upperbody"):
        contour=[(8,26),(25,9),(42,13),(46,5),(70,8),(93,31),(89,45),(97,66),
                 (87,62),(78,80),(55,86),(51,97),(27,84),(15,89),(17,65),(5,67)]
        area=(26,31,63,66) if k=="upperbody" else (24,44,47,68)
        c.printed(p.im,area,contour,mid,INK,2.7)
    elif k=="tail":
        # The six prints overlap along a curved chain; leave both ends round.
        tail=[(1,27),(17,8),(28,16),(41,6),(62,13),(81,20),(98,42),(96,78),
              (83,85),(76,72),(50,90),(37,78),(20,88),(5,73)]
        c.vignette(soft(tail,1),light,dark,INK,3)
        _tufts(c,dark,mid,[(8,49,44,32),(40,41,72,52),(58,64,84,53)],10)
    elif k in ("hand","foot"):
        area=(69,59,98,83) if k=="hand" else (56,82,78,100)
        shape=soft([(6,19),(23,6),(49,12),(62,29),(63,57),(39,72),(17,68),(4,46)])
        c.printed(p.im,area,shape,mid,INK,2.6)
        for j in range(3):
            x=32+18*j
            y=64-10*j
            digit=[(x-12,y-8),(x,y-16),(x+20,y+1),(x+23,y+16),(x+14,y+26),
                   (x+12,y+10),(x,y+6),(x-8,y+12)]
            c.poly(digit,mix(light,mid,.45),INK,3)
    elif k in ("upperleg","lowerleg","upperarm","lowerarm"):
        limb=[(12,10),(39,2),(79,16),(85,41),(73,37),(93,74),(76,62),(81,94),
              (38,98),(21,78),(11,86),(15,59),(3,68),(17,39)]
        c.printed(p.im,(30,52,51,68),limb,mid,INK,3.6)
        _tufts(c,INK,light,[(39,16,24,42),(56,29,67,64),(37,58,59,87)],7)


def _bird(p,c,k,soft,iris):
    i=p.index
    dark,mid,light=p.dark,p.mid,p.light
    gold="shiny" in p.source
    if k=="head":
        shape=[(2,51),(11,31),(7,27),(28,21),(23,13),(41,15),(41,4),
               (56,11),(72,5),(73,14),(89,13),(84,21),(99,28),(91,49),(96,47),
               (86,70),(92,68),(75,85),(79,78),(50,94),(48,87),(23,97),(22,82),
               (2,89),(9,76)]
        c.printed(p.im,(11,25,50,71),shape,dark,INK,1.9)
        plume=[(5,29),(13,10),(48,1),(89,6),(96,23),(61,26),(45,36),(28,42)]
        c.inlay(p.im,(17,3,90,23),(3,2,98,44),cut=plume)
        c.line([(15,37),(42,23),(88,14)],INK,6)
        c.line([(15,37),(42,23),(88,14)],GOLD if p.advanced else JADE,3.4)
    elif k in ("eyewhite","eyeball"):
        eye=[(5,19),(30,11),(70,7),(89,13),(96,33),(87,61),(67,83),(44,90),
             (23,82),(12,61)]
        if p.shut or k=="eyeball":
            c.vignette(soft(eye),light,dark,INK,2.8)
            c.line([(9,40),(29,63),(57,64),(91,41)],INK,4)
        else:
            c.vignette(soft(eye),"#e1cdb3","#fff9e6",INK,3.9)
            c.arc((15,15,94,83),15,144,"#b49b82",2.1)
    elif k=="pupil":
        c.oval((4,6,94,95),"#261c1c",INK,3.3)
        c.oval((38,13,67,37),"#fff2d9",None)
        c.oval((61,43,78,53),IVORY,None)
        c.arc((12,22,87,90),76,143,"#786554",2.2)
    elif k=="eyelash":
        feather=[(4,4),(42,20),(66,39),(94,80),(67,93),(33,71),(28,42)]
        c.vignette(feather,p.skin,dark,INK,3.4)
        c.line([(22,18),(53,58),(67,86)],light,1.6)
    elif k=="beak" and i in (0,1,6,7,8):
        shape=[(2,87),(34,44),(34,23),(51,37),(72,7),(93,46),(92,68),
               (83,60),(61,87),(62,75),(31,95),(35,82)]
        area=(13,36,52,71) if i in (6,7) else (29,44,57,71)
        c.printed(p.im,area,shape,dark,INK,2.3)
        _tufts(c,INK,light,[(47,39,15,81),(67,46,47,74)],5)
    elif k=="beak":
        shape=[(9,19),(45,11),(79,38),(96,73),(66,62),(36,69),(8,88)]
        c.vignette(soft(shape,1),"#e5bc57" if gold else "#6d5651",EDGE,INK,3)
        c.line([(16,62),(44,51),(79,54),(93,68)],INK,2)
    elif k=="wing":
        shape=[(4,85),(12,48),(36,24),(27,18),(58,12),(92,31),(87,73),
               (49,52),(25,67),(36,49)]
        c.printed(p.im,(7,10,38,31),shape,mid,INK,2.3)
    elif k in ("leg","knee"):
        if k=="knee":
            c.oval((5,7,96,96),mid,INK,5)
            c.arc((22,17,74,57),166,332,light,3)
        else:
            shaft=[(14,2),(81,2),(77,31),(61,54),(78,97),(23,97),
                   (27,64),(20,27)]
            c.vignette(soft(shaft,1),"#bc9656" if gold else "#9a8270",dark,INK,5)
            for y in range(12,94,9):
                c.line([(32,y),(66,y+1)],EDGE,2.4)
            c.line([(32,8),(35,43),(42,89)],GOLD if gold else light,4.4)
    elif k=="foot":
        tone="#c6a454" if gold else "#957f72"
        for x,y in ((8,63),(49,89),(95,75)):
            c.poly([(35,16),(53,26),(.5*(x+46),y-24),(x,y-7),(x-2,y+11),
                    (x-16 if x>40 else x+15,y-3),(31,47)],tone,INK,3.3)
        c.oval((26,12,55,45),tone,INK,2.8)
    elif k=="egg01":
        c.oval((9,6,91,94),"#abba9a",INK,3.5)
        c.oval((31,19,51,31),"#d9dab5",None)


def large(self,c,name):
    from native_paint import iris, soft, sprig

    if self.key=="rocky":
        _lobster(self,c,name,soft,sprig)
    elif self.key=="rook":
        _engine(self,c,name,soft,sprig)
    elif self.key=="spider_warrior":
        _spider(self,c,name,soft,iris)
    elif self.key=="leif":
        _evergreen(self,c,name,soft,sprig)
    elif self.key=="lightninggoat":
        _goat(self,c,name,soft,iris,sprig)
    elif self.key=="shadow_monkey":
        _monkey(self,c,name,soft)
    elif self.key=="tallbird":
        _bird(self,c,name,soft,iris)
