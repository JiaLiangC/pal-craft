"""Validate the shipped companion banks, independently of the animation encoder."""

import argparse
from collections import Counter
import json
from math import hypot, inf, isfinite
from pathlib import Path
from struct import Struct, error as StructError
import sys
from zipfile import BadZipFile, ZipFile
from zlib import error as CompressionError

if __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from art_pipeline import MANIFESTS
from build_pets import HANDDRAWN_PACKS, WIDTH, appearances, atlas_pixels
from build_world import ROOT, ident
from dxt5 import validate_ktex
from petanim import catalog
from petanim.compiler import ATTACHMENTS
from petanim.metrics import Sample, polar, reversals
from petanim.support import contact_names


FILES = ("anim.bin", "build.bin", "atlas-0.tex")
UINT = Struct("<I")
BUILD = Struct("<4sIII")
SYMBOL = Struct("<II")
SPRITE = Struct("<II4fII")
VERTEX = Struct("<6f")
ANIM = Struct("<4s5I")
CLIP = Struct("<BIfI")
FRAME = Struct("<4fII")
ELEMENT = Struct("<III7f")
BODY = ident("body")
TOOL = ident("slot_tool")
CARGO = {ident("slot_cargo"), ident("slot_cargo_half")}
IMPACT = ident("slot_impact")
CHARGE = ident("slot_charge")
PERMANENT = {ident(slot) for slot in ATTACHMENTS}
RESERVED = {ident(name): name for name in (*ATTACHMENTS, "body", "slot_tool",
            "slot_cargo", "slot_cargo_half", "slot_impact", "slot_charge")}


class Reader:
    def __init__(self, data):
        self.data = memoryview(data)
        self.offset = 0

    def take(self, fmt):
        values = fmt.unpack_from(self.data, self.offset)
        self.offset += fmt.size
        return values

    def block(self, length):
        start = self.offset
        self.offset += length
        if self.offset > len(self.data):
            raise ValueError(f"truncated block at byte {start}, expected {length} bytes")
        return self.data[start:self.offset]

    def string(self):
        text = bytes(self.block(self.take(UINT)[0])).decode("utf-8")
        if not text or "\x00" in text:
            raise ValueError(f"invalid identifier at byte {self.offset}")
        return text

    def names(self, expected):
        table = {}
        previous = -1
        for _ in range(self.take(UINT)[0]):
            key, = self.take(UINT)
            name = self.string()
            if key <= previous or key != ident(name):
                raise ValueError(f"invalid or unsorted name table entry {name!r}")
            previous = key
            table[key] = name
        if table.keys() != expected:
            raise ValueError(f"name table disagrees with references: {table.keys() ^ expected}")
        if self.offset != len(self.data):
            raise ValueError(f"trailing data at byte {self.offset}")
        return table


