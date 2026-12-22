"""Published companion inputs must survive builds without synthesis or missing-bank fallbacks."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_pets
import build_world
from art_pipeline import companion_banks
from petanim import catalog
from pose_preview import prepare, views_for


class BankInputs(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / "anim"
        self.source.mkdir()
        self.stage = self.root / "stage"
        self.roster = companion_banks()
        self.banks = {name for _, _, name in self.roster}
        for name in self.banks | build_world.HANDDRAWN_PACKS.keys():
            (self.source / (name + ".zip")).write_bytes(name.encode())
        for module in (build_world, build_pets):
            override = patch.object(module, "ROOT", self.root)
            override.start()
            self.addCleanup(override.stop)

    def test_copy_every_published_appearance_and_fixed_base(self):
        self.assertEqual(len(self.roster), len(self.banks))
        self.assertEqual(len(build_pets.HANDDRAWN_PACKS), 26)
        self.assertEqual(len(self.banks - build_pets.HANDDRAWN_PACKS.keys()), 53)
        self.assertEqual(len(build_world.HANDDRAWN_PACKS), 16)
        build_pets.stage_banks(self.roster, self.stage)
        build_world.build(self.stage)
        self.assertEqual({p.name: p.read_bytes() for p in (self.stage/"anim").iterdir()},
                         {p.name: p.read_bytes() for p in self.source.iterdir()})

    def test_preflight_a_missing_frozen_variant_before_any_copy(self):
        (self.source/"pc_buddy_pigman_moon_pig.zip").unlink()
        with self.assertRaisesRegex(ValueError, "pc_buddy_pigman_moon_pig.*version control"):
            build_pets.stage_banks(self.roster, self.stage)
        self.assertFalse(self.stage.exists())

    def test_empty_sources_refer_to_their_own_compilers(self):
        (self.source/"pc_buddy_pigman.zip").write_bytes(b"")
        (self.source/"pc_dark_terminal_lv5.zip").write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "build_handdrawn_pet.py"):
            build_pets.stage_banks(self.roster, self.stage)
        with self.assertRaisesRegex(ValueError, "build_camp_anims.py"):
            build_world.build(self.stage)
        self.assertFalse(self.stage.exists())

    def test_no_in_place_writes_or_staging_collisions(self):
        with patch.object(build_world, "copyfile", side_effect=AssertionError("overwriting source")):
            build_pets.stage_banks(self.roster, self.root)
            build_world.build(self.root)
        folder = self.stage/"anim"
        folder.mkdir(parents=True)
        protected = folder/"pc_buddy_pigman_shiny.zip"
        protected.write_bytes(b"other build")
        with self.assertRaisesRegex(ValueError, "overwrite"):
            build_pets.stage_banks(self.roster, self.stage)
        self.assertEqual(list(folder.iterdir()), [protected])
        self.assertEqual(protected.read_bytes(), b"other build")

    def test_catalog_and_view_contracts(self):
        catalog.verify(catalog.directions())
        self.assertTrue(set(catalog.SPELLS).isdisjoint(catalog.timing("butterfly")))
        self.assertEqual(views_for("pigman"), catalog.FACING[2])
        self.assertEqual(views_for("pet_pigman_shiny"), catalog.FACING[4])
        self.assertEqual(views_for("pet_shadow_monkey_shiny"), catalog.FACING[6])
        with self.assertRaises(ValueError):
            prepare("hound", directory=self.source)
        with self.assertRaises(ValueError):
            prepare("pigman", view="front", directory=self.source)


if __name__ == "__main__":
    unittest.main()
