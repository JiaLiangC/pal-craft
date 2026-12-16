"""Synthetic BC3 checks. No source artwork is needed."""
import math
import struct
import unittest
from unittest.mock import patch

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
                    self.assertEqual(pixel[3], 0)
                else:
                    errors.extend((a-b)**2 for a, b in zip(original, pixel))
            rmse = math.sqrt(sum(errors)/len(errors))
            self.assertLess(rmse, 6 if i == 0 else 12, f"mip {i}")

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


if __name__ == "__main__":
    unittest.main()
