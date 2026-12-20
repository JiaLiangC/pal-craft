"""Read back native FX packages, exercise corruption gates and legacy compatibility."""
from hashlib import sha256
from itertools import combinations
from math import hypot
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from PIL import Image, ImageChops

import build_fx as fx
from build_world import ident
from dxt5 import validate_ktex
from petanim.encoder import encode


class EncoderPackages(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name,"pc_fx_burst.zip")
        self.images = {"fx_burst":[Image.new("RGBA",(128,128),(90+i*10,60,30,255)) for i in range(8)]}
        self.clips = fx.tracks("pc_fx_burst")

    def test_default_stays_byte_identical_to_explicit_full_package(self):
        encode("pc_fx_burst",self.images,self.clips,self.path)
        other = self.path.with_name("explicit.zip")
        encode("pc_fx_burst",self.images,self.clips,other,package="build+anim")
        self.assertEqual(self.path.read_bytes(),other.read_bytes())
        with ZipFile(other) as archive:
            self.assertEqual(archive.namelist(),["anim.bin","build.bin","atlas-0.tex"])
            self.assertEqual(len(fx.read_anim(archive.read("anim.bin"),"pc_fx_burst")["burst"]),16)
            fx.read_build(archive.read("build.bin"),"pc_fx_burst")
            validate_ktex(archive.read("atlas-0.tex"))

    def test_build_only_has_no_anim_and_preserves_hashes(self):
        encode("pc_fx_burst",self.images,None,self.path,package="build_only")
        with ZipFile(self.path) as archive:
            self.assertEqual(archive.namelist(),["build.bin","atlas-0.tex"])
            self.assertEqual(fx.read_build(archive.read("build.bin"),"pc_fx_burst"),
                             {ident("fx_burst"):[(128,128)]*8})
            validate_ktex(archive.read("atlas-0.tex"))

    def test_anim_only_never_encodes_textures_or_builds(self):
        with patch("petanim.encoder._build",side_effect=AssertionError("build called")), \
             patch("petanim.encoder.encode_ktex",side_effect=AssertionError("texture called")):
            stats = encode("pc_fx_incremental",{"fx_burst":[(128,128)]*8},self.clips,self.path,
                           package="anim_only",bank="pc_fx_burst")
        self.assertEqual(stats["frames"],16)
        with ZipFile(self.path) as archive:
            self.assertEqual(archive.namelist(),["anim.bin"])
            fx.read_anim(archive.read("anim.bin"),"pc_fx_burst")

    def test_anim_only_accepts_existing_image_callers(self):
        encode("pc_fx_burst",self.images,self.clips,self.path,package="anim_only")
        with ZipFile(self.path) as archive:
            fx.read_anim(archive.read("anim.bin"),"pc_fx_burst")

    def test_rejects_discarded_clips_invalid_packages_and_dimensions(self):
        for kwargs,images,clips in [({"package":"build_only"},self.images,self.clips),
                                   ({"package":"other"},self.images,self.clips),
                                   ({"package":"anim_only"},{"fx_burst":[(0,128)]},self.clips),
                                   ({"package":"anim_only"},{"fx_burst":[(128,)]},self.clips),
                                   ({"package":"anim_only"},{"fx_burst":[]},self.clips),
                                   ({"package":"anim_only"},None,self.clips)]:
            with self.subTest(kwargs=kwargs,images=type(images)):
                with self.assertRaises(ValueError):
                    encode("pc_fx_burst",images,clips,self.path,**kwargs)
                self.assertFalse(self.path.exists())

    def test_fps_header_corruption_and_trailing_data_are_rejected(self):
        encode("pc_fx_burst",self.images,self.clips,self.path)
        with ZipFile(self.path) as archive:
            data = archive.read("anim.bin")
        offset = 24 + 4 + len("burst") + 1 + 4
        self.assertEqual(struct.unpack_from("<f",data,offset),(40.0,))
        for damaged in (data[:offset]+struct.pack("<f",30.)+data[offset+4:], data[:-1], data+b"extra"):
            with self.assertRaises((ValueError,struct.error)):
                fx.read_anim(damaged,"pc_fx_burst")

    def test_duplicate_clip_and_invalid_sprite_index_are_rejected(self):
        for clips in (self.clips*2,[("burst",255,40,[[('fx_burst',8,'fx',(1,0,0,1,0,0))]])]):
            with self.assertRaises(ValueError):
                encode("pc_fx_burst",self.images,clips,self.path,package="anim_only")


