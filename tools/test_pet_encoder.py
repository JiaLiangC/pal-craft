"""Read back synthetic companion banks. No game installation or source art needed."""
from pathlib import Path
from struct import calcsize, unpack_from
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from PIL import Image, ImageDraw

if __package__:
    from .build_world import ident
    from .dxt5 import decode_ktex, validate_ktex
    from .petanim.encoder import encode
else:
    from build_world import ident
    from dxt5 import decode_ktex, validate_ktex
    from petanim.encoder import encode


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def read(self, fmt):
        result = unpack_from("<" + fmt, self.data, self.pos)
        self.pos += calcsize("<" + fmt)
        return result

    def string(self):
        size, = self.read("I")
        return self.read(f"{size}s")[0].decode()

    def table(self):
        count, = self.read("I")
        return [(self.read("I")[0], self.string()) for _ in range(count)]


class PetEncoderTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name, "anim", "pc_buddy_test.zip")
        red = Image.new("RGBA", (6, 4), "red")
        green = Image.new("RGBA", (4, 6), "lime")
        self.images = {"body": [red, green], "ear": [red.copy()]}
        self.front = ("ear", 0, "top", (0, -1, 2, 0, 10, 1))
        self.back = ("body", 1, "base", (-1, .5, 1, 1, -1, -3))
        self.clips = [("idle", 5, 12, [[self.front, self.back], [self.front]]),
                      ("idle", 2, 24, [[self.back]])]

    def compile(self, **kwargs):
        return encode(self.path.stem, self.images, self.clips, self.path, **kwargs)

    def test_anim_layout(self):
        stats = self.compile()
        self.assertEqual([stats[k] for k in ("symbols", "clips", "frames", "elements", "max_elements")],
                         [2, 2, 3, 4, 2])
        with ZipFile(self.path) as archive:
            self.assertEqual(archive.namelist(), ["anim.bin", "build.bin", "atlas-0.tex"])
            a = Reader(archive.read("anim.bin"))
        self.assertEqual(a.read("4s5I"), (b"ANIM", 4, 4, 3, 0, 2))
        bounds = iter([(4, -1.5, 20, 11), (10, 1, 8, 6), (-1, -3, 10, 8)])
        for clip, facing, fps, frames in self.clips:
            self.assertEqual(a.string(), clip)
            self.assertEqual(a.read("BIfI"), (facing, ident(self.path.stem), fps, len(frames)))
            for frame in frames:
                self.assertEqual(a.read("4fII"), (*next(bounds), 0, len(frame)))
                for i, (symbol, index, layer, matrix) in enumerate(frame):
                    self.assertEqual(a.read("3I7f"), (ident(symbol), index, ident(layer),
                                                      *matrix, -5 if i == 0 else 0))
        self.assertCountEqual(a.table(), [(ident(k), k) for k in
                                          (self.path.stem, "ear", "body", "top", "base")])
        self.assertEqual(a.pos, len(a.data))

    def test_build_layout(self):
        stats = self.compile()
        self.assertEqual(stats["sprites"], 2)
        self.assertEqual(stats["sprite_pixels"], 48)
        self.assertEqual(stats["padded_pixels"], 192)
        with ZipFile(self.path) as archive:
            b = Reader(archive.read("build.bin"))
            tex = archive.read("atlas-0.tex")
        self.assertEqual(validate_ktex(tex)[0][:2], (stats["width"], stats["height"]))
        sheet = decode_ktex(tex)
        self.assertEqual(b.read("4sIII"), (b"BILD", 6, 2, 3))
        self.assertEqual(b.string(), self.path.stem)
        self.assertEqual(b.read("I"), (1,))
        self.assertEqual(b.string(), "atlas-0.tex")
        images = []
        for name in sorted(self.images, key=ident):
            self.assertEqual(b.read("II"), (ident(name), len(self.images[name])))
            for i, im in enumerate(self.images[name]):
                self.assertEqual(b.read("2I4f2I"), (i, 1, 0, 0, *im.size, 6*len(images), 6))
                images.append(im)
        self.assertEqual(b.read("I"), (18,))
        positions = set()
        for im in images:
            vertices = [b.read("6f") for _ in range(6)]
            x, y = vertices[0][3]*sheet.width, (1-vertices[0][4])*sheet.height
            positions.add((x, y))
            self.assertEqual((x % 4, y % 4), (2, 2))
            w, h = im.size
            for vertex, (u, v) in zip(vertices, ((0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1))):
                self.assertEqual(vertex, ((u-.5)*w, (v-.5)*h, 0, (x+u*w)/sheet.width,
                                          1-(y+v*h)/sheet.height, 0))
            tile = sheet.crop((x-2, y-2, x+w+2, y+h+2))
            expected = Image.new("RGBA", tile.size)
            expected.paste(im, (2, 2))
            self.assertEqual(tile.tobytes(), expected.tobytes())
        self.assertEqual(len(positions), 2)
        self.assertCountEqual(b.table(), [(ident(k), k) for k in self.images])
        self.assertEqual(b.pos, len(b.data))

    def test_tight_packing_and_shapes(self):
        # Exact 32x32 block-aligned fit. Identical bytes with different dimensions
        # must not be deduplicated into a single stretched sprite.
        self.images = {"body": [Image.new("RGBA", (28, 12), "red"),
                                Image.new("RGBA", (12, 12), "lime")],
                       "ear": [Image.new("RGBA", (12, 12), "blue")]}
        stats = self.compile()
        self.assertEqual((stats["width"], stats["height"], stats["free_pixels"]), (32, 32, 0))
        self.path = self.path.with_name("shapes.zip")
        self.images["ear"] = [Image.new("RGBA", (12, 28), "red")]
        self.assertEqual(self.compile()["sprites"], 3)

    def test_determinism_and_resolution(self):
        self.compile()
        with self.assertRaises(FileExistsError):
            self.compile()
        first = self.path.read_bytes()
        self.path = self.path.parent / "again" / self.path.name
        self.images = dict(reversed(self.images.items()))
        self.compile()
        self.assertEqual(self.path.read_bytes(), first)
        with ZipFile(self.path) as archive:
            anim = archive.read("anim.bin")
        self.path = self.path.parent / "small" / self.path.name
        self.assertEqual(self.compile(texture_scale=.5)["sprite_pixels"], 12)
        with ZipFile(self.path) as archive:
            self.assertEqual(archive.read("anim.bin"), anim)
            b = Reader(archive.read("build.bin"))
        b.read("4sIII")
        b.string()
        b.read("I")
        b.string()
        b.read("II")
        self.assertEqual(b.read("2I4f2I"), (0, 1, 0, 0, 6, 4, 0, 6))

    def test_element_budget(self):
        self.clips = [("run", 255, 30, [[self.front] * 32])]
        self.assertEqual(self.compile()["max_elements"], 32)
        self.clips[0][3][0].append(self.back)
        with self.assertRaisesRegex(ValueError, "33"):
            self.compile()

    def test_sparse_quads_preserve_ink_without_overdraw(self):
        self.clips = [("idle", 255, 12, [[self.front]])]
        for w, h in [(64, 128), (128, 64)]:
            im = Image.new("RGBA", (w, h))
            ImageDraw.Draw(im).line([(0, 0), (w-1, h-1)], "white", 4)
            self.images = {"ear": [im]}
            self.path = self.path.with_name(f"diagonal_{w}.zip")
            stats = self.compile()
            self.assertLess(stats["draw_pixels"], stats["sprite_pixels"] // 2)
            self.assertEqual(stats["max_elements"], 1)
            with ZipFile(self.path) as archive:
                b = Reader(archive.read("build.bin"))
            b.read("4sIII")
            b.string()
            b.read("I")
            b.string()
            b.read("II")
            self.assertEqual(b.read("II4fII"), (0, 1, 0, 0, w, h, 0, stats["vertices"]))
            n, = b.read("I")
            self.assertTrue(6 < n <= 48 and n % 6 == 0)
            covered = set()
            for _ in range(n // 6):
                quad = [b.read("6f") for _ in range(6)]
                x1, y1 = quad[0][:2]
                x2, y2 = quad[4][:2]
                for y in range(int(y1+h/2), int(y2+h/2)):
                    for x in range(int(x1+w/2), int(x2+w/2)):
                        self.assertNotIn((x, y), covered)
                        covered.add((x, y))
            ink = {(x, y) for x in range(w) for y in range(h) if im.getpixel((x, y))[3]}
            self.assertTrue(ink <= covered)
            self.assertEqual(len(covered), stats["draw_pixels"])

    def test_reject_bad_inputs_without_writing(self):
        for scale in (0, -1, float("nan"), float("inf"), 2048):
            with self.subTest(scale=scale), self.assertRaises(ValueError):
                self.compile(texture_scale=scale)
        for clips in ([], [None], [("run", 1, 12)], [("run", 1, 12, [None])]):
            self.clips = clips
            with self.subTest(clips=clips), self.assertRaises(ValueError):
                self.compile()
        for mask, fps, frames in [(0, 12, [[self.front]]), (256, 12, [[self.front]]),
                                  (1, 0, [[self.front]]), (1, 12, []), (1, 12, [[]])]:
            self.clips = [("run", mask, fps, frames)]
            with self.subTest(mask=mask, fps=fps, frames=frames), self.assertRaises(ValueError):
                self.compile()
        self.clips = [("idle", mask, 12, [[self.front]]) for mask in (5, 4)]
        with self.assertRaisesRegex(ValueError, "overlapping"):
            self.compile()
        for element in [None, self.front[:3], (*self.front[:3], None),
                        ("none", *self.front[1:]), ("ear", -1, *self.front[2:]),
                        ("ear", 1, *self.front[2:]), (*self.front[:3], (0, 1)),
                        (*self.front[:3], (1, 0, 0, 1, float("nan"), 0))]:
            self.clips = [("run", 1, 12, [[element]])]
            with self.subTest(element=element), self.assertRaises(ValueError):
                self.compile()
        self.clips = [("run", 1, 12, [[self.front]])]
        for variants in ([], [Image.new("RGBA", (2, 2))], [Image.new("RGB", (2, 2))]):
            self.images["ear"] = variants
            with self.subTest(images=variants), self.assertRaises(ValueError):
                self.compile()
        self.assertFalse(self.path.exists())


if __name__ == "__main__":
    unittest.main()
