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
    def setUp(self):
        self.bank = "pc_buddy_pigman"
        with ZipFile(ROOT / "anim" / (self.bank + ".zip")) as archive:
            self.symbols, self.names = read_build(archive.read("build.bin"), self.bank)
            self.animation = archive.read("anim.bin")

    def test_explicit_registry_covers_all_new_sources_without_directory_wildcards(self):
        sources = extra_sources()
        self.assertEqual(len(sources), 173)
        self.assertEqual(len(set(sources.values())), 173)
        self.assertEqual(len(HANDDRAWN_PACKS), 33)
        for directory, count in (("pets_hd", 110), ("buildings_hd", 42), ("ui_myth", 8), ("camp_fx", 13)):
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

    def test_painted_runtime_clocks_do_not_retime_legacy_authoring(self):
        self.assertEqual(catalog.timing("pigman")["run"], (18, 30))
        self.assertEqual(catalog.timing("pigman")["idle"], (50, 30))
        self.assertEqual(catalog.runtime_timing("pigman")["run"], (16, 30))
        self.assertEqual(catalog.runtime_timing("pigman")["idle"], (24, 30))
        catalog.verify(catalog.directions())


if __name__ == "__main__":
    unittest.main()
