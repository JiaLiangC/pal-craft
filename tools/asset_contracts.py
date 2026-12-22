"""Explicit source and painted-bank contracts added after the original MVP."""
from importlib import import_module
import json
from pathlib import Path
from struct import pack, unpack
from zipfile import ZipFile

from build_world import ROOT, ident
from petanim.catalog import NATIVE_HOUNDS


def manifest(name):
    return json.loads((ROOT / "tools/art" / (name + ".json")).read_text())


def extra_sources():
    result = {item["id"]: item["out"] for item in manifest("pigman-handdrawn")["items"]}
    result["pigman_base_chop_fix"] = manifest("pigman-chop-repair")["approved"]["out"]
    for filename in ("flagship-handdrawn", *(f"batch{i}-handdrawn" for i in range(2, 7)),
                     "evolved-flagship-handdrawn"):
        data = manifest(filename)
        for kind, character in data["characters"].items():
            base = character.get("base", kind)
            if base in NATIVE_HOUNDS:
                raise ValueError(f"{filename}: {kind} uses a native skin, not whole-body cels")
            if base == "beefalo":
                actions = ("charge",) if kind == "beefalo" else ("sig_charge",)
            else:
                actions = ("walk", "skill", "states")
            prefix = "evo_" if filename == "evolved-flagship-handdrawn" else ""
            for action in actions:
                key = f"{prefix}{kind}_{action}"
                result[key] = f"pets_hd/{key}.png"
    for kind, spec in manifest("wave11b-signatures")["characters"].items():
        result[kind + "_sig"] = spec["out"]
    camp = manifest("camp-anims")
    for kind in camp["buildings"]:
        for suffix in ("reference", "painted"):
            key = f"{kind}_{suffix}"
            result[key] = f"buildings_hd/{key}.png"
    for name in camp["native_packs"]:
        result[name + "_registered"] = f"buildings_hd/{name}_registered.png"
    for item in manifest("ui-myth-crests")["items"]:
        result[item["id"]] = "ui_myth/" + Path(item["out"]).name
    for name in (*manifest("camp-fx")["clips"], "droplet"):
        result["camp_fx_" + name] = "camp_fx/" + name + ".png"
    return result


def native_skins():
    from build_beefalo_skin import SKINS as beefalo
    from build_hound_skins import SKINS as hounds
    return {name: "beefalo_build" for name in beefalo} | {name: row[0] for name, row in hounds.items()}


def companion_skins():
    """Registered custom BILD plates, separate from geometry-preserving overrides."""
    from native_catalog import ACTIVE_SKINS, costumes
    return {name: kind for kind in ACTIVE_SKINS for name, _ in costumes(kind)}


def validate_companion_assets(root):
    """Audit frame addresses, not identical game meshes: our BILD geometry is custom."""
    from build_handdrawn_pet import CHOP_HOLDS, held
    from build_sig_anims import read_animation
    from build_wave11b_sigs import animation_sections, assemble_animation
    from dxt5 import validate_ktex
    from native_catalog import INSERT_BANKS, sockets
    from native_inserts import CHOP_SOURCES, CHOP_SYMBOL
    from vanilla_skin import Build

    directory = Path(root) / "anim"
    result, inserts = {}, {}
    for name, kind in companion_skins().items():
        with ZipFile(directory / (name+".zip")) as archive:
            build = Build(archive.read("build.bin"))
            expected = ["atlas-0.tex"] + (["atlas-1.tex"] if name in CHOP_SOURCES else [])
            if (build.name != name or build.atlases != expected or
                    sorted(archive.namelist()) != sorted(["build.bin", *expected])):
                raise ValueError(f"{name}: invalid build-only plate")
            for atlas in expected:
                validate_ktex(archive.read(atlas), atlas)
        source = sockets(kind)
        if not build.frames or (CHOP_SYMBOL in build.frames) != (name in CHOP_SOURCES):
            raise ValueError(f"{name}: missing body or inappropriate chop symbol")
        for symbol, rows in build.frames.items():
            if symbol == CHOP_SYMBOL:
                if [r[:2] for r in rows] != [(i,1) for i in range(16)]:
                    raise ValueError(f"{name}: invalid chop cel range")
                inserts[CHOP_SOURCES[name][1]] = [(r[4], r[5]) for r in rows]
            else:
                addresses = {r[:2] for r in source.frames.get(symbol, ())}
                if not rows or any(r[:2] not in addresses for r in rows):
                    raise ValueError(f"{name}: unknown symbol or hold for {symbol}")
            page = 1 if symbol == CHOP_SYMBOL else 0
            for row in rows:
                vertices = build.vertices[row[6]:row[6]+row[7]]
                if not vertices or any(not (0 <= u <= 1 and 0 <= v <= 1 and z == page)
                                       for *_, u, v, z in vertices):
                    raise ValueError(f"{name}/{symbol}: invalid UV or atlas page")
        result[name] = ["build_only"]
    name = INSERT_BANKS["pigman"]
    with ZipFile(directory / (name+".zip")) as archive:
        if archive.namelist() != ["anim.bin"]:
            raise ValueError(f"{name}: expected a single ANIM payload")
        sections, table = animation_sections(archive.read("anim.bin"))
    if sections.keys() != inserts.keys():
        raise ValueError(f"{name}: missing or unexpected action")
    symbol = ident(CHOP_SYMBOL)
    for clip, dimensions in inserts.items():
        payload = assemble_animation({clip: sections[clip]}, table)
        track, = read_animation(payload, "pigman", {symbol: dimensions}, {symbol: CHOP_SYMBOL})
        if track[:3] != (clip, 5, 30) or len(track[3]) != 30:
            raise ValueError(f"{name}/{clip}: wrong direction, rate or length")
        for pose, index in zip(track[3], held(range(16), CHOP_HOLDS), strict=True):
            if len(pose) != 1 or pose[0][:3] != (CHOP_SYMBOL, index, CHOP_SYMBOL):
                raise ValueError(f"{name}/{clip}: altered order, layer or cel")
    result[name] = sorted(inserts)
    return result


