"""Binary, deterministic and negative-contract tests for native signatures."""
from pathlib import Path
from shutil import copyfile
from struct import pack_into, unpack_from
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_sig_anims as sig
from petanim import catalog
from petanim.metrics import polar


class SignaturePacks(unittest.TestCase):
    def test_shipped_binary_contract_and_deterministic_rebuild(self):
        report = sig.validate_sig_anims(sig.ROOT)
        self.assertEqual(list(report), list(sig.SIG_PACKS))
        self.assertEqual(len(report), 6)
        for row in report.values():
            self.assertEqual(row["fps"], 40.0)
            self.assertEqual(row["frames"]/row["fps"], .7 if row["clip"] == "sig_pounce" else .8)

    def test_all_facings_use_real_sprites_and_articulated_poses(self):
        for pack, bank in sig.SIG_PACKS.items():
            symbols, names, _, base = sig.target(sig.ROOT, bank)
            with ZipFile(sig.ROOT/"anim"/(pack+".zip")) as archive:
                clips = sig.read_animation(archive.read("anim.bin"), bank, symbols, names)
            kind = bank.removeprefix("pc_buddy_")
            source = {mask: poses for name,mask,_,poses in base if name == catalog.SIGNATURES[kind]["source"]}
            for _, mask, fps, poses in clips:
                self.assertEqual(fps, 40.0)
                self.assertNotEqual(poses, source[mask])
                self.assertEqual(len({tuple(p) for p in poses}), 16)
                parts = {s for pose in poses for s,_,_,_ in pose}
                self.assertIn("body", parts)
                self.assertEqual(mask, 5)
                bodies = [next(row for row in pose if row[0] == "body") for pose in poses]
                self.assertEqual(len({row[1] for row in bodies}), 16)
                self.assertEqual(len({row[3][:4] for row in bodies}), 1)
                self.assertNotIn("head", parts)
                self.assertIn("slot_impact", parts)
                self.assertIn("slot_charge", parts)
                # Adjacent interpolated transforms retain parity and a smooth
                # angular arc; a flipped axe or collapsed bone cannot pass.
                previous = {}
                for pose in poses:
                    for s,_,_,m in pose:
                        angle, determinant = polar(m)
                        if s in previous:
                            a, sign = previous[s]
                            self.assertEqual(sign, determinant > 0, (pack,mask,s))
                            self.assertLess(abs((angle-a+180)%360-180), 65, (pack,mask,s))
                        previous[s] = angle, determinant > 0

    def test_catalog_stays_in_sync_without_expanding_locomotion_banks(self):
        catalog.verify(catalog.directions())
        for kind, spec in catalog.SIGNATURES.items():
            self.assertNotIn(spec["clip"], catalog.timing(kind))
            self.assertEqual(catalog.timing(kind)["run"][1], 30)
            self.assertEqual(spec["markers"][1], (14 if kind == "lightninggoat" else 13 if spec["frames"] == 28 else 16, "impact"))

    def test_integration_adapter_preserves_strict_legacy_and_fx_validation(self):
        atlases, bundles = sig.validate_assets(sig.ROOT)
        self.assertEqual(len(atlases), 5)
        self.assertEqual(len(bundles), 219)
        self.assertEqual({p.stem for p in bundles if p.stem.startswith("pc_sig_")}, sig.SIG_PACKS.keys())

    def stage(self, root):
        (root/"anim").mkdir()
        for pack, bank in sig.SIG_PACKS.items():
            for name in (pack,bank): copyfile(sig.ROOT/"anim"/(name+".zip"), root/"anim"/(name+".zip"))
        path = root/"scripts/palcraft/sig_assets.lua"
        path.parent.mkdir(parents=True)
        copyfile(sig.ROOT/"scripts/palcraft/sig_assets.lua", path)

    def mutate(self, root, change=None, extra=False):
        path = root/"anim/pc_sig_pigman.zip"
        with ZipFile(path) as archive: data = bytearray(archive.read("anim.bin"))
        if change: change(data)
        with ZipFile(path, "w") as archive:
            archive.writestr("anim.bin", data)
            if extra: archive.writestr("build.bin", b"unwanted")

    def test_rejects_bad_members_headers_fps_banks_bounds_indices_and_stale_bytes(self):
        # The first clip begins at byte 24, followed by length-prefixed name.
        def clip(data): return 28+unpack_from("<I", data,24)[0]
        def first_frame(data): return clip(data)+13
        def element(data): return first_frame(data)+24
        cases = [
            ("extra", None, True, "ONLY"),
            ("version", lambda d: pack_into("<I",d,4,5), False, "header"),
            ("fps", lambda d: pack_into("<f",d,clip(d)+5,30), False, "FPS"),
            ("bank", lambda d: pack_into("<I",d,clip(d)+1,123), False, "bank"),
            ("bounds", lambda d: pack_into("<f",d,first_frame(d)+8,.01), False, "bounding"),
            ("index", lambda d: pack_into("<I",d,element(d)+4,9999), False, "frame index"),
            ("symbol", lambda d: pack_into("<I",d,element(d),123), False, "symbol"),
            ("stale", lambda d: pack_into("<f",d,element(d)+12,unpack_from("<f",d,element(d)+12)[0]*1.0001), False, "stale"),
        ]
        for label, change, extra, message in cases:
            with self.subTest(label=label), TemporaryDirectory(prefix="pc-sig-test-") as folder:
                root = Path(folder)
                self.stage(root)
                self.mutate(root, change, extra)
                with self.assertRaisesRegex(ValueError, message): sig.validate_sig_anims(root)

    def test_rejects_collisions_before_determinism(self):
        with TemporaryDirectory(prefix="pc-sig-collision-") as folder:
            root = Path(folder)
            self.stage(root)
            path = root/"anim/pc_sig_pigman.zip"
            symbols, names, dimensions, base = sig.target(root, "pc_buddy_pigman")
            clips = [("attack", mask, 40.0, poses) for name,mask,_,poses in base if name == "attack"]
            path.unlink()
            sig.encode("pc_sig_pigman", dimensions, clips, path, package="anim_only", bank="pc_buddy_pigman")
            with self.assertRaisesRegex(ValueError, "collides"): sig.validate_sig_anims(root)


if __name__ == "__main__":
    unittest.main()
