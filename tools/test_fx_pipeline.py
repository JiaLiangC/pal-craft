"""Read back native FX packages, exercise corruption gates and legacy compatibility."""
from hashlib import sha256
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from PIL import Image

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
            self.assertEqual(len(fx.read_anim(archive.read("anim.bin"),"pc_fx_burst")["burst"]),8)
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
        self.assertEqual(stats["frames"],8)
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
        self.assertEqual(len(builds),16)
        self.assertEqual(len(animations),3)
        self.assertEqual(set(animations["pc_fx_scatter"]),set(fx.SCATTER))
        for bank,clips in animations.items():
            for clip,frames in clips.items():
                self.assertTrue(frames,(bank,clip))
        for name,(package,bank) in fx.PACKS.items():
            if package=="build_only" and bank!="pc_fx_scatter":
                self.assertEqual(builds[name],builds[bank])

    def test_every_png_is_declared_and_each_cell_has_real_alpha(self):
        items = fx.manifest()["items"]
        self.assertEqual(len(items),16)
        self.assertEqual({fx.ROOT/"art_raw"/it["out"] for it in items},set((fx.ROOT/"art_raw/fx").glob("*.png")))
        sources = fx.source_images(fx.ROOT/"art_raw")
        self.assertEqual(len(sources),16)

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
            missing = root/"anim/pc_fx_burst_fire.zip"
            missing.unlink()
            with self.assertRaises(ValueError): fx.validate_fx(root)
            # Correct filenames are insufficient: a reskin with a different symbol fails.
            encode("pc_fx_burst_fire",{"wrong":[Image.new("RGBA",(128,128),"red")]*8},[],
                   missing,package="build_only")
            with self.assertRaises(ValueError): fx.validate_fx(root)


if __name__=="__main__":
    unittest.main()
