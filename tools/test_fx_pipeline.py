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
        self.images = {"fx_burst":[Image.new("RGBA",(192,192),(90+i*10,60,30,255)) for i in range(8)]}
        self.clips = [("burst",255,40,[[('fx_burst',i//2,'fx',(1,0,0,1,0,0))] for i in range(16)])]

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
                             {ident("fx_burst"):[(192,192)]*8})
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
        self.assertEqual(len(builds),35)
        self.assertEqual(len(animations),12)
        self.assertEqual(set(animations["pc_fx_scatter"]),set(fx.SCATTER))
        for bank,clips in animations.items():
            for clip,frames in clips.items():
                self.assertTrue(frames,(bank,clip))
        for name,(package,bank) in fx.PACKS.items():
            if package=="build_only" and bank!="pc_fx_scatter":
                self.assertEqual(builds[name],builds[bank])

    def test_every_png_is_declared_and_each_cell_has_real_alpha(self):
        items = fx.manifest()["items"]
        self.assertEqual(len(items),34)
        self.assertEqual({fx.ROOT/"art_raw"/it["out"] for it in items},set((fx.ROOT/"art_raw/fx").glob("*.png")))
        sources = fx.source_images(fx.ROOT/"art_raw")
        self.assertEqual(len(sources),35)
        self.assertEqual(fx.PACKS['pc_fx_shards_lunar'], ('build_only','pc_fx_scatter'))

    def test_offline_rebuild_is_deterministic_and_does_not_touch_companions(self):
        before = {p:sha256(p.read_bytes()).digest() for p in (fx.ROOT/"anim").glob("pc_buddy_*.zip")}
        with TemporaryDirectory() as directory:
            root = Path(directory)
            fx.compile_packs(fx.ROOT/"art_raw",root)
            for name in fx.PACKS:
                self.assertEqual((root/"anim"/(name+".zip")).read_bytes(),
                                 (fx.ROOT/"anim"/(name+".zip")).read_bytes(),name)
        self.assertEqual(before,{p:sha256(p.read_bytes()).digest() for p in before})

    def test_decoded_alpha_tiers_have_true_zero_and_visible_ordered_steps(self):
        for name,(package,_) in fx.PACKS.items():
            if package!="anim_only":
                sprites = fx.decoded_images(fx.ROOT,name)
                bank = fx.PACKS[name][1]
                if bank == 'pc_fx_proj':
                    self.assertTrue(all(im.getchannel('A').getbbox() for im in sprites.values()),name)
                    continue
                count = fx.CEL_COUNTS[bank]
                self.assertEqual(len(sprites), count*16, name)
                for cel in range(count):
                    levels = [sum(i*n for i,n in enumerate(sprites[ident(fx.SYMBOLS[bank]),tier*count+cel].getchannel('A').histogram()))
                              for tier in range(16)]
                    self.assertEqual(levels[0],0,name)
                    self.assertTrue(all(a<b for a,b in zip(levels,levels[1:])),(name,cel,levels))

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
            frames = sources["pc_fx_"+s]["fx_"+s][-3:]
            self.assertEqual(len(sources["pc_fx_"+s]["fx_"+s]),48)
            self.assertEqual(len({im.getchannel("A").tobytes() for im in frames}),3)
            masks[s] = [im.getchannel("A").point(lambda v:255 if v>=64 else 0) for im in frames]
        for a,b in combinations(fx.ELEMENTS,2):
            overlap = []
            for x,y in zip(masks[a],masks[b]):
                union = sum(ImageChops.lighter(x,y).histogram()[1:])
                intersection = sum(ImageChops.darker(x,y).histogram()[1:])
                overlap.append(intersection/max(1,union))
            self.assertLess(sum(overlap)/len(overlap),.8,(a,b,overlap))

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
            self.assertEqual(len(decoded),80)
            values = [sum(i*n for i,n in enumerate(decoded[ident("fx_ground"),level*5].getchannel("A").histogram()))
                      for level in range(16)]
            self.assertEqual(values[0],0)
            self.assertTrue(all(a<b for a,b in zip(values,values[1:])),(name,values))
        for clip,_,_,frames in fx.tracks("pc_fx_ground"):
            if clip in ("shock","rune_pst"):
                self.assertLess(frames[-1][0][1],5)
        _, animations = fx.validate_fx(fx.ROOT)
        for bank, clips in animations.items():
            if bank == 'pc_fx_proj': continue
            count = fx.CEL_COUNTS[bank]
            for clip,frames in clips.items():
                if clip in fx.AIM_LENGTHS:
                    # These are paused distance samples, not a timed fade.
                    self.assertEqual(bank, "pc_fx_scatter")
                    self.assertEqual(len(frames), fx.AIM_LENGTHS[clip])
                    for sample in frames:
                        self.assertEqual(len(sample), fx.AIM_STITCHES)
                        self.assertEqual({r[1] for r in sample}, {(fx.ALPHA_TIERS-1)*count})
                    continue
                if clip.endswith('_loop'): continue
                for endpoint in (frames[:1] if clip.endswith('_pre') else frames[-1:] if clip.endswith('_pst') else [frames[0],frames[-1]]):
                    self.assertTrue(all(row[1]<count for row in endpoint),(bank,clip))


class MotionCurves(unittest.TestCase):
    def test_elemental_bursts_have_distinct_directional_motion_and_durations(self):
        frames = fx.tracks("pc_fx_bolt")[0][3]
        self.assertEqual(frames[0][0][3][5],-178)
        self.assertEqual(frames[5][0][3][5],-48)
        self.assertTrue(all(a[0][3][5]<=b[0][3][5] for a,b in zip(frames,frames[1:])))
        for kind, length in {'slash':24,'burst':40,'fire':64,'ice':64,'bolt':40,'shadow':64,'lunar':72,'heal':80}.items():
            clip,_,fps,frames = fx.tracks('pc_fx_'+kind)[0]
            self.assertEqual((clip,fps,len(frames)),('burst',40,length))
        fire = fx.tracks('pc_fx_fire')[0][3]
        self.assertEqual((fire[0][0][3][4],fire[-1][0][3][4]),(-42,50))
        self.assertLessEqual(max(abs(f[0][3][5]+12) for f in fire),4)
        shadow = fx.tracks('pc_fx_shadow')[0][3]
        self.assertLess(hypot(*shadow[-1][2][3][4:]),.6*hypot(*shadow[0][2][3][4:]))
        ice = fx.tracks('pc_fx_ice')[0][3]
        self.assertLess(ice[-1][2][3][4],ice[0][2][3][4])
        self.assertGreater(ice[-1][5][3][4],ice[0][5][3][4])
        heal = fx.tracks('pc_fx_heal')[0][3]
        self.assertLess(max(f[0][3][0] for f in heal)-min(f[0][3][0] for f in heal),.13)
        self.assertTrue(all(abs(f[0][3][5]+5)<1 for f in heal))

    def test_slash_sweeps_a_curve_and_impacts_fade_without_shrinking_to_zero(self):
        for bank in ("pc_fx_slash","pc_fx_burst"):
            clip,_,fps,frames = fx.tracks(bank)[0]
            self.assertEqual((clip,fps,len(frames)),("burst",40,24 if bank.endswith('slash') else 40))
            scales = [hypot(*frame[0][3][:2]) for frame in frames]
            self.assertTrue(all(.7<=s<=.91 for s in scales))
            self.assertLess(frames[0][0][1],8)
            self.assertLess(frames[-1][0][1],8)
            self.assertGreater(max(f[0][1] for f in frames),8)
        slash = fx.tracks('pc_fx_slash')[0][3]
        self.assertEqual((slash[0][0][3][4],slash[-1][0][3][4]),(-65,73))
        self.assertLess(min(f[0][3][5] for f in slash),-30)
        self.assertLess(slash[0][0][3][1],0)
        self.assertGreater(slash[-1][0][3][1],0)

    def test_seeded_particles_have_per_clip_budgets_gravity_and_eight_bearings(self):
        specs = fx.particle_specs()
        self.assertEqual(specs,fx.particle_specs())
        self.assertEqual(len(specs),16)
        self.assertTrue(all(.32<=p["size"]<=.68 for p in specs))
        self.assertTrue(any(p["spin"]<0 for p in specs) and any(p["spin"]>0 for p in specs))
        self.assertGreater(len({p["t0"] for p in specs}),10)
        clips = {c:f for c,_,_,f in fx.tracks("pc_fx_scatter")}
        self.assertEqual({c:len(f) for c,f in clips.items()},fx.SCATTER_LENGTHS)
        expected = {'work_chips':4,'work_chips_light':2,'work_shards':4,'soil_clods':3,
                    'watering':3,'water_drop':5,'handoff':1,'side_sparks':4}
        for clip,count in expected.items():
            self.assertEqual({len(f) for f in clips[clip]},{count})
        for clip,frames in clips.items():
            base = clip[:-3] if clip[-3:-1] == '_d' and clip[-1].isdigit() else clip
            self.assertTrue(all(len(f)==fx.SCATTER_COUNTS[base] for f in frames))
            if base != clip: continue
            if clip in fx.AIM_LENGTHS:
                # Stitches follow the closed outline in order. Sorting by depth
                # would disconnect it; check distance clipping and continuity.
                radius = 6 if clip == "aim_beam" else 3
                for n,frame in enumerate(frames):
                    points = [(r[3][4]/150, r[3][5]/150) for r in frame]
                    self.assertEqual(len(set(points)),fx.AIM_STITCHES)
                    for x,y in points:
                        self.assertLessEqual(hypot(x,y),radius+1e-6)
                        if clip == "aim_circle":
                            self.assertGreater(hypot(x,y),2.98)
                        else:
                            self.assertGreaterEqual(x+n/8,-1e-6)
                            half_width = 1 if clip == "aim_beam" else x+n/8
                            self.assertLessEqual(abs(y),half_width+1e-6)
                    lengths=[hypot(x-u,y-v) for (x,y),(u,v) in zip(points,points[1:]+points[:1])]
                    self.assertGreater(min(lengths),.4*max(lengths))
                    self.assertLess(max(lengths),1)
                continue
            for frame in frames:
                ys = [row[3][5] for row in frame]
                self.assertEqual(ys,sorted(ys,reverse=True))
        radial,cone = clips["burst1"][12],clips["burst2"][12]
        self.assertTrue(any(row[3][4]<-15 for row in radial))
        self.assertTrue(all(row[3][4]>10 for row in cone))
        self.assertEqual(len({round(row[3][4],2) for row in radial}),6)
        for clip in ('work_chips','work_shards','soil_clods','water_drop'):
            frames=clips[clip]
            self.assertGreater(sum(r[3][5] for r in frames[-2]),sum(r[3][5] for r in frames[2]))
            self.assertGreater(sum(r[3][5] for r in frames[-1]),0)
        for clip in fx.DIRECTIONAL_CLIPS:
            self.assertTrue(all(clip+'_d'+str(i) in clips for i in range(8)))
        for direction in (0,4):
            frames=clips['work_chips_d'+str(direction)]
            self.assertGreater(sum(r[3][5] for r in frames[-1]),sum(r[3][5] for r in frames[0]))
            self.assertEqual({round(hypot(*r[3][:2]),5) for r in frames[0]},
                             {round(hypot(*r[3][:2]),5) for r in frames[-1]})

    def test_camp_has_fifteen_deterministic_40fps_clips_with_decoded_zero_endpoints(self):
        from asset_contracts import validate_camp_ambient
        clips=validate_camp_ambient(fx.ROOT)
        self.assertEqual(len(clips),15)
        self.assertEqual(set(clips),{'chimney_smoke','chimney_smoke_2','hearth_glow','water_ripple',
            'spa_steam','spa_steam_2','spa_steam_3',
            'cool_mist','rune_breath','mineral_glint','transfer_glint','dust_settle',
            'water_splash','work_debris','sleep_zzz'})
        for name in ('spa_steam','spa_steam_2','spa_steam_3','chimney_smoke','chimney_smoke_2','cool_mist'):
            _,fps,frames=clips[name]
            rows=[frame[0] for frame in frames]
            self.assertEqual((fps,rows[0][1],rows[-1][1]),(40,0,0),name)
            self.assertTrue(all(b[8]<a[8] for a,b in zip(rows,rows[1:])),name)

    def test_evolve_is_three_acts_with_a_full_3_2_second_lingering_tail(self):
        clip,_,fps,frames=next(t for t in fx.tracks('pc_fx_ritual') if t[0]=='evolve')
        self.assertEqual((clip,fps,len(frames)),('evolve',40,128))
        count=fx.CEL_COUNTS['pc_fx_ritual']
        self.assertTrue(all(row[1]<count for frame in (frames[0],frames[-1]) for row in frame))
        for start,end in ((1,36),(36,68),(68,127)):
            self.assertTrue(any(row[1]>=count for frame in frames[start:end] for row in frame))

    def test_camp_rejects_altered_sources_and_archive_bytes(self):
        from asset_contracts import validate_camp_ambient
        with TemporaryDirectory() as directory:
            root=Path(directory)
            (root/'art_raw/camp_fx').mkdir(parents=True)
            (root/'anim').mkdir()
            for path in (fx.ROOT/'art_raw/camp_fx').glob('*.png'):
                (root/'art_raw/camp_fx'/path.name).symlink_to(path)
            archive=root/'anim/pc_camp_ambient.zip'
            raw=(fx.ROOT/'anim/pc_camp_ambient.zip').read_bytes()
            archive.write_bytes(raw[:-1]+bytes([raw[-1]^1]))
            with self.assertRaisesRegex(ValueError,'deterministic source build'):
                validate_camp_ambient(root)
            archive.write_bytes(raw)
            path=root/'art_raw/camp_fx/chimney_smoke.png'
            with Image.open(path) as original: damaged=original.copy()
            path.unlink()
            damaged.putpixel((0,0),(255,255,255,255))
            damaged.save(path)
            with self.assertRaisesRegex(ValueError,'altered original or alpha step'):
                validate_camp_ambient(root)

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
