"""Original 40 FPS cutout performances injected into the six flagship banks.

The shipped native bank is the bind contract: no inferred symbol names, artwork
loading, texture baking, or changes to locomotion. Existing Pal-Craft key poses
provide the joint/weapon geometry; new timing, compression and recoil curves
give each signature its own windup, impact hold and recovery.
"""
import argparse
from math import floor, isfinite
from pathlib import Path
from struct import error as StructError
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZipFile

from build_world import ROOT, ident
from check_pet_banks import ANIM, CLIP, ELEMENT, FRAME, Reader, read_build
from petanim.catalog import FACING, SIGNATURES, author
from petanim.compiler import quantize
from petanim.core import compose, joint, smooth
from petanim.encoder import encode

SIG_PACKS = {"pc_sig_"+kind: "pc_buddy_"+kind
             for kind in ("pigman", "hound", "firehound", "icehound", "frostfirehound", "beefalo")}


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


def target(root, bank):
    with ZipFile(Path(root)/"anim"/(bank+".zip")) as archive:
        symbols, names = read_build(archive.read("build.bin"), bank)
        clips = read_animation(archive.read("anim.bin"), bank, symbols, names)
    dimensions = {names[k]: [tuple(round(v) for v in size) for size in sizes] for k,sizes in symbols.items()}
    return symbols, names, dimensions, clips


def curve(frame, knots):
    for (a, u), (b, v) in zip(knots, knots[1:]):
        if frame <= b:
            return u+(v-u)*smooth((frame-a)/(b-a))
    return knots[-1][1]


def blend(poses, at):
    left = min(len(poses)-1, max(0, floor(at)))
    right, t = min(len(poses)-1, left+1), at-left
    a, b = poses[left], poses[right]
    other = {(s,i,l): m for s,i,l,m in (b if t < .5 else a)}
    rows = []
    for s,i,l,m in (a if t < .5 else b):
        n = other.get((s,i,l), m)
        if t >= .5: m, n = n, m
        matrix = tuple(u+(v-u)*t for u,v in zip(m,n))
        rows.append((s,i,l,matrix))
    return rows


