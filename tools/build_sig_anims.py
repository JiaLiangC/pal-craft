"""Extract compatibility ANIM packs from hand-drawn Pigman and Beefalo clips."""
import argparse
from math import isfinite
from pathlib import Path
from struct import error as StructError
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZipFile

from build_world import ROOT, ident, symbols as name_table
from check_pet_banks import ANIM, CLIP, ELEMENT, FRAME, Reader, read_build
from petanim.catalog import FACING, SIGNATURES

SIG_PACKS = {"pc_sig_"+kind: "pc_buddy_"+kind for kind in ("pigman", "beefalo")}


def catalog_facings(masks):
    for count, facings in FACING.items():
        if set(facings.values()) == masks:
            return count
    raise ValueError("unknown signature facing masks")


def read_animation(data, bank, symbols, build_names):
    """Decode and check native tracks, independently of the encoder's writer."""
    reader = Reader(data)
    magic, version, elements, frames, events, count = reader.take(ANIM)
    if (magic, version) != (b"ANIM", 4) or events or not 1 <= count <= 1000:
        raise ValueError("invalid ANIM v4 header")
    result, refs, seen = [], {ident(bank)}, set()
    nf = ne = 0
    for _ in range(count):
        name = reader.string()
        mask, key, fps, length = reader.take(CLIP)
        if key != ident(bank) or not mask or not isfinite(fps) or fps <= 0 or not length:
            raise ValueError("invalid bank, facing, FPS or clip length")
        if any(n == name and m & mask for n, m in seen):
            raise ValueError("duplicate/overlapping clip facing")
        seen.add((name, mask))
        poses = []
        for _ in range(length):
            x, y, w, h, ev, n = reader.take(FRAME)
            if ev or not 1 <= n <= 32 or not all(map(isfinite, (x,y,w,h))) or min(w,h) <= 0:
                raise ValueError("invalid frame bounds/events/elements")
            pose, layers = [], set()
            depth = -6
            for row in ELEMENT.iter_unpack(reader.block(n*ELEMENT.size)):
                symbol, index, layer, a,b,c,d,tx,ty,z = row
                if symbol not in symbols or not 0 <= index < len(symbols[symbol]):
                    raise ValueError("unknown symbol or out-of-range frame index")
                if layer in layers or not -5 <= z < 5 or z <= depth:
                    raise ValueError("invalid layer/depth")
                if not all(map(isfinite, row[3:])) or abs(a*d-b*c) < 1e-9:
                    raise ValueError("non-finite or singular transform")
                sw, sh = symbols[symbol][index]
                dx, dy = (abs(a)*sw+abs(c)*sh)/2, (abs(b)*sw+abs(d)*sh)/2
                if abs(tx-x)+dx > w/2+.002 or abs(ty-y)+dy > h/2+.002:
                    raise ValueError("sprite outside native bounding box")
                layers.add(layer)
                depth = z
                refs.update((symbol, layer))
                pose.append((symbol, index, layer, (a,b,c,d,tx,ty)))
            poses.append(pose)
            ne += n
        nf += length
        result.append((name, mask, fps, poses))
    if (ne, nf) != (elements, frames):
        raise ValueError("ANIM totals disagree with tracks")
    names = reader.names(refs)
    if names[ident(bank)] != bank or any(names[k] != build_names[k] for k in refs & build_names.keys()):
        raise ValueError("ANIM names disagree with target BILD")
    return [(name, mask, fps, [[(names[k], i, names[layer], m) for k,i,layer,m in pose]
                             for pose in poses]) for name,mask,fps,poses in result]


def _read_bank(root, bank):
    try:
        with ZipFile(Path(root)/"anim"/(bank+".zip")) as archive:
            symbols, names = read_build(archive.read("build.bin"), bank)
            data = archive.read("anim.bin")
        return symbols, names, data, read_animation(data, bank, symbols, names)
    except (BadZipFile, KeyError, StructError, ValueError, OSError) as error:
        raise ValueError(f"{bank}: invalid hand-drawn bank: {error}") from error


def target(root, bank):
    symbols, names, _, clips = _read_bank(root, bank)
    dimensions = {names[k]: [tuple(round(v) for v in size) for size in sizes] for k,sizes in symbols.items()}
    return symbols, names, dimensions, clips


def _embedded(kind, clips):
    spec = SIGNATURES[kind]
    matches = [clip for clip in clips if clip[0] == spec["clip"]]
    label = f"pc_buddy_{kind}/{spec['clip']}"
    if not matches:
        raise ValueError(f"{label}: missing embedded hand-drawn signature")
    if len(matches) != 1 or matches[0][1] != FACING[2]["side"]:
        raise ValueError(f"{label}: invalid embedded signature facings")
    _, _, fps, poses = matches[0]
    if fps != spec["fps"] or len(poses) != spec["frames"]:
        raise ValueError(f"{label}: embedded signature FPS/length mismatch")
    cels = set()
    for pose in poses:
        parts = {s for s, _, _, _ in pose}
        bodies = [index for s, index, _, _ in pose if s == "body"]
        if (len(bodies) != 1 or not {"slot_charge", "slot_impact"} <= parts
                or any(s not in {"body", "lid", "lids", "eyelids"} and not s.startswith("slot_")
                       for s in parts)):
            raise ValueError(f"{label}: expected a whole-body cel with signature slots")
        cels.add(bodies[0])
    if len(cels) != 16:
        raise ValueError(f"{label}: expected 16 painted cels")
    return matches[0]


