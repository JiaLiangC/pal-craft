"""Synthetic BC3 checks. No source artwork is needed."""
import io
import math
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from PIL import Image

if __package__:
    from . import dxt5
else:
    import dxt5


def woodcut():
    image = Image.new("RGBA", (64, 32), (255, 0, 255, 0))
    for y in range(32):
        for x in range(64):
            edge = 1 - math.hypot((x-30)/27, (y-14)/12)
            alpha = min(255, round(edge * 12 * 255))
            if alpha > 0:
                ink = edge < .13 or (x + 2*y) % 15 < 2
                rgb = (29, 27, 24) if ink else (122+x, 100+y, 68+x//3)
                image.putpixel((x, y), (*rgb, alpha))
    return image


class DXT5Tests(unittest.TestCase):
    def test_woodcut(self):
        source = woodcut()
        data = dxt5.encode_ktex(source)
        self.assertEqual(data, dxt5.encode_ktex(source))
        with patch.object(dxt5.shutil, "which", return_value=None):
            dxt5._native.cache_clear()
            self.addCleanup(dxt5._native.cache_clear)
            self.assertEqual(data, dxt5.encode_ktex(source))
        self.assertEqual(data[:8], struct.pack("<4sI", b"KTEX", 0xfffce220))
        self.assertEqual(len(data), 78 + 2048 + 512 + 128 + 32 + 16*3)
        expected = source.convert("RGBa")
        for i, (w, h, offset) in enumerate(dxt5.validate_ktex(data)):
            if i:
                expected = expected.resize((w, h), Image.Resampling.BOX)
            decoded = dxt5.decode_ktex(data, i)
            self.assertEqual(decoded.size, (64 >> i, max(1, 32 >> i)))
            # Cross-check BC3 interpretation and row order with Pillow's decoder.
            raw = Image.frombytes("RGBA", (w, h), data[offset:], "bcn", 3)
            self.assertEqual(decoded.tobytes(), raw.transpose(Image.Transpose.FLIP_TOP_BOTTOM).tobytes())
            errors = []
            for original, pixel in zip(expected.getdata(), decoded.getdata()):
                if not original[3]:
                    self.assertEqual(pixel, (0, 0, 0, 0))
                else:
                    errors.extend((a-b)**2 for a, b in zip(original, pixel))
            rmse = math.sqrt(sum(errors)/len(errors))
            self.assertLess(rmse, 6 if i == 0 else 12, f"mip {i}")

    def test_white_on_transparent(self):
        source = Image.new("RGBA", (4, 4))
        source.putpixel((1, 1), (255,)*4)
        data = dxt5.encode_ktex(source)
        self.assertEqual(dxt5.decode_ktex(data).tobytes(), source.tobytes())
        c0, c1, indices = struct.unpack_from("<HHI", data, 38 + 8)
        self.assertEqual((c0, c1), (65535, 0))
        for i in range(16):
            if i != 9:  # White pixel in bottom-up order.
                self.assertEqual((indices >> (2*i)) & 3, 1)
        # Faint pixels can also round down to zero in the alpha palette.
        source.putpixel((1, 1), (255, 255, 255, 240))
        source.putpixel((0, 0), (255, 255, 255, 1))
        self.assertEqual(dxt5.decode_ktex(dxt5.encode_ktex(source)).getpixel((0, 0)), (0,)*4)

    def test_edges(self):
        # One bright sample must survive downsampling on a transparent background.
        image = Image.new("RGBA", (2, 2))
        image.putpixel((0, 0), (255, 255, 255, 255))
        data = dxt5.encode_ktex(image)
        self.assertEqual(dxt5.decode_ktex(data).getpixel((0, 0)), (255,)*4)
        tail = dxt5.decode_ktex(data, 1).getpixel((0, 0))
        self.assertEqual(tail[3], 64)
        self.assertTrue(all(abs(c-64) <= 4 for c in tail[:3]))
        solid = dxt5.encode_ktex(Image.new("RGBA", (4, 4), (255, 255, 255, 64)))
        self.assertEqual(data[-16:], solid[38:54])
        image = Image.new("RGBA", (4, 4), (255, 100, 0, 0))
        self.assertEqual(dxt5.encode_ktex(image)[38:], bytes(48))
        for x, a in enumerate((0, 31, 201, 255)):
            image.putpixel((x, 3), (100, 70, 12, a))
        data = dxt5.encode_ktex(image)
        self.assertEqual(data[38:40], bytes((31, 201)))
        self.assertEqual(list(dxt5.decode_ktex(data).getchannel("a").getdata())[-4:], [0, 31, 201, 255])

    def test_tails(self):
        for size in ((1, 2), (2, 1), (2, 2), (1, 1)):
            image = Image.new("RGBA", size)
            image.putdata([(0, 0, 0, 25+i*70) for i in range(image.width*image.height)])
            data = dxt5.encode_ktex(image)
            w, h, start = dxt5.validate_ktex(data)[0]
            block = data[start:start+16]
            self.assertGreater(block[0], block[1] if w*h > 1 else 0)
            c0, c1 = struct.unpack_from("<HH", block, 8)
            self.assertGreater(c0, c1)
            padded = Image.frombytes("RGBA", (4, 4), block, "bcn", 3)
            for y in range(4):
                for x in range(4):
                    a = image.getpixel((min(x, w-1), max(0, h-1-y)))[3]
                    self.assertLessEqual(abs(a-padded.getpixel((x, y))[3]), 15)

    def test_reject_corruption(self):
        data = dxt5.encode_ktex(woodcut())
        for i in (0, 4, 5, 6, 7, 8, 10, 12, 14, 68, 70, 72, 74):
            damaged = bytearray(data)
            damaged[i] ^= 1
            with self.assertRaises(ValueError):
                dxt5.validate_ktex(damaged)
        for damaged in (data[:10], data[:-1], data + bytes(1)):
            with self.assertRaises(ValueError):
                dxt5.validate_ktex(damaged)


@unittest.skipUnless(hasattr(os, "getuid"), "Native cache requires POSIX")
class NativeTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name) / f"palcraft-dxt5-{os.getuid()}"
        for mock in (patch.object(dxt5.tempfile, "gettempdir", return_value=temp.name),
                     patch.object(dxt5.shutil, "which", return_value="gcc")):
            mock.start()
            self.addCleanup(mock.stop)
        dxt5._native.cache_clear()
        self.addCleanup(dxt5._native.cache_clear)

    def test_compile_and_load_failure(self):
        source = woodcut()
        with patch.object(dxt5, "_native", return_value=None):
            expected = dxt5.encode_ktex(source)

        def fake_compile(command, check):
            Path(command[-1]).touch()

        for failure in (subprocess.CalledProcessError(1, "gcc"), fake_compile):
            dxt5._native.cache_clear()
            with self.subTest(compile=failure), patch.object(dxt5.subprocess, "run", side_effect=failure), \
                    patch.object(dxt5.ctypes, "CDLL", side_effect=OSError("load failed")) as load, \
                    patch.object(sys, "stderr", new_callable=io.StringIO) as stderr:
                self.assertEqual(dxt5.encode_ktex(source), expected)
                self.assertEqual(load.call_count, int(failure is fake_compile))
                self.assertIn("using Python encoder", stderr.getvalue())

    def test_unsafe_cache(self):
        self.directory.mkdir()
        self.directory.chmod(0o755)
        with self.assertRaises(PermissionError):
            dxt5._native()


class InventoryTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.stage = Path(temp.name) / "stage"
        self.anim = self.stage / "anim"
        self.anim.mkdir(parents=True)
        self.tex = dxt5.encode_ktex(Image.new("RGBA", (1, 1)))
        for base in ("inventoryimages/pc_items", "pc_forge", "ui/pc_bosses", "ui/pc_portraits"):
            name = self.stage / "images" / base
            name.parent.mkdir(parents=True, exist_ok=True)
            name.with_suffix(".tex").write_bytes(self.tex)
            name.with_suffix(".xml").touch()
        self.bundle = self.anim / "pc_0.zip"
        self.write_bundle(self.tex)
        data = self.bundle.read_bytes()
        for i in range(1, dxt5.ANIMATION_COUNT):
            (self.anim / f"pc_{i}.zip").write_bytes(data)
        dxt5.validate_assets(self.stage)

    def write_bundle(self, tex, extra=None):
        with ZipFile(self.bundle, "w") as archive:
            archive.writestr("build.bin", b"build")
            archive.writestr("anim.bin", b"anim")
            archive.writestr("atlas-0.tex", tex)
            if extra:
                archive.writestr(extra, self.tex)

    def test_explicit_atlas_extension_keeps_legacy_and_modern_views_strict(self):
        base = self.stage / "images/ui/pc_myth_ui"
        with self.assertRaisesRegex(ValueError, "atlas files"):
            dxt5.validate_assets(self.stage, extra_atlases=("ui/pc_myth_ui",))
        base.with_suffix(".tex").write_bytes(self.tex)
        base.with_suffix(".xml").touch()
        with self.assertRaisesRegex(ValueError, "atlas files"):
            dxt5.validate_assets(self.stage)
        self.assertEqual(len(dxt5.validate_assets(self.stage, extra_atlases=("ui/pc_myth_ui",))[0]), 5)
        (self.stage / "images/ui/unknown.xml").touch()
        with self.assertRaisesRegex(ValueError, "atlas files"):
            dxt5.validate_assets(self.stage, extra_atlases=("ui/pc_myth_ui",))

    def test_loose_files(self):
        for name in ("extra.xml", "loose.tex", "nested/pc_stray.zip", "nested/other.txt"):
            path = self.anim / name
            path.parent.mkdir(exist_ok=True)
            path.touch()
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "Unexpected animation files"):
                dxt5.validate_assets(self.stage)
            path.unlink()

    def test_invalid_archives(self):
        for name in ("atlas-1.tex", "extra.xml", "atlas-0.tex"):
            if name == "atlas-0.tex":
                with self.assertWarnsRegex(UserWarning, "Duplicate name"):
                    self.write_bundle(self.tex, name)
            else:
                self.write_bundle(self.tex, name)
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "ZIP members"):
                dxt5.validate_assets(self.stage)
        rgba = struct.pack("<4sIHHHI", b"KTEX", 0xfffc2240, 1, 1, 4, 4) + bytes(4)
        self.write_bundle(rgba)
        with self.assertRaisesRegex(ValueError, "DXT5 flags"):
            dxt5.validate_assets(self.stage)

    def test_incremental_publish(self):
        with patch.object(sys, "path", [str(Path(__file__).resolve().parent), *sys.path]):
            from art_pipeline import publish
        output = self.stage.parent / "output"
        publish(self.stage, output)
        stale = output / "images/ui/pc_ui_atlas.tex"
        stale.write_bytes(self.tex)
        with self.assertRaisesRegex(ValueError, "pc_ui_atlas"):
            publish(self.stage, output)


if __name__ == "__main__":
    unittest.main()