def read_build(data, name):
    reader = Reader(data)
    magic, version, count, frames = reader.take(BUILD)
    if (magic, version) != (b"BILD", 6) or reader.string() != name:
        raise ValueError("wrong BILD header or bank name")
    if reader.take(UINT)[0] != 1 or reader.string() != "atlas-0.tex":
        raise ValueError("expected one atlas: atlas-0.tex")
    symbols, meshes = {}, []
    previous = -1
    vertices = 0
    for _ in range(count):
        key, length = reader.take(SYMBOL)
        if key <= previous or not length:
            raise ValueError(f"empty or unsorted BILD symbol {key:#x}")
        previous = key
        sprites = symbols[key] = []
        for index in range(length):
            number, duration, cx, cy, w, h, offset, size = reader.take(SPRITE)
            if (number, duration, offset) != (index, 1, vertices) or not size or size % 6:
                raise ValueError(f"invalid BILD index or mesh range for {key:#x}[{index}]")
            if cx or cy or not (0 < w <= 8192 and 0 < h <= 8192):
                raise ValueError(f"invalid BILD sprite rectangle for {key:#x}[{index}]")
            sprites.append((w, h))
            meshes.append((w, h, size))
            vertices += size
    if len(meshes) != frames or reader.take(UINT)[0] != vertices:
        raise ValueError("BILD frame or vertex count mismatch")
    for w, h, size in meshes:
        for _ in range(size//6):
            quad = list(VERTEX.iter_unpack(reader.block(6*VERTEX.size)))
            for x, y, z, u, v, sheet in quad:
                if not (abs(x) <= w/2 and abs(y) <= h/2 and 0 <= u <= 1 and 0 <= v <= 1
                        and z == sheet == 0):
                    raise ValueError(f"BILD vertex outside sprite or atlas near byte {reader.offset}")
            tl, tr, bl, tr2, br, bl2 = quad
            if not (tr == tr2 and bl == bl2 and tl[0] == bl[0] < tr[0] == br[0]
                    and tl[1] == tr[1] < bl[1] == br[1] and tl[3] == bl[3] < tr[3] == br[3]
                    and tl[4] == tr[4] > bl[4] == br[4]):
                raise ValueError(f"malformed BILD quad near byte {reader.offset}")
    names = reader.names(symbols.keys())
    missing = (PERMANENT | {BODY}) - names.keys()
    if missing:
        raise ValueError(f"missing BILD symbols: {sorted(RESERVED[k] for k in missing)}")
    return symbols, names


def relative_matrix(row, body):
    """Inverse(body) @ joint: whole-card translations and squash don't count."""
    a, b, c, d, x, y = body[3:9]
    e, f, g, h, u, v = row[3:9]
    det = a*d - b*c
    u, v = u-x, v-y
    return ((d*e-c*f)/det, (a*f-b*e)/det, (d*g-c*h)/det, (a*h-b*g)/det,
            (d*u-c*v)/det, (a*v-b*u)/det)


class Motion:
    def __init__(self, clip):
        self.clip = clip
        self.required = 2 if clip in ("walk", "run", "attack") else 0
        self.initial = {}
        self.moving = set()
        self.poses = []
        self.angles = []

    def check_idle(self, kind, names):
        """Test shipped transforms, including quantisation and the closing edge."""
        feet = {ident(n) for n in contact_names(kind)}
        previous = None
        samples = []
        scale = WIDTH[kind]/480
        for i, row in enumerate(self.poses):
            planted = {element for element in row if element[0] in feet}
            if previous is not None and planted != previous:
                raise ValueError(f"idle: moving foot on frame {i}")
            previous = planted
            rotations = {}
            for k,_,*m in row:
                angle, det = polar(m)
                rotations[names[k]] = angle, det>0
                # The encoder rounds each basis component to 1/2048.
                if k == BODY and abs(hypot(*m[2:4])-scale) > .04*scale + .5*2**.5/2048:
                    raise ValueError(f"idle: breath out of bounds on frame {i}")
            samples.append(Sample(rotations, {}, None, None, None))
        for part, count in reversals(samples).items():
            if count is None or count > 4:
                raise ValueError(f"idle: {part} angular velocity reversals={count}")

    def sample(self, joints):
        # Exclude drawing order and slots: an animated hat isn't a moving pet.
        self.poses.append(tuple(sorted(row[:2] + row[3:9] for row in joints.values())))
        if len(self.moving) >= self.required:
            return
        for key, row in joints.items():
            if key != BODY and key not in self.moving:
                pose = relative_matrix(row, joints[BODY])
                start = self.initial.setdefault(key, pose)
                if any(abs(a-b) > tolerance for a, b, tolerance in
                       zip(start, pose, (.001, .001, .001, .001, .2, .2))):
                    self.moving.add(key)

    def finish(self):
        if self.angles and self.clip not in {"hit","death","sleep_pre","sleep_pst","slide_in","slide_out"}:
            self.turns(self.angles[0])
        if len(self.moving) < self.required:
            raise ValueError(f"{self.clip}: only {len(self.moving)} joints move relative to body")
        if len(self.poses) > 1 and all(p == self.poses[0] for p in self.poses[1:]):
            raise ValueError(f"{self.clip}: static pose throughout clip")
        return self.poses[0], self.poses[len(self.poses)//2], self.poses[-1]

    def turns(self, current):
        if self.angles:
            prev = self.angles[-1]
            for name,(angle,det) in current.items():
                if name in prev:
                    before,sign = prev[name]
                    if sign*det<0:
                        raise ValueError(f"{self.clip}: {name} changes parity at sample {len(self.angles)}")
                    change = abs((angle-before+180)%360-180)
                    if change >= 65:
                        raise ValueError(f"{self.clip}: {name} jumps {change:.1f} degrees "
                                         f"at sample {len(self.angles)}")
        self.angles.append(current)


def read_frame(reader, symbols, slots, bindings, motion, required):
    x, y, w, h, events, n = reader.take(FRAME)
    if events or not 1 <= n <= 32 or not (w > 0 and h > 0):
        raise ValueError(f"invalid frame bounds, event count or element count ({n})")
    left = top = inf
    right = bottom = -left
    layers, joints, angles = set(), {}, {}
    previous = -6
    for row in ELEMENT.iter_unpack(reader.block(n*ELEMENT.size)):
        key, index, layer, a, b, c, d, tx, ty, z = row
        if key not in symbols or index >= len(symbols[key]):
            raise ValueError(f"unknown symbol or image index {key:#x}[{index}]")
        if layer in layers or not (-5 <= z < 5 and previous < z):
            raise ValueError(f"duplicate layer or invalid depth at {layer:#x}")
        previous = z
        if not (isfinite(tx) and isfinite(ty) and 1e-9 < abs(a*d-b*c) < inf):
            raise ValueError(f"singular or non-finite transform at {key:#x}")
        layers.add(layer)
        # Rotation of the polar factor, not a single basis vector skewed by a
        # flexible spine. Rotating decals and projected trails are not limbs.
        if key not in slots or key == TOOL:
            # A fixed reflection is valid for a back view; a change of parity
            # in the middle of the same piece's motion is not.
            angles[key] = polar((a,b,c,d,tx,ty))
        # Alternate tool symbols may share a layer; a given symbol cannot
        # switch layers halfway through a clip or between facing masks.
        if bindings.setdefault(key, layer) != layer:
            raise ValueError(f"inconsistent layer for {RESERVED.get(key, hex(key))}")
        if key not in slots and layer not in slots:
            joints[key] = row
        elif (layer in PERMANENT or layer in (IMPACT, CHARGE)) and key != layer:
            raise ValueError(f"attachment {RESERVED[layer]} uses wrong symbol {key:#x}")
        sw, sh = symbols[key][index]
        dx = (abs(a)*sw + abs(c)*sh) * .5
        dy = (abs(b)*sw + abs(d)*sh) * .5
        left, right = min(left, tx-dx), max(right, tx+dx)
        top, bottom = min(top, ty-dy), max(bottom, ty+dy)
    # The compiler may round outwards to the next 1/8 unit. Also tolerate
    # conversion of its double precision bounds and transforms to float32.
    padding = (left - (x-w*.5), top - (y-h*.5), x+w*.5-right, y+h*.5-bottom)
    if not all(-.001 <= delta <= .126 for delta in padding):
        raise ValueError(f"ANIM bounds disagree with transformed BILD sprites: {padding}")
    if BODY not in joints:
        raise ValueError("missing body")
    if not required <= layers:
        raise ValueError(f"missing layers: {sorted(RESERVED[k] for k in required-layers)}")
    motion.sample(joints)
    motion.turns(angles)
    return n, layers


def read_anim(data, name, kind, masks, symbols, names):
    reader = Reader(data)
    magic, version, elements, frames, events, clips = reader.take(ANIM)
    schedule = catalog.timing(kind)
    expected = {(action, mask) for action in schedule for mask in masks}
    if (magic, version, events) != (b"ANIM", 4, 0) or clips != len(expected):
        raise ValueError("invalid ANIM header or clip count")
    bank = ident(name)
    bindings = {}
    slots = {k for k, v in names.items() if v.startswith("slot_")}
    slots.update(RESERVED.keys() - {BODY})
    total_frames = total_elements = peak = 0
    states = {mask: {} for mask in masks}
    for _ in range(clips):
        clip = reader.string()
        mask, key, fps, count = reader.take(CLIP)
        if ((clip, mask) not in expected or key != bank or (count, fps) != schedule[clip]):
            raise ValueError(f"unexpected or duplicate clip {clip}/{mask} ({count} frames at {fps} fps)")
        expected.remove((clip, mask))
        required = PERMANENT
        if kind == "pigman" and clip == "chop":
            required = required | {TOOL}
        if kind == "beefalo" and clip in ("idle", "walk", "run", "haul"):
            required = required | CARGO
        dodge = kind == "butterfly" and clip == "attack"
        impact = not dodge and (clip == "attack" or clip in catalog.SPELLS or clip in catalog.EXTRAS)
        motion = Motion(clip)
        for i in range(count):
            try:
                n, layers = read_frame(reader, symbols, slots, bindings, motion, required)
                if i == count//2 and impact and IMPACT not in layers:
                    raise ValueError("missing slot_impact at contact")
                if dodge and (IMPACT in layers or CHARGE in layers):
                    raise ValueError("butterfly dodge must not strike")
                if clip in catalog.SPELLS and i == catalog.MARKERS[0][0] and CHARGE not in layers:
                    raise ValueError("missing slot_charge during windup")
            except (ValueError, StructError) as error:
                raise ValueError(f"{clip}/{mask}[{i}]: {error}") from error
            total_elements += n
            peak = max(peak, n)
        total_frames += count
        if clip == "idle":
            motion.check_idle(kind,names)
        states[mask][clip] = motion.finish()
    if expected or total_frames != frames or total_elements != elements:
        raise ValueError("ANIM totals or facing masks disagree with the clip table")
    refs = {bank, *bindings, *bindings.values()}
    table = reader.names(refs)
    if table[bank] != name or any(table[key] != names[key] for key in refs & names.keys()):
        raise ValueError("ANIM names disagree with bank or BILD")
    for mask, clips_by_name in states.items():
        idle, sleep, death = (clips_by_name[k] for k in ("idle", "sleep_loop", "death"))
        if idle == sleep or death[-1] in (death[0], idle[0], sleep[0]):
            raise ValueError(f"facing {mask}: idle, sleep and death must be distinct")
    return clips, frames, elements, peak


def expected_banks():
    # Use the approved manifest IDs rather than inferring evolutions from the
    # directory under test: a deleted bank must not shrink the expected set.
    ids = {item["id"] for filename in MANIFESTS
           for item in json.loads((ROOT / "tools/art" / filename).read_text(encoding="utf-8"))["items"]}
    return {name: kind for kind, _, name in appearances(ids)}


def run(root=ROOT):
    directory = Path(root) / "anim"
    expected = expected_banks()
    actual = {path.stem for path in directory.glob("pc_buddy_*.zip")}
    if actual != expected.keys():
        raise ValueError(f"{directory}: missing {sorted(expected.keys()-actual)}, "
                         f"unexpected {sorted(actual-expected.keys())}")
    directions = catalog.directions()
    catalog.verify(directions)
    groups = {}
    packed, raw = Counter(), Counter()
    archives = clips = frames = elements = peak = 0
    for name, kind in expected.items():
        path = directory / (name + ".zip")
        try:
            with ZipFile(path) as archive:
                if sorted(archive.namelist()) != sorted(FILES):
                    raise ValueError(f"expected exactly {FILES}")
                for entry in archive.infolist():
                    if not 0 < entry.file_size <= 16*1024*1024:
                        raise ValueError(f"empty or excessive member {entry.filename}")
                    packed[entry.filename] += entry.compress_size
                    raw[entry.filename] += entry.file_size
                # Reading each complete member also checks its ZIP CRC.
                width, height, _ = validate_ktex(archive.read("atlas-0.tex"))[0]
                if width * height > (2048 * 2048 if name in HANDDRAWN_PACKS else atlas_pixels(kind)):
                    raise ValueError(f"atlas exceeds {kind} budget: {width}x{height}")
                symbols, names = read_build(archive.read("build.bin"), name)
                if name == "pc_buddy_" + kind:
                    # Palette symbols also serve legacy variants. Their base
                    # authoring rig remains the contract after painted migration.
                    from pose_preview import prepare
                    groups[kind] = prepare(kind).rig.parts
                if name in HANDDRAWN_PACKS:
                    from asset_contracts import read_painted
                    nc, nf, ne, high = read_painted(archive.read("anim.bin"), name, symbols, names)
                else:
                    # Unmigrated variants keep the original articulated facings.
                    masks = catalog.FACING[catalog.author(kind).facings(kind)].values()
                    nc, nf, ne, high = read_anim(archive.read("anim.bin"), name, kind,
                                                masks, symbols, names)
        except (BadZipFile, CompressionError, StructError, ValueError, RuntimeError, OSError) as error:
            raise ValueError(f"{path}: {error}") from error
        archives += path.stat().st_size
        clips += nc
        frames += nf
        elements += ne
        peak = max(peak, high)
    # Native species retain their legacy palette metadata, but ship no old banks.
    from pose_preview import prepare
    for kind in catalog.NATIVE_HOUNDS:
        groups[kind] = prepare(kind).rig.parts
    skin = Path(root) / "scripts/palcraft/motion_skin.lua"
    if not skin.is_file() or skin.read_text() != catalog.render_skin(groups):
        raise ValueError("Skin symbol list out of sync; rebuild with tools/art_pipeline.py")
    print(f"Pet banks: {len(expected)} ZIPs, {clips:,} clips, {frames:,} frames, "
          f"{elements:,} elements, peak {peak}/32 per frame")
    print(f"Bytes: {archives:,} on disk; {sum(packed.values()):,} packed / "
          f"{sum(raw.values()):,} unpacked")
    for filename in FILES:
        print(f"  {filename}: {packed[filename]:,} / {raw[filename]:,}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="directory containing anim/")
    try:
        run(parser.parse_args().root)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