def signature(kind, source, mask):
    spec = SIGNATURES[kind]
    wind, hit, recover = (n for n,_ in spec["markers"])
    count, old = spec["frames"], len(source)
    # Asymmetric timing: slow gathering, fast contact, one held impact exposure,
    # then a longer release. All six source banks stay entirely untouched.
    timing = ((0,0), (wind,(old-1)*.27), (hit-4,(old-1)*.39),
              (hit,old//2), (hit+1,old//2), (recover,(old-1)*.79), (count-1,old-1))
    poses = []
    for frame in range(count):
        coil = curve(frame, ((0,0),(wind,1),(hit-3,.8),(hit,0),(count-1,0)))
        drive = curve(frame, ((0,0),(hit-3,0),(hit,1),(hit+2,.8),(recover,0),(count-1,0)))
        settle = curve(frame, ((0,0),(hit+2,0),(recover,1),(count-1,0)))
        if kind == "pigman":
            sx, sy, lift, advance, tilt = 1+.065*coil-.035*drive, 1-.16*coil+.12*drive, -3*drive+3*settle, -6*coil+12*drive, -3*coil+3*drive
        elif kind == "beefalo":
            sx, sy, lift, advance, tilt = 1+.07*drive, 1-.11*coil-.055*settle, -4*drive+5*settle, -8*coil+18*drive, -2*coil+4*drive
        else:
            sx, sy, lift, advance, tilt = 1+.11*drive-.035*coil, 1-.17*coil+.045*drive-.06*settle, -15*drive+3*settle, -8*coil+25*drive, -4*coil+5*drive
        side = mask == FACING[author(kind).facings(kind)]["side"]
        front = mask == FACING[author(kind).facings(kind)].get("front")
        whole = joint((0,0), advance if side else 0,
                      lift+(0 if side else (.27 if front else -.27)*advance),
                      tilt if side else 0, sx, sy)
        pose = []
        for symbol, index, layer, matrix in blend(source, curve(frame, timing)):
            # Real bank transforms preserve attachment sockets and the full
            # axe arc, jaw snap or horn/head counter-rotation in every facing.
            pose.append((symbol,index,layer,quantize(*compose(whole,matrix))))
        poses.append(pose)
    return poses


def compile_pack(root, output, kind):
    bank, pack = "pc_buddy_"+kind, "pc_sig_"+kind
    _, _, dimensions, source = target(root, bank)
    spec = SIGNATURES[kind]
    clips = [clip for clip in source if clip[0] == spec["clip"]]
    if kind == "pigman" and not clips:
        raise ValueError("Build Pigman with tools/build_handdrawn_pet.py first")
    if clips:
        # Painted signatures are embedded; either load order must be identical.
        if len(clips) != 1 or clips[0][1] != 5:
            raise ValueError(f"{bank}: invalid embedded signature facings")
        from build_handdrawn_batch2 import archive_bytes
        from build_wave11b_sigs import animation_sections, assemble_animation
        with ZipFile(Path(root)/"anim"/(bank+".zip")) as archive:
            sections, names = animation_sections(archive.read("anim.bin"))
        payload = assemble_animation({spec["clip"]: sections[spec["clip"]]}, names)
        path = Path(output)/"anim"/(pack+".zip")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(archive_bytes([("anim.bin", payload)]))
        return
    clips = [(spec["clip"], mask, 40.0, signature(kind, poses, mask))
             for name,mask,_,poses in source if name == spec["source"]]
    if {mask for _,mask,_,_ in clips} != set(FACING[author(kind).facings(kind)].values()):
        raise ValueError(f"{bank}: missing source facings")
    return encode(pack, dimensions, clips, Path(output)/"anim"/(pack+".zip"),
                  package="anim_only", bank=bank, snap_bounds=True)


def asset_lua():
    return "-- Generated by tools/build_sig_anims.py. Incremental native ANIM packs.\nreturn {\n" + "".join(
        f'    "anim/{name}.zip",\n' for name in SIG_PACKS) + "}\n"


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
    with TemporaryDirectory(prefix="pc-sig-validate-") as staging:
        for pack, bank in SIG_PACKS.items():
            kind = bank.removeprefix("pc_buddy_")
            spec = SIGNATURES[kind]
            symbols, names, _, base = target(root, bank)
            path = root/"anim"/(pack+".zip")
            try:
                with ZipFile(path) as archive:
                    if archive.namelist() != ["anim.bin"]:
                        raise ValueError("anim_only must contain ONLY anim.bin")
                    clips = read_animation(archive.read("anim.bin"), bank, symbols, names)
                base_names = {name for name,_,_,_ in base}
                embedded = [c for c in base if c[0] == spec["clip"]]
                masks = {c[1] for c in embedded} if embedded else set(FACING[author(kind).facings(kind)].values())
                if len(clips) != len(masks) or {c[1] for c in clips} != masks:
                    raise ValueError("signature facings disagree with runtime bank")
                for clip,_,fps,poses in clips:
                    if clip != spec["clip"] and (clip in base_names or ident(clip) in {ident(n) for n in base_names}):
                        raise ValueError("signature collides with an existing clip")
                    if clip != spec["clip"] or fps != 40.0 or len(poses) != spec["frames"]:
                        raise ValueError("signature name/FPS/length mismatch")
                if embedded and clips != embedded:
                    raise ValueError("stale compatibility pack differs from embedded hand-drawn clip")
                compile_pack(root, staging, kind)
                if path.read_bytes() != (Path(staging)/"anim"/path.name).read_bytes():
                    raise ValueError("signature pack is stale or non-deterministic")
            except (BadZipFile, StructError, ValueError, OSError) as error:
                raise ValueError(f"{pack}: {error}") from error
            result[pack] = dict(bank=bank, clip=spec["clip"], fps=40.0, frames=spec["frames"],
                                facings=catalog_facings(masks), bytes=path.stat().st_size)
    if (root/"scripts/palcraft/sig_assets.lua").read_text() != asset_lua():
        raise ValueError("signature asset list is stale")
    return result


def validate_assets(root=ROOT):
    """Integration adapter for tests/assets.lua's existing FX/legacy validator.

    Only the six validated signatures leave the legacy view. Unexpected files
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