class ShippedFX(unittest.TestCase):
    def test_nested_or_unexpected_animation_files_cannot_escape_legacy_validation(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root/"anim/nested").mkdir(parents=True)
            (root/"anim/nested/pc_hidden.zip").write_bytes(b"hidden")
            with self.assertRaisesRegex(ValueError,"Unexpected animation files"):
                fx.validate_assets(root)

    def test_every_pack_has_exact_members_native_headers_and_compatible_symbols(self):
        builds,animations = fx.validate_fx(fx.ROOT)
        self.assertEqual(len(builds),23)
        self.assertEqual(len(animations),10)
        self.assertEqual(set(animations["pc_fx_scatter"]),set(fx.SCATTER))
        for bank,clips in animations.items():
            for clip,frames in clips.items():
                self.assertTrue(frames,(bank,clip))
        for name,(package,bank) in fx.PACKS.items():
            if package=="build_only" and bank!="pc_fx_scatter":
                self.assertEqual(builds[name],builds[bank])

    def test_every_png_is_declared_and_each_cell_has_real_alpha(self):
        items = fx.manifest()["items"]
        self.assertEqual(len(items),23)
        self.assertEqual({fx.ROOT/"art_raw"/it["out"] for it in items},set((fx.ROOT/"art_raw/fx").glob("*.png")))
        sources = fx.source_images(fx.ROOT/"art_raw")
        self.assertEqual(len(sources),23)

    def test_offline_rebuild_is_deterministic_and_does_not_touch_companions(self):
        before = {p:sha256(p.read_bytes()).digest() for p in (fx.ROOT/"anim").glob("pc_buddy_*.zip")}
        with TemporaryDirectory() as directory:
            root = Path(directory)
            fx.compile_packs(fx.ROOT/"art_raw",root)
            for name in fx.PACKS:
                self.assertEqual((root/"anim"/(name+".zip")).read_bytes(),
                                 (fx.ROOT/"anim"/(name+".zip")).read_bytes(),name)
        self.assertEqual(before,{p:sha256(p.read_bytes()).digest() for p in before})

    def test_decoded_binary_sprites_remain_visible(self):
        for name,(package,_) in fx.PACKS.items():
            if package!="anim_only":
                sprites = fx.decoded_images(fx.ROOT,name)
                self.assertTrue(all(im.getchannel("A").getbbox() for im in sprites.values()),name)

    def test_unexpected_missing_and_mismatched_packages_block_validation(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root/"anim").mkdir()
            for name in fx.PACKS:
                (root/"anim"/(name+".zip")).symlink_to(fx.ROOT/"anim"/(name+".zip"))
            extra = root/"anim/pc_fx_unknown.zip"
            extra.write_bytes(b"invalid")
            with self.assertRaises(ValueError): fx.validate_fx(root)
            extra.unlink()
            missing = root/"anim/pc_fx_fire.zip"
            missing.unlink()
            with self.assertRaises(ValueError): fx.validate_fx(root)
            # Correct filenames are insufficient: a reskin with a different symbol fails.
            encode("pc_fx_fire",{"wrong":[Image.new("RGBA",(128,128),"red")]*12},[],
                   missing,package="build_only")
            with self.assertRaises(ValueError): fx.validate_fx(root)

    def test_elemental_silhouettes_are_not_palette_clones(self):
        sources = fx.source_images(fx.ROOT/"art_raw")
        masks = {}
        for s in fx.ELEMENTS:
            frames = sources["pc_fx_"+s]["fx_"+s]
            self.assertEqual(len(frames),12)
            self.assertEqual(len({im.getchannel("A").tobytes() for im in frames}),12)
            masks[s] = [im.getchannel("A").point(lambda v:255 if v>=64 else 0) for im in frames]
        for a,b in combinations(fx.ELEMENTS,2):
            overlap = []
            for x,y in zip(masks[a],masks[b]):
                union = sum(ImageChops.lighter(x,y).histogram()[1:])
                intersection = sum(ImageChops.darker(x,y).histogram()[1:])
                overlap.append(intersection/max(1,union))
            self.assertLess(sum(overlap)/12,.8,(a,b,overlap))

    def test_no_new_cell_has_opaque_gutters_or_clipped_ink(self):
        for item in fx.manifest()["items"]:
            with Image.open(fx.ROOT/"art_raw"/item["out"]) as im:
                cols,rows = item["grid"]
                for y in range(rows):
                    for x in range(cols):
                        cell = im.crop((x*256,y*256,(x+1)*256,(y+1)*256))
                        metrics = fx.cell_metrics(cell)
                        self.assertGreaterEqual(metrics["margin"],4,(item["id"],x,y,metrics))
                        self.assertGreater(metrics["transparent"],.25)
        with self.assertRaisesRegex(ValueError,"No transparent gutter"):
            fx.grid_cuts(Image.new("RGBA",(768,256),"black"),0,3)

    def test_ground_fades_are_baked_into_native_bild_alpha(self):
        for name,(_,bank) in fx.PACKS.items():
            if bank != "pc_fx_ground": continue
            decoded = fx.decoded_images(fx.ROOT,name)
            self.assertEqual(len(decoded),24)
            values = [sum(i*n for i,n in enumerate(decoded[ident("fx_ground"),level*3].getchannel("A").histogram()))
                      for level in range(len(fx.GROUND_ALPHA))]
            self.assertTrue(all(a>b for a,b in zip(values,values[1:])),(name,values))
        for clip,_,_,frames in fx.tracks("pc_fx_ground"):
            if clip in ("shock","rune_pst"):
                self.assertLess(frames[0][0][1],3)
                self.assertGreaterEqual(frames[-1][0][1],21)


