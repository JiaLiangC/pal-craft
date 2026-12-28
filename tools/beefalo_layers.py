"""Place visible portrait ink on native sockets. Never translate animation tracks."""
from PIL import Image, ImageDraw, ImageChops, ImageFilter

from beefalo_plate import BaseCoat
from layer_cut import cut_source
from vanilla_skin import ROOT


def backed(layer, mask, ink):
    """Only the gap under an independently moving foreground piece gets filled."""
    box = mask.getbbox()
    if not box:
        return layer
    crop = ink.crop(ink.getchannel("A").getbbox())
    patch = crop.resize((box[2]-box[0], box[3]-box[1]), Image.Resampling.LANCZOS)
    patch.putalpha(ImageChops.multiply(patch.getchannel("A"), mask.crop(box)))
    fill = Image.new("RGBA", layer.size)
    fill.paste(patch, box[:2])
    fill.alpha_composite(layer)
    return fill


def insert(background, ink, anchor, target, scale):
    """Uniform source zoom, one local anchor. Return the additional UV margins."""
    box = ink.getchannel("A").getbbox()
    left, top = (round(t+(b-a)*scale) for t,b,a in zip(target, box[:2], anchor))
    w, h = (max(1, round(v*scale)) for v in (box[2]-box[0], box[3]-box[1]))
    px, py = max(0, -left), max(0, -top)
    image = Image.new("RGBA", (px+max(background.width,left+w), py+max(background.height,top+h)))
    image.paste(background, (px, py))
    image.alpha_composite(ink.crop(box).resize((w,h), Image.Resampling.LANCZOS), (px+left, py+top))
    return image, px, py


class LayerCoat(BaseCoat):
    def __init__(self, sheet):
        super().__init__(sheet)
        _, self.rest, _, _ = cut_source(ROOT/"art_raw/pets/beefalo_base.png",
            ROOT/"tools/art/beefalo-rest-layers.json", (1,1), 0)
        _, self.run, _, _ = cut_source(ROOT/"art_raw/pets_hd/beefalo_charge.png",
            ROOT/"tools/art/beefalo-run-layers.json", (4,4), 1)
        # A closed eye must reveal cheek fur, not an empty eye socket.
        for parts, piece, eyes in ((self.rest, "face", ("eye_l","eye_r")),
                                   (self.run, "head", ("eye","eye_far"))):
            for eye in eyes:
                mask = parts[eye].getchannel("A").filter(ImageFilter.MaxFilter(9))
                parts[piece] = backed(parts[piece], mask, self.parts[1])
        self.rest["head"] = backed(self.rest["head"], self.rest["face"].getchannel("A").filter(
            ImageFilter.MaxFilter(17)), self.parts[1])

    def mount(self, key, index, size, corner):
        blank = Image.new("RGBA", size)
        def place(ink, pivot, position, scale, base=blank):
            return insert(base, ink, pivot, (position[0]-corner[0], position[1]-corner[1]), scale)

        # In idle_loop F71 the portrait eye line is projected to (105,-241).
        # Each layer keeps that registration relative to its own animated pivot.
        def front(part, x, y, base=blank):
            return place(self.rest[part], (310,260), (x,y), 1.25, base)

        if key == "beefalo_headbase" and index == 0:
            return front("head", 14, -15)
        if key == "beefalo_facebase" and index == 0:
            return front("face", 15, -24)
        if key == "beefalo_eye":
            if index == 0:
                return front("eye_l", 85, -2)
            if index == 1:
                return front("eye_r", -86, 2)
            if index == 3:
                # Both eyes address this index, mirrored for the far eye.
                return place(self.run["eye"], (161,171), (26,-22), 4.7)
        if key == "beefalo_headbase" and index == 3:
            return place(self.run["head"], (170,171), (49,-4), 4.65)
        if key == "beefalo_facebase" and index == 2:
            # The outer white mane is already in the head. Continue its dark
            # inner mask only underneath the moving eyes and muzzle.
            return place(self.parts[4], (self.parts[4].width/2,self.parts[4].height/2),
                         (45,-12), 185/self.parts[4].width)
        if key == "beefalo_mouthmouth":
            if index == 0:
                return front("mouth", -11, -63)
            if index == 12:
                return place(self.run["muzzle"], (176,179), (49,-14), 4.65)
            if index in (8,9,10):
                jaw = self.rest["mouth"].copy()
                # Preserve the painted nose and surrounding whiskers while
                # opening the lip seam for the native attack and bellow poses.
                depth = {8:15, 9:19, 10:30}[index]
                draw = ImageDraw.Draw(jaw)
                draw.polygon([(292,316),(309,320),(327,320),(345,315),(337,318+depth),
                              (316,323+depth),(301,317+depth)], "#2d1918", outline="#1d1311", width=3)
                draw.ellipse((306,312+depth,333,319+depth), fill="#995441")
                return place(jaw,(319,299), (1,-9), 1.25)
        if key == "beefalo_antler" and index in (0,1,3):
            # Extend the hidden end only. Project the hand-painted tip in full.
            if index == 1:
                ink, pivot, pos, zoom = self.rest["horn_r"], (394,178), (-41, -1), 1.25
            elif index == 3:
                ink, pivot, pos, zoom = self.run["horn"], (114,144), (-10,-50), 4.65
            else:
                ink, pivot, pos, zoom = self.rest["horn_l"], (91,160), (-96,-34), 1.25
            image, px, py = place(ink, pivot, pos, zoom)
            x, y = round(pos[0]-corner[0])+px, round(pos[1]-corner[1])+py
            end = Image.new("L", image.size)
            ImageDraw.Draw(end).ellipse((x-27,y-36,x+30,y+52),fill=255)
            tip = self.parts[8]
            return backed(image, end, tip.crop((0,tip.height*2//3,tip.width,tip.height))), px, py
        if key == "beefalo_tail":
            return place(self.run["tail"], (91,157), (13,-3), 4.2)
        if key == "beefalo_hoof":
            # Preserve travel of all four native transforms; use separate front
            # and reverse ink without inventing a fourth leg in the run view.
            ink = self.rest["hoof_2"] if index == 0 else self.rest["hoof_0"]
            toe = (258,483) if index == 0 else (140,475)
            base = super().__call__(key,index,size)
            base.paste((0,0,0,0), (0,round(size[1]*.57),*size))
            return place(ink, toe, (22,80), 1.48, base)
        if key == "beefalo_body" and index == 1:
            # Use F03's flank and crescent together. The front chest covers
            # the shoulder cut; behind it the registered fur spans the gap.
            ink = self.run["body"].copy()
            mask = Image.new("L",ink.size)
            ImageDraw.Draw(mask).polygon([(89,163),(109,144),(126,124),(152,133),
                                          (164,185),(145,201),(116,194)], fill=255)
            ink = backed(ink,mask,self.parts[6])
            return place(ink, (106,170), (-120,0), 4.5)
        if key == "beefalo_body" and index == 0:
            chest = super().__call__(key,index,size)
            peak = self.rest["body"].crop((149,54,357,152))
            return place(peak,(252,119),(-45,-160),1.22,chest)
        if key in ("beefalo_beard","beefalo_jowls","beefalo_nose") and index == 0:
            jaw = self.rest["mouth"]
            if key == "beefalo_nose":
                return place(jaw.crop((263,267,374,316)), (56,28), (0,0), 1.24)
            if key == "beefalo_beard":
                return place(jaw.crop((263,382,374,452)), (56,4), (0,-33), .91)
            return place(jaw.crop((263,309,374,396)), (56,4), (0,14), 1.31)
        return super().__call__(key,index,size), 0, 0
