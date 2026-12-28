"""Binary, deterministic and negative-contract tests for native signatures."""
from pathlib import Path
from shutil import copyfile
from struct import pack, pack_into, unpack_from
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_sig_anims as sig
from petanim import catalog


class SignaturePacks(unittest.TestCase):
    def test_shipped_binary_contract_and_deterministic_rebuild(self):
        report = sig.validate_sig_anims(sig.ROOT)
        self.assertEqual({name: row["clip"] for name, row in report.items()},
                         {"pc_sig_pigman": "sig_cleave", "pc_sig_beefalo": "sig_charge"})
        for name in report:
            self.assertNotIn(name, sig.asset_lua())
        with TemporaryDirectory(prefix="pc-sig-build-") as folder:
            output = Path(folder)
            sig.build(sig.ROOT, output)
            for name, row in report.items():
                self.assertEqual((row["fps"], row["frames"], row["facings"]), (40, 32, 2))
                path = Path("anim")/(name+".zip")
                self.assertEqual((output/path).read_bytes(), (sig.ROOT/path).read_bytes())

    def test_signatures_are_unchanged_hand_drawn_whole_body_cels(self):
        for pack, bank in sig.SIG_PACKS.items():
            symbols, names, _, base = sig.target(sig.ROOT, bank)
            with ZipFile(sig.ROOT/"anim"/(pack+".zip")) as archive:
                clips = sig.read_animation(archive.read("anim.bin"), bank, symbols, names)
            kind = bank.removeprefix("pc_buddy_")
            spec = catalog.SIGNATURES[kind]
            self.assertEqual(clips, [clip for clip in base if clip[0] == spec["clip"]])
            self.assertEqual(len(clips), 1)
            _, mask, fps, poses = clips[0]
            self.assertEqual((mask, fps, len(poses)), (5, 40, 32))
            self.assertEqual(len({tuple(p) for p in poses}), 16)
            indices = []
            for pose in poses:
                parts = {s for s,_,_,_ in pose}
                self.assertTrue({"body", "slot_impact", "slot_charge"} <= parts)
                self.assertNotIn("head", parts)
                body, = [row for row in pose if row[0] == "body"]
                indices.append(body[1])
                # The painted feet may be registered per cel; never flip, shear or rotate.
                for _, _, _, (a,b,c,d,_,_) in pose:
                    self.assertGreater(a, 0)
                    self.assertEqual((b,c,d), (0,0,a))
            self.assertEqual(len(set(indices)), 16)
            self.assertEqual(indices, sorted(indices))
            impact = next(i for i, action in spec["markers"] if action == "impact")
            self.assertNotEqual(indices[impact-1], indices[impact])
            self.assertEqual(indices[impact:impact+3], [indices[impact]]*3)

    def test_catalog_stays_in_sync_without_expanding_locomotion_banks(self):
        catalog.verify(catalog.directions())
        for kind, spec in catalog.SIGNATURES.items():
            self.assertNotIn(spec["clip"], catalog.timing(kind))
            self.assertEqual(catalog.timing(kind)["run"][1], 30)
            self.assertEqual(spec["markers"][1], (14 if kind == "lightninggoat" else 13 if spec["frames"] == 28 else 16, "impact"))

    def test_integration_adapter_preserves_strict_legacy_and_fx_validation(self):
        atlases, bundles = sig.validate_assets(sig.ROOT)
        self.assertEqual(len(atlases), 5)
        self.assertCountEqual(bundles, (sig.ROOT/"anim").glob("pc_*.zip"))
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

    def test_refuses_missing_or_incompatible_painted_source_before_writing(self):
        for bank in sig.SIG_PACKS.values():
            kind = bank.removeprefix("pc_buddy_")
            name = catalog.SIGNATURES[kind]["clip"].encode("ascii")
            for field, message in (("name", "missing embedded"), ("mask", "facings"), ("fps", "FPS")):
                with self.subTest(kind=kind, field=field), TemporaryDirectory() as folder:
                    root = Path(folder)
                    self.stage(root)
                    path = root/"anim"/(bank+".zip")
                    with ZipFile(path) as archive:
                        files = {key: archive.read(key) for key in archive.namelist()}
                    data = bytearray(files["anim.bin"])
                    start = data.index(pack("<I", len(name))+name) + 4
                    if field == "name":
                        data[start] = ord("x")
                    elif field == "mask":
                        data[start+len(name)] = 8
                    else:
                        pack_into("<f", data, start+len(name)+5, 30)
                    files["anim.bin"] = data
                    with ZipFile(path, "w") as archive:
                        for key, payload in files.items():
                            archive.writestr(key, payload)
                    output = root/"out"
                    with self.assertRaisesRegex(ValueError, message):
                        sig.compile_pack(root, output, kind)
                    self.assertFalse(output.exists())
                    with self.assertRaisesRegex(ValueError, message):
                        sig.validate_sig_anims(root)

    def test_matching_clock_does_not_allow_a_cutout_or_a_static_sprite(self):
        _, _, _, base = sig.target(sig.ROOT, "pc_buddy_pigman")
        name, mask, fps, poses = next(c for c in base if c[0] == "sig_cleave")
        cutout = [*poses[0], ("head", 0, "head", (1, 0, 0, 1, 0, 0))]
        with self.assertRaisesRegex(ValueError, "whole-body"):
            sig._embedded("pigman", [(name, mask, fps, [cutout] + poses[1:])])
        with self.assertRaisesRegex(ValueError, "16 painted"):
            sig._embedded("pigman", [(name, mask, fps, [poses[0]]*len(poses))])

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
            def rename(data):
                end = 28 + unpack_from("<I", data, 24)[0]
                data[24:end] = pack("<I", 6) + b"attack"
            self.mutate(root, rename)
            with self.assertRaisesRegex(ValueError, "collides"): sig.validate_sig_anims(root)


if __name__ == "__main__":
    unittest.main()
