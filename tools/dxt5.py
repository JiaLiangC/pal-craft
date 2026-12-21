"""Klei 2D KTEX writer and reference BC3 codec for premultiplied pixels."""
import ctypes
from functools import cache
from hashlib import sha256
import os
from pathlib import Path
import platform
import shutil
import stat
from struct import pack, unpack_from
import subprocess
import sys
import sysconfig
import tempfile
from zipfile import ZipFile

from PIL import Image

ANIMATION_COUNT = 147


@cache
def _native():
    gcc = shutil.which("gcc")
    if not gcc or not hasattr(os, "getuid"):
        return None
    source = Path(__file__).with_suffix(".c")
    directory = Path(tempfile.gettempdir()) / f"palcraft-dxt5-{os.getuid()}"
    directory.mkdir(mode=0o700, exist_ok=True)
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise PermissionError(f"Unsafe compiler cache: {directory}")
    abi = (sysconfig.get_platform(), platform.machine(), ctypes.sizeof(ctypes.c_void_p))
    digest = sha256(source.read_bytes() + repr(abi).encode()).hexdigest()
    library = directory / (digest + ".so")
    try:
        if not library.exists():
            with tempfile.TemporaryDirectory(dir=directory) as temp:
                pending = Path(temp) / library.name
                subprocess.run([gcc, "-std=c99", "-O3", "-shared", "-fPIC", source, "-o", pending],
                               check=True)
                pending.replace(library)
        encode = ctypes.CDLL(str(library)).encode_bc3
    except (subprocess.SubprocessError, OSError) as error:
        print(f"Warning: native BC3 unavailable ({error}); using Python encoder", file=sys.stderr)
        return None
    encode.argtypes = (ctypes.c_char_p, ctypes.c_int, ctypes.c_int, ctypes.c_void_p)
    encode.restype = None
    return encode


