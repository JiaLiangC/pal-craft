"""Migration contracts preserve strict source, geometry and native pose checks."""
from copy import deepcopy
from struct import pack_into, unpack_from
import unittest
from zipfile import ZipFile

from asset_contracts import extra_sources, read_painted
from build_pets import HANDDRAWN_PACKS
from build_world import ROOT, ident
from check_pet_banks import read_build
from petanim import catalog


class PaintedAssets(unittest.TestCase):
    def test_hound_skins_preserve_every_geometry_byte_and_reject_corruption(self):
        from io import BytesIO
        from asset_contracts import native_skins
        from build_hound_skins import SKINS
        from vanilla_skin import Build, DEFAULT_DST, validate
        from build_handdrawn_batch2 import archive_bytes
        self.assertEqual(len(native_skins()), 17)
        self.assertEqual(len(SKINS), 13)
        for name in SKINS:
            with self.subTest(name=name):
                source = native_skins()[name]
                with ZipFile(DEFAULT_DST / "data/anim" / (source+".zip")) as z:
                    original = Build(z.read("build.bin"))
                raw = (ROOT / "anim" / (name+".zip")).read_bytes()
                self.assertGreater(validate(raw, name, original)[0], 40)
                with ZipFile(BytesIO(raw)) as z:
                    payload = [(p,z.read(p)) for p in z.namelist()]
                damaged = [(p, b[:-1]+bytes([b[-1]^1]) if p=="build.bin" else b) for p,b in payload]
                with self.assertRaises(ValueError): validate(archive_bytes(damaged),name,original)
                with self.assertRaisesRegex(ValueError,"zero ANIM"):
                    validate(archive_bytes(payload+[("anim.bin",b"ANIM")]),name,original)

    def test_beefalo_base_and_patches_preserve_exact_frame_addresses(self):
        from asset_contracts import validate_beefalo_plate, validate_native_skin
        from build_beefalo_skin import BASE, PATCHES, SKINS
        from build_handdrawn_batch2 import archive_bytes
        from vanilla_skin import Build, DEFAULT_DST

        with ZipFile(DEFAULT_DST / "data/anim/beefalo_build.zip") as archive:
            reference = Build(archive.read("build.bin"))
        self.assertEqual(BASE, "pc_beefalo_skin")
        self.assertEqual(validate_native_skin(ROOT, "pc_ox_contract"), 55)
        self.assertEqual(set(PATCHES), {"pc_beefalo_caravan_skin", "pc_beefalo_iron_skin"})
        self.assertEqual(set(SKINS), {BASE, *PATCHES})
        for name in SKINS:
            with self.subTest(name=name):
                symbols = reference.frames.keys() if name == BASE else PATCHES[name]
                expected = sum(len(reference.frames[k]) for k in symbols)
                self.assertEqual(validate_native_skin(ROOT, name), expected)
                with ZipFile(ROOT / "anim" / (name+".zip")) as archive:
                    bild = archive.read("build.bin")
                    texture = archive.read("atlas-0.tex")
                build = Build(bild)
                self.assertEqual(set(build.frames), set(symbols))

                def plate(data, *extra):
                    return archive_bytes([("build.bin", bytes(data)), ("atlas-0.tex", texture), *extra])

                wrong = next(iter(PATCHES)) if name == BASE else BASE
                with self.assertRaisesRegex(ValueError, "symbol set"):
                    validate_beefalo_plate(plate(build.renamed(wrong)), wrong, reference)
                with self.assertRaisesRegex(ValueError, "zero ANIM"):
                    validate_beefalo_plate(plate(bild, ("anim.bin", b"ANIM")), name, reference)

                # BILD v6: named atlas table, symbol headers and 32-byte frame records.
                first_symbol = 20 + len(name) + 4 + sum(4 + len(a) for a in build.atlases)
                for offset in (first_symbol + 8, first_symbol + 12):
                    changed = bytearray(bild)
                    pack_into("<I", changed, offset, unpack_from("<I", changed, offset)[0]+1)
                    with self.assertRaisesRegex(ValueError, "frame index or hold"):
                        validate_beefalo_plate(plate(changed), name, reference)
                first_vertex = first_symbol + sum(8 + 32*len(rows) for rows in build.frames.values()) + 4
                for component in (3, 4, 5):
                    changed = bytearray(bild)
                    pack_into("<f", changed, first_vertex + 4*component, 2.0)
                    with self.assertRaisesRegex(ValueError, "UV or atlas page"):
                        validate_beefalo_plate(plate(changed), name, reference)

    def setUp(self):
        self.bank = "pc_buddy_pigman"
        with ZipFile(ROOT / "anim" / (self.bank + ".zip")) as archive:
            self.symbols, self.names = read_build(archive.read("build.bin"), self.bank)
            self.animation = archive.read("anim.bin")

    def test_explicit_registry_covers_all_new_sources_without_directory_wildcards(self):
        sources = extra_sources()
        self.assertEqual(len(sources), 156)
        self.assertEqual(len(set(sources.values())), 156)
        self.assertEqual(sources["pigman_foreman_mane"], "pets_hd/pigman_foreman_mane.png")
        self.assertEqual(sources["pigman_lunar_crest"], "pets_hd/pigman_lunar_crest.png")
        self.assertEqual(len(HANDDRAWN_PACKS), 26)
        self.assertTrue(catalog.NATIVE_HOUNDS.isdisjoint(catalog.SIGNATURES))
        self.assertTrue(catalog.NATIVE_HOUNDS.isdisjoint(catalog.SIGNATURE_FORMS))
        self.assertEqual(catalog.SIGNATURES["spider_warrior"]["clip"], "sig_pounce")
        self.assertEqual({name for name in sources.values() if name.startswith("pets_hd/") and "beefalo" in name},
                         {"pets_hd/beefalo_coat.png", "pets_hd/beefalo_charge.png", "pets_hd/beefalo_contract.png",
                          "pets_hd/beefalo_guard.png", "pets_hd/evo_beefalo_caravan_leader_sig_charge.png"})
        for directory, count in (("pets_hd", 90), ("buildings_hd", 42), ("ui_myth", 8), ("camp_fx", 16)):
            declared = {ROOT / "art_raw" / path for path in sources.values() if path.startswith(directory + "/")}
            self.assertEqual(len(declared), count)
            self.assertEqual(declared, set((ROOT / "art_raw" / directory).glob("*.png")))

    def test_valid_painted_poses_and_source_geometry_are_enforced_independently(self):
        count, frames, elements, peak = read_painted(self.animation, self.bank, self.symbols, self.names)
        self.assertGreater(count, 15)
        self.assertGreater(frames, 300)
        self.assertGreater(elements, frames)
        self.assertLessEqual(peak, 32)
        damaged = deepcopy(self.symbols)
        width, height = damaged[ident("body")][0]
        damaged[ident("body")][0] = (width / 2, height / 2)
        with self.assertRaisesRegex(ValueError, "source geometry"):
            read_painted(self.animation, self.bank, damaged, self.names)

    def test_a_fitting_but_unapproved_pose_or_clock_cannot_pass(self):
        clip = 28 + unpack_from("<I", self.animation, 24)[0]
        element = clip + 13 + 24
        pose = bytearray(self.animation)
        # Move an invisible attachment inward: still finite and inside bounds,
        # but not the approved native pose. A bounds-only reader would accept it.
        offset = element + 32
        pack_into("<f", pose, offset, unpack_from("<f", pose, offset)[0] + 1)
        with self.assertRaisesRegex(ValueError, "pose/clock"):
            read_painted(pose, self.bank, self.symbols, self.names)
        clock = bytearray(self.animation)
        pack_into("<f", clock, clip + 5, 29)
        with self.assertRaisesRegex(ValueError, "pose/clock"):
            read_painted(clock, self.bank, self.symbols, self.names)

    def test_painted_runtime_clocks_do_not_retime_frozen_variants(self):
        self.assertEqual(catalog.timing("pigman")["run"], (18, 30))
        self.assertEqual(catalog.timing("pigman")["idle"], (50, 30))
        self.assertEqual(catalog.runtime_timing("pigman")["run"], (16, 30))
        self.assertEqual(catalog.runtime_timing("pigman")["idle"], (24, 30))
        catalog.verify(catalog.directions())


if __name__ == "__main__":
    unittest.main()