def validate_native_skin(root, name):
    """Validate every geometry byte against the shipped native source BILD."""
    from vanilla_skin import Build, DEFAULT_DST, validate
    source = native_skins()[name]
    with ZipFile(DEFAULT_DST / "data/anim" / (source+".zip")) as original:
        build = Build(original.read("build.bin"))
    return validate((root / "anim" / (name+".zip")).read_bytes(), name, build)[0]


def validate_beefalo_skin(root):
    from build_beefalo_skin import SKINS
    return sum(validate_native_skin(root, name) for name in SKINS)


def validate_native_cargo(root):
    from vanilla_skin import cargo_bytes
    raw = (root / "anim/pc_prop_cargo_logs.zip").read_bytes()
    if cargo_bytes(raw) != raw:
        raise ValueError("Missing or altered native Beefalo full/half cargo aliases")
    return True


def validate_camp_ambient(root):
    """Validate original PNG alpha steps and every shipped native camp frame."""
    from build_camp_fx import BANK, STEPS, build, inspect, inspect_runtime, source, tracks
    from PIL import Image
    from contextlib import redirect_stdout
    from io import StringIO
    data = manifest("camp-fx")
    images = {}
    entries = {name: item["size"] for name, item in data["clips"].items()} | {"droplet": [8, 10]}
    for name, (w, h) in entries.items():
        with Image.open(root / "art_raw/camp_fx" / (name + ".png")) as sheet:
            if sheet.mode != "RGBA" or sheet.size != (w*4, h*4):
                raise ValueError(f"{name}: invalid camp source format/size")
            cels = [sheet.crop((i%4*w, i//4*h, (i%4+1)*w, (i//4+1)*h)) for i in range(STEPS)]
        original = source(name, (w, h))
        for i, cel in enumerate(cels):
            expected = original.copy()
            expected.putalpha(original.getchannel("A").point([round(a*i/15) for a in range(256)]))
            if cel.tobytes() != expected.tobytes():
                raise ValueError(f"{name}: altered original or alpha step {i}")
        images[name] = cels
    expected, slots, shape, cells = build(images, tracks(data))
    raw = (root / "anim" / (BANK + ".zip")).read_bytes()
    if raw != expected:
        raise ValueError("Camp archive differs from deterministic source build")
    with redirect_stdout(StringIO()):
        clips, _ = inspect(raw, data, slots, shape, cells)
        inspect_runtime(clips)
    return clips


def painted_tracks(name):
    from build_pets import HANDDRAWN_PACKS
    compiler = HANDDRAWN_PACKS[name].removesuffix(".py")
    module = import_module(compiler)
    kind = name.removeprefix("pc_buddy_")
    if compiler == "build_beefalo_signatures":
        images, tracks, geometry, _ = module.source_tracks(name)
        return tracks, [cel.size for cel in geometry["body"]], set(images)
    if compiler == "build_handdrawn_pet":
        cels, groups, *_ = module.load_character("foreman" if kind.endswith("foreman") else "base")
        tracks, _ = module.tracks(cels, groups)
        return tracks, [cel.size for cel in cels], {"body", *module.SLOTS, *module.LEGACY}
    filename = ("evolved-flagship-handdrawn" if compiler.endswith("evolved_flagships") else
                compiler.removeprefix("build_handdrawn_") + "-handdrawn")
    data = manifest(filename)
    character = data["characters"][kind]
    cels, groups, *_ = module.load_character(kind, character if compiler.endswith("evolved_flagships") else data)
    args = (data["native_clips"] | character.get("special_clips", {}),) if compiler.endswith("batch5") else ()
    tracks, _, ratio, *_ = module.tracks(kind, cels, groups, character, *args)
    geometry = [(cel.width * ratio, cel.height * ratio) for cel in cels]
    return tracks, geometry, {"body", *module.SLOTS, *getattr(module, "LIDS", ())}


def read_painted(data, name, symbols, names):
    """Compare every native pose to approved cel exposures, without rebaking art."""
    from build_sig_anims import read_animation
    actual = read_animation(data, name, symbols, names)
    expected, geometry, expected_symbols = painted_tracks(name)
    if set(symbols) != {ident(symbol) for symbol in expected_symbols}:
        raise ValueError("missing or unexpected painted body/attachment symbols")
    if any(len(symbols[ident(symbol)]) != 1 for symbol in expected_symbols - {"body"}):
        raise ValueError("unexpected painted attachment frames")
    body = ident("body")
    kind = name.removeprefix("pc_buddy_")
    signatures = manifest("wave11b-signatures")["characters"]
    if kind in signatures:
        from build_handdrawn_flagship import held
        from build_wave11b_sigs import signature_cels, source_pack
        spec = signatures[kind]
        source_pack(kind, spec)  # Hashes ALL pre-existing native clip records.
        cels = signature_cels(kind, spec)
        template = next(poses[0] for clip, _, _, poses in expected if clip == "cast")
        idle = next(poses[0] for clip, _, _, poses in actual if clip == "idle")
        row = next(row for row in idle if row[0] == "body")
        baseline = row[3][5] + symbols[body][row[1]][1] / 2
        height = manifest(f"batch{spec['base_batch']}-handdrawn")["characters"][kind]["world_height"]
        ratio = height / cels[0].height
        for i, cel in enumerate(cels):
            want = unpack("<2f", pack("<2f", cel.width * ratio, cel.height * ratio))
            if tuple(symbols[body][41+i]) != want:
                raise ValueError("signature source geometry changed")
            geometry.append(want)
        frames = []
        for index in held(list(range(41, 57)), spec["holds"]):
            frames.append([(s, index if s == "body" else i, layer,
                            (1, 0, 0, 1, 0, baseline-cels[index-41].height*ratio/2) if s == "body" else m)
                           for s, i, layer, m in template])
        expected.append((spec["clip"], 5, 40, frames))
    if len(symbols[body]) != len(geometry):
        raise ValueError("missing or unexpected painted body cels")
    if any(tuple(actual_size) != unpack("<2f", pack("<2f", *expected_size))
           for actual_size, expected_size in zip(symbols[body], geometry, strict=True)):
        raise ValueError("painted source geometry changed")
    # Native records store float32 transforms, including intentional held cels.
    normalized = [(clip, facing, fps, [[(s, i, layer, unpack("<6f", pack("<6f", *m)))
                    for s, i, layer, m in pose] for pose in poses])
                  for clip, facing, fps, poses in expected]
    by_clip = lambda tracks: {(clip, mask): (fps, poses) for clip, mask, fps, poses in tracks}
    if by_clip(actual) != by_clip(normalized):
        mismatch = [clip for clip in by_clip(actual).keys() | by_clip(normalized).keys()
                    if by_clip(actual).get(clip) != by_clip(normalized).get(clip)]
        raise ValueError(f"painted exposure/pose/clock mismatch: {mismatch}")
    frames = sum(len(poses) for _, _, _, poses in actual)
    elements = sum(len(pose) for _, _, _, poses in actual for pose in poses)
    peak = max(len(pose) for _, _, _, poses in actual for pose in poses)
    return len(actual), frames, elements, peak


def validate_camp(root):
    from build_camp_anims import inspect_pack, make_frames
    from dxt5 import validate_ktex
    from contextlib import redirect_stdout
    from io import StringIO
    data = manifest("camp-anims")
    for kind, entry in data["buildings"].items():
        for name in entry["packs"]:
            with redirect_stdout(StringIO()):
                fixed, pieces, _, sequences, fps, *_ = make_frames(kind, entry, name, data["native_packs"][name])
            raw = (root / "anim" / (name + ".zip")).read_bytes()
            with ZipFile(root / "anim" / (name + ".zip")) as archive:
                shape = list(validate_ktex(archive.read("atlas-0.tex"), name)[0][:2])
            inspect_pack(raw, name, data["native_packs"][name], sequences, fps, shape)
    return set(data["native_packs"])