def _extract(data, bank, embedded):
    from build_handdrawn_batch2 import archive_bytes
    from build_wave11b_sigs import animation_sections, assemble_animation

    # Keep bounds, layer depths and every held frame byte-identical to the source.
    clip, _, _, poses = embedded
    sections, _ = animation_sections(data)
    refs = {bank}
    for pose in poses:
        for symbol, _, layer, _ in pose:
            refs.update((symbol, layer))
    payload = assemble_animation({clip: sections[clip]}, name_table(sorted(refs, key=ident)))
    return archive_bytes([("anim.bin", payload)])


def compile_pack(root, output, kind):
    pack = "pc_sig_" + kind
    if pack not in SIG_PACKS:
        raise ValueError(f"{kind}: no hand-drawn compatibility pack")
    bank = SIG_PACKS[pack]
    _, _, data, source = _read_bank(root, bank)
    payload = _extract(data, bank, _embedded(kind, source))
    path = Path(output)/"anim"/(pack+".zip")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(payload)


def asset_lua():
    # The two archival banks are validated below, not mounted on the native bodies.
    return "-- Generated by tools/build_sig_anims.py. No live compatibility packs.\nreturn {}\n"


def build(root=ROOT, output=None):
    root, output = Path(root), Path(output or root)
    for bank in SIG_PACKS.values():
        kind = bank.removeprefix("pc_buddy_")
        compile_pack(root, output, kind)
    path = output/"scripts/palcraft/sig_assets.lua"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(asset_lua(), encoding="ascii")


def validate_sig_anims(root=ROOT):
    """Reject wrong banks, collisions, invalid sprites/bounds, and stale bytes."""
    root = Path(root)
    actual = {p.stem for p in (root/"anim").glob("pc_sig_*.zip")}
    if actual != SIG_PACKS.keys():
        raise ValueError("missing or unexpected signature pack")
    result = {}
    for pack, bank in SIG_PACKS.items():
        kind = bank.removeprefix("pc_buddy_")
        symbols, names, data, base = _read_bank(root, bank)
        embedded = _embedded(kind, base)
        expected, mask, fps, poses = embedded
        path = root/"anim"/(pack+".zip")
        try:
            with ZipFile(path) as archive:
                if archive.namelist() != ["anim.bin"]:
                    raise ValueError("anim_only must contain ONLY anim.bin")
                clips = read_animation(archive.read("anim.bin"), bank, symbols, names)
            if len(clips) != 1 or clips[0][1] != mask:
                raise ValueError("signature facings disagree with runtime bank")
            clip, _, rate, frames = clips[0]
            if clip != expected and ident(clip) in {ident(n) for n,_,_,_ in base}:
                raise ValueError("signature collides with an existing clip")
            if clip != expected or rate != fps or len(frames) != len(poses):
                raise ValueError("signature name/FPS/length mismatch")
            if clips[0] != embedded:
                raise ValueError("stale compatibility pack differs from embedded hand-drawn clip")
            if path.read_bytes() != _extract(data, bank, embedded):
                raise ValueError("signature pack is stale or non-deterministic")
        except (BadZipFile, StructError, ValueError, OSError) as error:
            raise ValueError(f"{pack}: {error}") from error
        result[pack] = dict(bank=bank, clip=expected, fps=fps, frames=len(poses),
                            facings=catalog_facings({mask}), bytes=path.stat().st_size)
    if (root/"scripts/palcraft/sig_assets.lua").read_text() != asset_lua():
        raise ValueError("signature asset list is stale")
    return result


def validate_assets(root=ROOT):
    """Validate the signature, FX and base archive registries separately.

    Only the validated compatibility packs leave this view. Unexpected files
    still reach its strict file/count checks; no validator thresholds change.
    """
    from build_fx import validate_assets as validate_existing
    root = Path(root)
    validate_sig_anims(root)
    with TemporaryDirectory(prefix="pc-sig-assets-") as folder:
        stage = Path(folder)
        (stage/"images").symlink_to((root/"images").resolve(), target_is_directory=True)
        (stage/"art_raw").symlink_to((root/"art_raw").resolve(), target_is_directory=True)
        (stage/"anim").mkdir()
        for path in (root/"anim").iterdir():
            if path.name not in {name+".zip" for name in SIG_PACKS}:
                (stage/"anim"/path.name).symlink_to(path.resolve(), target_is_directory=path.is_dir())
        atlases, bundles = validate_existing(stage)
        names = [p.name for p in bundles]
    return atlases, [root/"anim"/name for name in sorted(names+[name+".zip" for name in SIG_PACKS])]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="existing companion banks")
    parser.add_argument("--output", type=Path, help="new staging directory (build mode)")
    parser.add_argument("--check", action="store_true", help="validate shipped packs without writing")
    args = parser.parse_args()
    if args.check:
        for name, detail in validate_sig_anims(args.root).items(): print(name, detail)
    else:
        if not args.output: parser.error("build requires --output (never overwrites loaded assets)")
        build(args.root, args.output)
        print(f"Built {len(SIG_PACKS)} original native 40 FPS anim_only packs in {args.output}")


if __name__ == "__main__":
    main()
