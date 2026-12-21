"""Explicit source and painted-bank contracts added after the original MVP."""
from importlib import import_module
import json
from pathlib import Path
from struct import pack, unpack
from zipfile import ZipFile

from build_world import ROOT, ident


def manifest(name):
    return json.loads((ROOT / "tools/art" / (name + ".json")).read_text())


def extra_sources():
    result = {item["id"]: item["out"] for item in manifest("pigman-handdrawn")["items"]}
    for filename in ("flagship-handdrawn", *(f"batch{i}-handdrawn" for i in range(2, 7)),
                     "evolved-flagship-handdrawn"):
        data = manifest(filename)
        for kind, character in data["characters"].items():
            actions = ("walk", character["skill"], "states") if filename == "flagship-handdrawn" else ("walk", "skill", "states")
            if filename == "evolved-flagship-handdrawn" and character.get("signature"):
                actions += (character["signature"],)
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


def validate_beefalo_skin(root):
    """The vanilla bank's horn override is a build, never a replacement ANIM."""
    from build_beefalo_skin import NAME, SYMBOL, antlers
    from dxt5 import validate_ktex
    from math import isfinite
    with ZipFile(root / "anim" / (NAME + ".zip")) as archive:
        data = archive.read("build.bin")
        atlases, frames, vertices = antlers(data)
        if unpack("<II", data[8:16]) != (1, len(frames)) or data[20:20+len(NAME)] != NAME.encode():
            raise ValueError("Invalid Beefalo skin build/symbol inventory")
        if set(archive.namelist()) != {"build.bin", *atlases} or archive.testzip() is not None:
            raise ValueError("Beefalo skin must be a complete build-only archive")
        if len(atlases) != len(set(atlases)) or not atlases:
            raise ValueError("Invalid Beefalo skin atlas inventory")
        for name in atlases:
            validate_ktex(archive.read(name), NAME)
        if any(not all(map(isfinite, row)) or not 0 <= row[5] < len(atlases)
               or int(row[5]) != row[5] or not 0 <= row[3] <= 1 or not 0 <= row[4] <= 1
               for row in vertices):
            raise ValueError("Invalid Beefalo skin vertex/atlas reference")
        if any(f[1] <= 0 or min(f[4:6]) <= 0 or f[7] <= 0 or f[7] % 6 for f in frames):
            raise ValueError("Invalid Beefalo skin sprite geometry")
        if data[-len(SYMBOL):] != SYMBOL.encode():
            raise ValueError("Unexpected Beefalo skin symbol name")
    return len(frames)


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
    if compiler == "build_handdrawn_pet":
        cels, groups, *_ = module.load_character("foreman" if kind.endswith("foreman") else "base")
        tracks, _ = module.tracks(cels, groups)
        return tracks, [cel.size for cel in cels], {"body", *module.SLOTS, *module.LEGACY}
    filename = ("evolved-flagship-handdrawn" if compiler.endswith("evolved_flagships") else
                "flagship-handdrawn" if compiler.endswith("flagship") else
                compiler.removeprefix("build_handdrawn_") + "-handdrawn")
    data = manifest(filename)
    character = data["characters"][kind]
    cels, groups, *_ = module.load_character(kind, character if compiler.endswith("evolved_flagships") else data)
    argument = character["world_height"] if compiler.endswith("flagship") else character
    args = (data["native_clips"] | character.get("special_clips", {}),) if compiler.endswith("batch5") else ()
    tracks, _, *details = module.tracks(kind, cels, groups, argument, *args)
    ratio = 1 if compiler.endswith("flagship") else details[0]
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