def _alphas(a, b):
    steps = 7 if a > b else 5
    middle = [((steps - k) * a + k * b) // steps for k in range(1, steps)]
    return [a, b] + middle + ([] if a > b else [0, 255])


def _rgb565(rgb):
    r, g, b = ((v * n + 127) // 255 for v, n in zip(rgb, (31, 63, 31)))
    return (r << 11) | (g << 5) | b


def _expand(c):
    r, g, b = c >> 11, (c >> 5) & 63, c & 31
    return (r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2)


def _colors(c0, c1):
    a, b = _expand(c0), _expand(c1)
    return [a, b, tuple((2*x+y)//3 for x, y in zip(a, b)),
            tuple((x+2*y)//3 for x, y in zip(a, b))]


def _fit_colors(pixels, transparent):
    visible = [p for i, p in enumerate(pixels) if not transparent & (1 << i)]
    channels = list(zip(*visible))[:3]
    lo, hi = list(map(min, channels)), list(map(max, channels))
    if not transparent:
        axis = max(range(3), key=lambda j: hi[j] - lo[j])
        total = sum(channels[axis])
        centered = [len(visible) * v - total for v in channels[axis]]
        for j, channel in enumerate(channels):
            if sum(x*y for x, y in zip(centered, channel)) < 0:
                lo[j], hi[j] = hi[j], lo[j]

    best = float("inf")
    for _ in range(3):
        c0, c1 = sorted((_rgb565(hi), 0 if transparent else _rgb565(lo)), reverse=True)
        if c0 == c1:
            c0, c1 = (c0, c0 - 1) if c0 else (1, 0)
        table = _colors(c0, c1)
        error = bits = aa = ab = bb = 0
        ax, bx = [0]*3, [0]*3
        for i, (r, g, b, _) in enumerate(pixels):
            if transparent & (1 << i):
                bits |= 1 << (2*i)
                continue
            distance, index = min(((r-x)**2 + (g-y)**2 + (b-z)**2, k)
                                  for k, (x, y, z) in enumerate(table))
            bits |= index << (2*i)
            error += distance
            a = (3, 0, 2, 1)[index]
            weight = 3 - a
            aa += a*a
            ab += a*weight
            bb += weight*weight
            for j, value in enumerate((r, g, b)):
                ax[j] += 3*a*value
                bx[j] += 3*weight*value
        if error >= best:
            break
        best, result = error, pack("<HHI", c0, c1, bits)
        if not error:
            break
        if transparent:
            if not aa:
                break
            hi = [min(255, (v + aa//2)//aa) for v in ax]
            continue
        det = aa*bb - ab*ab
        if not det:
            break
        for j in range(3):
            hi[j] = min(255, max(0, (bb*ax[j] - ab*bx[j] + det//2)//det))
            lo[j] = min(255, max(0, (aa*bx[j] - ab*ax[j] + det//2)//det))
    return result


def _block(pixels):
    alpha = [p[3] for p in pixels]
    a, b = max(alpha), min(alpha)
    if not a:
        return bytes(16)
    if a == 255 and b == 0:
        middle = [v for v in alpha if 0 < v < 255]
        if middle:
            a, b = min(middle), max(middle)
    table = _alphas(a, b)
    bits = transparent = 0
    for i, v in enumerate(alpha):
        index = min(range(8), key=lambda k: abs(v - table[k]))
        bits |= index << (3*i)
        if not table[index]:
            transparent |= 1 << i
    return bytes((a, b)) + bits.to_bytes(6, "little") + _fit_colors(pixels, transparent)


def _encode_level(image):
    w, h = image.size
    native = _native()
    if native:
        out = ctypes.create_string_buffer(((w + 3)//4) * ((h + 3)//4) * 16)
        native(image.tobytes(), w, h, out)
        return out.raw
    pixels = image.load()
    out = bytearray()
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            out.extend(_block([pixels[min(x+i%4, w-1), min(y+i//4, h-1)] for i in range(16)]))
    return bytes(out)


def encode_ktex(image):
    if any(n < 1 or n > 8192 or n & (n - 1) for n in image.size):
        raise ValueError(f"KTEX dimensions must be powers of two <= 8192: {image.size}")
    count = max(image.size).bit_length()
    flags = (0x3fff << 18) | (count << 13) | (1 << 9) | (2 << 4)
    header = bytearray(pack("<4sI", b"KTEX", flags))
    payload = bytearray()
    level = image if image.mode == "RGBa" else image.convert("RGBA").convert("RGBa")
    for i in range(count):
        if i:
            level = level.resize(tuple(max(1, n >> 1) for n in level.size), Image.Resampling.BOX)
        w, h = level.size
        data = _encode_level(level.transpose(Image.Transpose.FLIP_TOP_BOTTOM))
        header.extend(pack("<HHHI", w, h, ((w + 3)//4)*16, len(data)))
        payload.extend(data)
    return bytes(header + payload)


ktex_dxt5 = encode_ktex


def validate_ktex(data, name="KTEX"):
    """Check the entire table and return (width, height, byte offset) per mip."""
    if len(data) < 18 or data[:4] != b"KTEX":
        raise ValueError(f"{name}: missing KTEX header")
    flags, w, h = unpack_from("<IHH", data, 4)
    count = max(w, h).bit_length()
    if any(n < 1 or n > 8192 or n & (n - 1) for n in (w, h)):
        raise ValueError(f"{name}: invalid base size {w}x{h}")
    offset = 8 + count * 10
    if flags != (0xfffc0220 | count << 13) or len(data) < offset:
        raise ValueError(f"{name}: invalid DXT5 flags or incomplete table")
    levels = []
    for i in range(count):
        pitch = (w + 3)//4 * 16
        size = pitch * ((h + 3)//4)
        if unpack_from("<HHHI", data, 8 + 10*i) != (w, h, pitch, size):
            raise ValueError(f"{name}: invalid mip {i}")
        levels.append((w, h, offset))
        offset += size
        w, h = max(1, w//2), max(1, h//2)
    if offset != len(data):
        raise ValueError(f"{name}: expected {offset} bytes, got {len(data)}")
    return levels


def validate_assets(root, extra_atlases=()):
    atlases = ("inventoryimages/pc_items", "pc_forge", "ui/pc_bosses", "ui/pc_portraits") + tuple(extra_atlases)
    images = root / "images"
    expected = {images / (base + ext) for base in atlases for ext in (".tex", ".xml")}
    actual = {p for p in images.rglob("*") if p.suffix.lower() in (".tex", ".xml")}
    if actual != expected:
        raise ValueError(f"Unexpected or missing atlas files: {sorted(actual ^ expected)}")
    for base in atlases:
        path = images / (base + ".tex")
        validate_ktex(path.read_bytes(), path)
    anim = root / "anim"
    bundles = sorted(p for p in anim.glob("pc_*.zip") if p.is_file())
    unexpected = {p for p in anim.rglob("*") if not p.is_dir()} - set(bundles)
    if unexpected:
        raise ValueError(f"Unexpected animation files: {sorted(unexpected)}")
    if len(bundles) != ANIMATION_COUNT:
        raise ValueError(f"Expected {ANIMATION_COUNT} animation bundles, got {len(bundles)}")
    for path in bundles:
        with ZipFile(path) as archive:
            if sorted(archive.namelist()) != ["anim.bin", "atlas-0.tex", "build.bin"]:
                raise ValueError(f"{path}: invalid animation ZIP members: {archive.namelist()}")
            validate_ktex(archive.read("atlas-0.tex"), path)
    return atlases, bundles


def decode_ktex(data, mip=0):
    """Return top-down RGBa pixels without unpremultiplying compressed colors."""
    w, h, offset = validate_ktex(data)[mip]
    image = Image.new("RGBa", (w, h))
    pixels = image.load()
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            a, b, indices, c0, c1, colors = unpack_from("<BB6sHHI", data, offset)
            alpha = int.from_bytes(indices, "little")
            ap, cp = _alphas(a, b), _colors(c0, c1)
            for i in range(16):
                u, v = x + i%4, y + i//4
                if u < w and v < h:
                    pixels[u, h-1-v] = cp[(colors >> (2*i)) & 3] + (ap[(alpha >> (3*i)) & 7],)
            offset += 16
    return image