class MotionCurves(unittest.TestCase):
    def test_lightning_starts_in_the_sky_and_fire_heal_motes_rise(self):
        frames = fx.tracks("pc_fx_bolt")[0][3]
        for frame in frames[:3]:
            a,b,c,d,x,y = frame[0][3]
            self.assertAlmostEqual(y+48*d,-112)
        self.assertEqual(frames[3][0][3][5],-58)
        for bank in ("pc_fx_fire","pc_fx_heal"):
            frames = fx.tracks(bank)[0][3]
            self.assertLess(frames[-1][0][3][5],frames[8][0][3][5]-40)

    def test_neutral_impacts_have_holds_scale_in_pop_and_eased_tail(self):
        for bank in ("pc_fx_slash","pc_fx_burst"):
            clip,_,fps,frames = fx.tracks(bank)[0]
            self.assertEqual((clip,fps,len(frames)),("burst",40,16))
            self.assertEqual(frames[0][0][1],frames[1][0][1])
            scales = [hypot(*frame[0][3][:2]) for frame in frames]
            self.assertGreater(max(scales),1.2)
            self.assertLess(scales[0],.5)
            self.assertLess(scales[-1],.1)

    def test_sixteen_seeded_particles_have_cone_gravity_stagger_spin_and_depth(self):
        specs = fx.particle_specs()
        self.assertEqual(specs,fx.particle_specs())
        self.assertEqual(len(specs),16)
        self.assertTrue(all(.24<=p["size"]<=.58 for p in specs))
        self.assertTrue(any(p["spin"]<0 for p in specs) and any(p["spin"]>0 for p in specs))
        self.assertGreater(len({p["t0"] for p in specs}),10)
        clips = {c:f for c,_,_,f in fx.tracks("pc_fx_scatter")}
        self.assertEqual({c:len(f) for c,f in clips.items()},fx.SCATTER_LENGTHS)
        for frames in clips.values():
            self.assertTrue(all(len(f)==16 for f in frames))
            for frame in frames:
                ys = [row[3][5] for row in frame]
                self.assertEqual(ys,sorted(ys,reverse=True))
        radial,cone = clips["burst1"][12],clips["burst2"][12]
        self.assertTrue(any(row[3][4]<-15 for row in radial))
        self.assertTrue(all(row[3][4]>10 for row in cone))
        self.assertGreater(len({round(row[3][4],2) for row in radial}),14)
        for clip,direction in (("fountain",-1),("fall",1)):
            before = sum(r[3][5] for r in clips[clip][5])
            after = sum(r[3][5] for r in clips[clip][18])
            self.assertGreater((after-before)*direction,100)

    def test_ground_and_orbit_have_exact_bounded_phases_and_smooth_loop_seams(self):
        for bank,lengths in (("pc_fx_ground",fx.GROUND_LENGTHS),("pc_fx_scatter",fx.SCATTER_LENGTHS)):
            clips = {c:f for c,_,_,f in fx.tracks(bank)}
            self.assertEqual({c:len(f) for c,f in clips.items()},lengths)
            key = "rune_loop" if bank=="pc_fx_ground" else "orbit_loop"
            frames = clips[key]
            # Aggregate positions are continuous even when particles change depth order.
            a = [sum(r[3][i] for r in frames[0]) for i in (4,5)]
            b = [sum(r[3][i] for r in frames[-1]) for i in (4,5)]
            self.assertLess(hypot(a[0]-b[0],a[1]-b[1]),10)


if __name__=="__main__":
    unittest.main()
