local H, S = require("harness"), require("support")
local Species, Strings = require("palcraft/species"), require("palcraft/strings")
S.reset()
require("ui_support")()
local UI, appearance = require("palcraft/forgeui"), require("palcraft/appearance")
local inventory = "images/inventoryimages/pc_items.xml"
local portraits = "images/ui/pc_portraits.xml"
local bosses = "images/ui/pc_bosses.xml"

-- Lua 5.1 has no JSON/XML/ZIP readers. Use Python and require
-- a final success marker, since Lua 5.1 popen does not report the exit code.
local function catalogue()
    local pipe = assert(io.popen([=[
set -e
python3 tools/test_dxt5.py
python3 -I - <<'PY'
import json, struct, sys, zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path("tools").resolve()))
from dxt5 import decode_ktex, validate_ktex
from build_fx import PACKS, validate_fx
from build_sig_anims import SIG_PACKS, validate_assets, validate_sig_anims
from asset_contracts import extra_sources, native_skins, validate_native_skin, validate_native_cargo, validate_camp
from asset_contracts import validate_companion_assets

atlases, bundles = validate_assets(Path("."))
root = Path("art_raw").resolve()
ids, paths = set(), set()
for name in ("mvp-0.8", "pack-0.9", "pack-0.10", "pack-tierc", "flowers", "fx-40fps"):
    for item in json.loads(Path("tools/art", name + ".json").read_text(encoding="utf8"))["items"]:
        key, out = item["id"], Path(item["out"])
        path = (root / out).resolve()
        assert key and key not in ids and path not in paths, item
        assert not out.is_absolute() and path.is_relative_to(root) and path.suffix == ".png", out
        assert path.is_file() and path.stat().st_size > 0, path
        ids.add(key)
        paths.add(path)
        print("source", key, out)
assert len(ids) == len(paths) == 213
for key, out in extra_sources().items():
    path = (root / out).resolve()
    assert key not in ids and path not in paths and path.is_relative_to(root), (key, out)
    assert path.is_file() and path.stat().st_size > 0, path
    ids.add(key)
    paths.add(path)
    print("source", key, out)
assert len(ids) == len(paths) == 369
workshop = {root / "workshop" / name for name in (
    "pet_together_cover_raw.png", "pet_together_cover.png", "workshop_banner_4grid.png")}
assert paths.isdisjoint(workshop)
assert paths | workshop == {p.resolve() for p in root.rglob("*.png")}

icon = ET.parse("modicon.xml")
assert icon.find("Texture").get("filename") == "modicon.tex"
element, = icon.findall("./Elements/Element")
assert element.get("name") == "modicon.tex"
assert [float(element.get(k)) for k in ("u1", "u2", "v1", "v2")] == [0, 1, 0, 1]
levels = validate_ktex(Path("modicon.tex").read_bytes(), "modicon.tex")
assert [level[:2] for level in levels] == [(256 >> i, 256 >> i) for i in range(9)]

for xml in atlases:
    path = Path("images", xml + ".xml")
    tree = ET.parse(path)
    tex = path.parent / tree.find("Texture").attrib["filename"]
    assert tex == path.with_suffix(".tex") and tex.stat().st_size > 0, path
    if xml == "ui/pc_portraits":
        with tex.open("rb") as stream:
            assert struct.unpack("<4s4xHH", stream.read(12)) == (b"KTEX", 2048, 4096)
    for element in tree.findall("./Elements/Element"):
        print("texture", path, element.attrib["name"])

fx_builds, fx_animations = validate_fx(Path("."))
signatures = validate_sig_anims(Path("."))
companions = validate_companion_assets(Path("."))
assert len(validate_camp(Path("."))) == 16
assert validate_native_cargo(Path("."))
for path in bundles:
    assert not path.match("pc_buddy_*_evolved.zip"), path
    if path.stem in companions:
        for clip in companions[path.stem]:
            print("bundle", path.stem, clip)
        continue
    if path.stem in native_skins():
        assert validate_native_skin(Path("."), path.stem) > 0
        print("bundle", path.stem, "build_only")
        continue
    if path.stem in SIG_PACKS:
        print("bundle", path.stem, signatures[path.stem]["clip"])
        continue
    if path.stem in PACKS:
        kind, bank = PACKS[path.stem]
        for name in (fx_animations[bank] if kind != "build_only" else ["build_only"]):
            print("bundle", path.stem, name)
        continue
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None, path
        for member in ("anim.bin", "build.bin", "atlas-0.tex"):
            assert archive.getinfo(member).file_size > 0, (path, member)
        if path.stem.startswith("pc_flower_"):
            alpha = decode_ktex(archive.read("atlas-0.tex")).getchannel("a")
            box = alpha.point(lambda a: 255 if a >= 96 else 0).getbbox()
            assert box and box[3] - box[1] >= alpha.height * .55, (path, "flower shrunk away", box)
        build = archive.read("build.bin")
        magic, version, length = struct.unpack_from("<4sI8xI", build)
        assert (magic, version) == (b"BILD", 6), path
        assert build[20:20+length] == path.stem.encode(), path
        data = archive.read("anim.bin")
        magic, version, count = struct.unpack_from("<4sI12xI", data)
        assert (magic, version) == (b"ANIM", 4) and 0 < count <= 1000, path
        bank = 0
        for byte in path.stem.encode():
            bank = (bank * 65599 + byte) & 0xffffffff
        offset = 24
        for _ in range(count):
            size, = struct.unpack_from("<I", data, offset)
            offset += 4
            name = data[offset:offset+size].decode()
            offset += size
            root_hash, fps, frames = struct.unpack_from("<xIfI", data, offset)
            assert root_hash == bank and fps > 0 and frames > 0, (path, name)
            offset += 13
            for _ in range(frames):
                events, elements = struct.unpack_from("<16xII", data, offset)
                assert events == 0 and elements > 0, (path, name)
                offset += 24 + elements * 40
                assert offset <= len(data), path
            print("bundle", path.stem, name)
lv3, lv5 = (Path(f"anim/pc_dark_terminal_lv{n}.zip") for n in (3, 5))
assert lv3.read_bytes() != lv5.read_bytes()
with zipfile.ZipFile(lv3) as a, zipfile.ZipFile(lv5) as b:
    assert a.getinfo("atlas-0.tex").CRC != b.getinfo("atlas-0.tex").CRC
print("complete")
PY
]=]))
    local sources, bundles, elements = {}, {}, {}
    local complete = false
    for line in pipe:lines() do
        local kind, key, value = line:match("^(%S+) (%S+) (%S+)$")
        if kind == "source" then sources[key] = value
        elseif kind == "bundle" then
            bundles[key] = bundles[key] or {}
            bundles[key][value] = true
        elseif kind == "texture" then
            elements[key] = elements[key] or {}
            assert(not elements[key][value], "Duplicate element " .. line)
            elements[key][value] = true
        else
            assert(line == "complete", line)
            complete = true
        end
    end
    pipe:close()
    assert(complete, "Asset metadata validation failed")
    return sources, bundles, elements
end

local sources, bundles, elements = catalogue()
local function count(set)
    local n = 0
    for _ in pairs(set) do n = n + 1 end
    return n
end
local function texture(atlas, image)
    assert(elements[atlas] and elements[atlas][image], tostring(atlas) .. " missing " .. tostring(image))
end
local function bundle(name)
    assert(name and name:match("^pc_") and bundles[name], "Invalid bank/build " .. tostring(name))
end
local function declared(assets)
    local anim = {}
    local native = { beefalo_basic=true, beefalo_actions=true, beefalo_build=true,
        pig_build=true, werepig_build=true, bee_build=true,
        hound_basic=true, hound=true, hound_ocean=true, hound_red=true, hound_ice=true }
    for _, rig in pairs(require("palcraft/native_rig").Data) do
        for _, name in ipairs(rig.assets) do
            if not name:match("^pc_") then native[name] = true end
        end
    end
    for _, asset in ipairs(assets or {}) do
        if asset.kind == "ANIM" and asset.path ~= "anim/ui_chest_3x3.zip" then
            local name = asset.path:match("^anim/(.+)%.zip$")
            if not native[name] then bundle(name) end
            anim[name] = true
        end
    end
    return anim
end
local function registered()
    local env = require("t12").environment()
    local icons, declarations = {}, {}
    for _, asset in ipairs(env.Assets) do declarations[asset.path] = asset.kind end
    for atlas in pairs(elements) do
        H.equal(declarations[atlas], "ATLAS")
        H.equal(declarations[atlas:gsub("%.xml$", ".tex")], "IMAGE")
    end
    for _, entry in ipairs(env.atlases or {}) do
        H.equal(entry.atlas, inventory)
        texture(entry.atlas, entry.texture)
        icons[entry.texture] = true
    end
    for image in pairs(elements[inventory]) do assert(icons[image], "Unregistered " .. image) end
    return declared(env.Assets), icons, env
end

H.test("Assets: mod metadata points to the packaged icon and atlas", function()
    local info = {}
    setfenv(assert(loadfile("modinfo.lua")), info)()
    H.equal(info.icon_atlas, "modicon.xml")
    H.equal(info.icon, "modicon.tex")
end)

H.test("Assets: 369 sources, inventory registration, five terminal levels and 48 Boss cards", function()
    H.equal(count(sources), 369)
    H.equal(sources.beefalo_contract, "pets_hd/beefalo_contract.png")
    H.equal(sources.beefalo_guard, "pets_hd/beefalo_guard.png")
    for _, name in ipairs({ "chimney_smoke", "chimney_smoke_2", "hearth_glow", "water_ripple",
        "spa_steam", "spa_steam_2", "spa_steam_3", "cool_mist",
        "rune_breath", "dust_settle", "mineral_glint", "transfer_glint", "work_debris", "water_splash", "sleep_zzz", "droplet" }) do
        H.equal(sources["camp_fx_" .. name], "camp_fx/" .. name .. ".png")
    end
    local anim = registered()
    for level = 1, 5 do H.equal(anim["pc_dark_terminal_lv" .. level], true) end
    H.equal(sources.bldg_terminal_lv5, "buildings/terminal_lv5.png")
    for key, asset in pairs(UI.assets) do texture(asset.atlas, asset.texture) end
    local cards = {}
    for id in pairs(Strings.Bosses) do
        for _, suffix in ipairs({ "", "_silhouette", "_cleared" }) do
            local image = "pc_boss_" .. Strings.BossArt[id] .. suffix .. ".tex"
            texture(bosses, image)
            cards[image] = true
        end
    end
    H.equal(count(cards), 48)
    H.equal(count(elements[bosses]), 48)
end)

local aliases = { forest_foreman = "pigman_foreman", caravan_leader = "beefalo_caravan",
    pack_leader = "hound_alpha", hearth_chef = "firehound_chef", frost_inspector = "icehound_warden",
    holy_honey_healer = "bee_medic" }
local white = { 1, 1, 1, 1 }
local function beefaloLayers(actor, skin)
    H.equal(actor.bank, "beefalo")
    H.equal(actor.build, "beefalo_build")
    H.equal(next(actor.override_builds or {}), nil)
    H.equal(actor.overrides.beefalo_body, nil)
    H.equal(actor.overrides.beefalo_headbase.build, "pc_ox_contract")
    local mane = { pc_iron = "pc_visor", pc_gilt = "pc_trail", pc_leaf = "pc_leaf" }
    H.equal(actor.overrides.beefalo_headbase.source, mane[skin])
    local beard = actor.overrides.beefalo_beard
    H.equal(beard and beard.source, skin == "pc_iron" and "pc_beard" or nil)
    local horns = actor.overrides.beefalo_antler
    if skin == "pc_leaf" then H.equal(horns, nil)
    else H.equal(horns.source, skin) H.equal(horns.build, "pc_ox_contract") end
end

H.test("Assets: Beefalo world and preview share a base and only the visible branch patch", function()
    require("ui_support")()
    local Preview, Widget = require("widgets/pc_live_pet"), require("widgets/widget")
    local pet, live = S.entity("beefalo"), Widget("BeefaloPreview")
    pet.pal_species = Species.Get("beefalo")
    local preview = { actor=pet, species="beefalo", anim=live.inst.AnimState, live=live,
        width=185, preview_height=100, baseline=0 }
    local function check(state, skin)
        appearance.Apply(pet, state)
        H.equal(pet._pc_native_skin, skin)
        beefaloLayers(pet, skin)
        preview.data = state
        Preview.SetPreviewBank(preview, "idle_loop", "idle")
        H.equal(preview.skin_override, skin)
        beefaloLayers(live.inst, skin)
    end
    check({stage="stage1"}, "pc_leaf")
    check({stage="evolved",form="caravan_leader"}, "pc_gilt")
    H.equal(live.inst.overrides.swap_saddle.source, "pc_empty")
    check({stage="evolved",form="iron_horn_guard"}, "pc_iron")
    H.equal(live.inst.overrides.swap_saddle.source, "pc_plate")
    check({stage="evolved",form="iron_horn_guard",cargo_count=11}, "pc_iron")
    H.equal(live.inst.overrides.swap_saddle.source, "pc_plate_half")
    check({stage="evolved",form="iron_horn_guard",cargo_count=12}, "pc_iron")
    H.equal(live.inst.overrides.swap_saddle.source, "pc_plate_full")
    check({stage="ascended",form="iron_horn_guard",everstone=true}, "pc_leaf")
    H.equal(live.inst.overrides.swap_saddle, nil)
end)

H.test("Assets: hound thumbnails restore native eyes and ears when returning to the base braid", function()
    require("ui_support")()
    local Widget = require("widgets/widget")
    local function newAnim()
        local w = Widget("portrait")
        function w:GetAnimState() return self.inst.AnimState end
        function w:SetFacing(facing) self.facing = facing end
        function w.inst.AnimState:SetFrame(frame) self.frame = frame end
        function w.inst.AnimState:GetVisualBB() return -100, -40, 140, 120 end
        return w
    end
    local env = setmetatable({ FACING_RIGHT = 0, require = function(name)
        if name == "widgets/uianim" then return newAnim end
        return require(name)
    end }, { __index = _G })
    local Portrait = setfenv(assert(loadfile("scripts/widgets/pcportrait.lua")), env)()
    local portrait = Portrait({species="hound"}, 80)
    local actor = assert(portrait.hound)
    local function check(id, form, eye, locked, tusk)
        local data = { species_id=id, form=form, stage=form and "evolved" or "stage1", everstone=locked, tusk=tusk }
        portrait:SetSpecies(data)
        H.equal(portrait.hound, actor)
        H.equal(actor.inst.build, appearance.Hound.builds[id])
        local slots = actor.inst.overrides
        H.equal(slots.hound_eye and slots.hound_eye.source, eye)
        if not eye then
            H.equal(slots.hound_ear,nil)
            H.equal(slots.hound_upperjaw.source,"pc_hound_braid")
            H.equal(slots.hound_body,nil)
            H.equal(slots.hound_leg,nil)
            H.equal(slots.hound_tail,nil)
        elseif form=="pack_leader" then
            local stem = tusk and "pc_pack_tusk" or "pc_pack_scar"
            H.equal(slots.hound_upperjaw.source,stem)
            for _,key in ipairs({"ear","nose","tail"}) do
                H.equal(slots["hound_"..key].source,stem.."_"..key)
            end
            for _,key in ipairs({"body","leg","maw","lowerjaw","tongue","cheek"}) do
                H.equal(slots["hound_"..key],nil)
            end
        end
        H.equal(actor.inst.anim_rate, 0)
        H.equal(portrait.image.shown, false)
        local changes = actor.inst.layer_changes
        portrait:SetSpecies(data)
        H.equal(actor.inst.layer_changes, changes)
    end
    check("hound", nil, nil)
    check("hound", "pack_leader", "pc_pack_scar_eye")
    check("hound", "pack_leader", "pc_pack_tusk_eye", false, true)
    check("hound", "pack_leader", nil, true, true)
    check("firehound", "hearth_chef", "chef_eye")
    check("icehound", "frost_inspector", "ice_eye", true)
    check("frostfirehound", nil, "split_eye")
    check("hound", nil, nil)
    portrait:SetSpecies({species="rabbit"})
    H.equal(portrait.hound, nil)
    H.equal(actor.inst:IsValid(), false)
    H.equal(portrait.image.shown, true)
end)

H.test("Assets: native skins and custom banks match all 98 portrait appearances", function()
    require("ui_support")()
    local Portrait = require("widgets/pcportrait")
    local native = require("palcraft/native_rig")
    local expressions = require("palcraft/motion_expressions")
    local anim = registered()
    local forms, seen = 0, {}
    local function registeredPortrait(key)
        local image = "pc_" .. key .. ".tex"
        assert(sources[key], key)
        H.equal(UI.assets[key].atlas, portraits)
        H.equal(UI.assets[key].texture, image)
        texture(portraits, image)
        seen[image] = true
        return image
    end
    H.equal(#Species.Ordered, 27)
    for _, id in ipairs(Species.Ordered) do
        local def, pet = Species.Get(id), S.entity(id)
        pet.pal_species = def
        local widget = Portrait({ species = id })
        local rig = native.Data[id]
        local override = appearance.IsHound(id) or id == "beefalo"
        local complete = not rig and not override
        local function check(state, suffix, key)
            local tint = state.shiny and appearance.Shiny[id] or white
            local bank, build, skin
            if appearance.IsHound(id) then
                bank, build = "hound", appearance.Hound.builds[id]
                tint, skin = appearance.HoundStyle(id, state)
            elseif id == "beefalo" then
                bank, build = "beefalo", "beefalo_build"
                skin = appearance.BeefaloStyle(state)
                local _, _, portraitTint = appearance.Resolve(def, state)
                tint = portraitTint
            else
                if suffix == "" and state.shiny then
                    key, suffix, tint = "pet_"..id.."_shiny", "_shiny", white
                end
                if rig then
                    bank = rig.bank
                    skin = suffix == "" and rig.skin or suffix == "_shiny" and rig.shiny or rig.forms[suffix:sub(2)]
                    build = "pc_"..id..suffix.."_skin"
                    H.equal(skin,build)
                else
                    bank = "pc_buddy_"..id..suffix
                    build = bank
                    assert(not anim["pc_"..id..suffix.."_skin"], "unexpected unregistered native skin: "..id..suffix)
                end
            end
            local mounted = require("palcraft/companion_outfit").Base(id,build)
            local kit = require("palcraft/companion_parts")[skin] or rig and require("palcraft/companion_parts")[rig.skin]
            assert(anim[mounted], "Unregistered " .. mounted)
            if id == "beefalo" then assert(anim.pc_ox_contract)
            elseif kit then assert(anim[kit.pack])
            elseif skin then assert(anim[skin], "Unregistered " .. skin) end
            H.equal(appearance.Apply(pet, state), build)
            H.equal(pet.bank, bank)
            H.equal(pet.build, mounted)
            H.equal(pet._pc_native_skin, skin)
            if id == "beefalo" then beefaloLayers(pet, skin)
            elseif kit then
                for slot,source in pairs(kit.parts) do
                    H.equal(pet.overrides[slot].build,kit.pack)
                    H.equal(pet.overrides[slot].source,source)
                end
            end
            if complete then
                H.equal(pet._pc_painted,true)
                H.equal(pet._pc_rig_bank,bank)
                H.equal(pet._pc_rig_build,build)
                H.equal(pet._pc_appearance.painted,build)
                H.equal(pet.facings,2)
            end
            H.equal(pet._pc_appearance.shiny, state.shiny)
            H.equal(#expressions.Eyelids(pet)>0,complete and suffix~="")
            state.species = id
            widget:SetSpecies(state)
            local image = registeredPortrait(key)
            H.equal(widget.image.atlas, portraits)
            H.equal(widget.image.texture, image)
            for i = 1, 4 do
                if id == "beefalo" then H.equal(pet.symbol_tints.beefalo_body[i], tint[i])
                else H.equal(pet.tint[i], (complete or kit) and white[i] or tint[i]) end
                H.equal(widget.image.tint[i], tint[i])
                if rig and not kit then H.equal(pet.symbol_tints.body[i], white[i]) end
                if complete then H.equal(pet.symbol_tints.body[i], tint[i]) end
            end
            if rig then
                local painted = "pc_buddy_" .. id .. suffix
                assert(anim[painted], "Unregistered " .. painted)
                native.Switch(pet, true, "idle")
                H.equal(pet.bank, painted)
                H.equal(pet.build, painted)
                for i = 1, 4 do
                    H.equal(pet.tint[i], white[i])
                    H.equal(pet.symbol_tints.body[i], tint[i])
                end
                for symbol in pairs(pet.symbol_tints) do
                    assert(not symbol:match("^slot_"), "attachments must not use the shiny palette")
                end
                native.Restore(pet)
                H.equal(pet.bank, bank)
                H.equal(pet.build, mounted)
                H.equal(#expressions.Eyelids(pet), 0)
            end
        end
        local base = "pet_" .. (id == "frostfirehound" and "frostfire_hound" or id)
        if sources[base .. "_base"] then base = base .. "_base" end
        -- Cow and hound portraits keep the branch and use a shiny tint.
        if override then registeredPortrait("pet_" .. id .. "_shiny") end
        check({ stage = "stage1" }, "", base)
        for _, stage in ipairs({ "cub", "stage1", "morphed", "ascended" }) do
            check({ stage = stage, shiny = true, everstone = stage == "ascended" }, "", base)
        end
        for index, form in ipairs(def.forms) do
            forms = forms + 1
            local suffix = "_" .. form.id
            local key = "pet_" .. (aliases[form.id] or "evo_" .. id .. suffix)
            if not aliases[form.id] then H.equal(sources[key], "pets/evo_" .. id .. suffix .. ".png") end
            for _, stage in ipairs({ "evolved", "ascended" }) do
                check({ stage = stage, form = form.id }, suffix, key)
                check({ stage = stage, form = form.id, shiny = true }, suffix, key)
            end
            if index == 1 then
                check({ stage = "evolved" }, suffix, key)
                check({ stage = "ascended", form = "obsolete" }, suffix, key)
            end
        end
    end
    H.equal(forms, 44)
    H.equal(count(seen), 98)
    H.equal(count(elements[portraits]), 98)
    local buddies = 0
    for name in pairs(bundles) do if name:match("^pc_buddy_") then buddies = buddies + 1 end end
    H.equal(buddies, 79)
end)

local banks = { pc_skill_book = "pc_skillbook", pc_tribute_crate = "pc_prop_pigking_crate",
    pc_pal_archive = "pc_archive", pc_pal_bed_improved = "pc_pal_bed_upgraded" }
local forge = "images/pc_forge.xml"
local buildings = {
    pc_dark_terminal = { forge, "pc_terminal.tex" },
    pc_pal_bed = { forge, "pc_bed.tex" },
    pc_pal_bed_improved = { forge, "pc_bed_upgraded.tex" },
    pc_shadow_spa = { forge, "pc_spa.tex" },
    pc_pal_feeder = { forge, "pc_feeder.tex" },
    pc_flesh_nursery = { forge, "pc_nursery.tex" },
    pc_pal_furnace = { forge, "pc_furnace.tex" },
    pc_pal_archive = { forge, "pc_archive.tex" },
    pc_pal_workpost = { forge, "pc_workpost.tex" },
    pc_pal_supply_crate = { inventory, "pc_pal_supply_crate.tex" },
    pc_pal_vein = { forge, "pc_vein.tex" },
}
local supplies = { "ley_essence", "season_core_spring", "season_core_summer", "season_core_autumn",
    "season_core_winter", "pal_ration", "sphere_bag" }
local companions = {}
for _, id in ipairs(Species.Ordered) do companions[Species.Get(id).prefab] = id end
local function expected(name)
    if companions[name] then return "pc_buddy_" .. companions[name] end
    if Strings.SphereArt[name] then return "pc_sphere_" .. Strings.SphereArt[name] end
    if Strings.GearArt[name] then return "pc_gear_" .. Strings.GearArt[name] end
    if name:match("^pc_skillbook_") then return "pc_skillbook" end
    return banks[name] or name
end

local function checkArchives(anim)
    local owned = {}
    local function own(name, clips)
        bundle(name)
        assert(anim[name], "Unregistered bank " .. name)
        for clip in (clips or "idle"):gmatch("%S+") do
            assert(bundles[name][clip], name .. " missing " .. clip)
        end
        owned[name] = true
    end
    local poses = "idle walk run work attack sleep_loop death"
    for _, id in ipairs(Species.Ordered) do
        local bank = "pc_buddy_" .. id
        if id == "beefalo" then
            own("pc_ox_contract", "build_only")
            -- Archived looks must stay intact, but never be preloaded.
            for _, old in ipairs({ bank, bank .. "_caravan_leader", "pc_prop_cargo_logs",
                "pc_beefalo_skin", "pc_beefalo_caravan_skin", "pc_beefalo_iron_skin" }) do
                bundle(old)
                assert(not anim[old], "Retired ox dependency: " .. old)
                owned[old] = true
            end
        elseif not appearance.IsHound(id) then
            own(bank, poses)
            own(bank .. "_shiny", poses)
            for _, form in ipairs(Species.Get(id).forms) do own(bank .. "_" .. form.id, poses) end
        end
    end
    local states = "idle closed working open spent"
    for name in pairs(buildings) do own(expected(name), states) end
    for level = 1, 5 do own("pc_dark_terminal_lv" .. level, states) end
    for id in pairs(require("palcraft/tuning").SPHERES) do own(expected(id), "idle filled") end
    for _, id in ipairs(Strings.GearOrder) do own(expected(id)) end
    for _, id in ipairs(supplies) do own("pc_" .. id) end
    for _, flower in ipairs(require("palcraft/flowers").Pool) do own(flower.prefab) end
    own("pc_skillbook")
    own("pc_motion_fx")
    for _, path in ipairs(require("palcraft/sig_assets")) do
        local name, kind = path:match("^anim/(pc_sig_(.+))%.zip$")
        own(name, require("palcraft/motion_catalog")[kind].signature.clip)
    end
    for _, kind in ipairs({"pigman", "beefalo"}) do
        local name = "pc_sig_"..kind
        bundle(name)
        assert(bundles[name][require("palcraft/motion_catalog")[kind].signature.clip] and not anim[name], name)
        owned[name] = true
    end
    own("pc_fx_slash", "burst")
    own("pc_fx_burst", "burst")
    own("pc_fx_ground", "shock rune_pre rune_loop rune_pst")
    for _, name in ipairs({ "fire", "ice", "bolt", "shadow", "lunar", "heal" }) do own("pc_fx_" .. name, "burst") end
    own("pc_fx_scatter_anim", "burst1 burst2 fall fountain vortex orbit_pre orbit_loop orbit_pst")
    for _, name in ipairs({ "slash_shadow", "slash_lunar", "ground_fire", "ground_ice", "ground_bolt",
        "ground_shadow", "ground_lunar", "ground_heal", "chips", "shards", "petal", "ember", "frost", "splash",
        "shadow_wisp", "spark", "proj_fire", "proj_ice", "proj_bolt", "proj_shadow", "proj_lunar",
        "ritual_shadow", "ritual_lunar", "shards_lunar" }) do
        own("pc_fx_" .. name, "build_only")
    end
    own("pc_fx_proj", "flight") own("pc_fx_ritual", "burst")
    local appearance = require("palcraft/appearance")
    for _, kit in ipairs({"pc_swine_contract","pc_honey_contract","pc_canine_contract","pc_hound_leaders"}) do own(kit,"build_only") end
    local function sourceSkin(name)
        bundle(name)
        assert(bundles[name].build_only and not anim[name], name)
        owned[name]=true
    end
    for _, skin in ipairs(appearance.Hound.skins) do sourceSkin(skin) end
    for _, rig in pairs(require("palcraft/native_rig").Data) do
        sourceSkin(rig.skin)
        sourceSkin(rig.shiny)
        for _, skin in pairs(rig.forms) do sourceSkin(skin) end
    end
    local old = "pc_pigman_chop_anim"
    bundle(old)
    assert(not anim[old] and bundles[old].pc_pigman_chop and bundles[old].pc_pigman_foreman_chop)
    owned[old] = true
    own("pc_camp_ambient", "chimney_smoke chimney_smoke_2 hearth_glow water_ripple spa_steam spa_steam_2 spa_steam_3 cool_mist rune_breath mineral_glint transfer_glint dust_settle water_splash work_debris sleep_zzz")
    own("pc_prop_pigking_crate")
    for _, id in ipairs({ "work_axe", "work_pickaxe", "work_trowel" }) do
        local name = "pc_prop_" .. id
        bundle(name)
        assert(not anim[name] and bundles[name].idle, "Work tool is archive-only: " .. name)
        owned[name]=true
    end
    for name in pairs(bundles) do assert(owned[name], "Orphaned animation " .. name) end
    H.equal(count(owned), 215)
end

H.test("Assets: every prefab, placer, generated skill book and recipe binds custom art", function()
    require("ui_support")()
    package.loaded["brains/pc_grassgekkobrain"] = {}
    local anim, icons, env = registered()
    local function itemIcon(item, key)
        local inv = item.components.inventoryitem
        H.equal(inv.atlasname, inventory)
        H.equal(inv.imagename, key)
        H.equal(icons[key .. ".tex"], true)
    end
    local files = { pc_garden_flowers = true, pc_supplies = true, pc_sphere_bag = true, pc_structures = true, pc_pal_sphere = true,
        pc_pal_gear = true, pc_pal_vein = true, pc_pal_archive = true, pc_pals = true, pc_grassgekko = true,
        pc_fx_myth = true, pc_camp_fx = true }
    local carriers = { pc_fx_scatter_fx = true, pc_fx_status = true, pc_camp_fx = true }
    local defaults = { pc_fx_ground_fx = "pc_fx_ground", pc_fx_glow_fx = "pc_fx_fire",
        pc_fx_slash_fx = "pc_fx_slash", pc_fx_projectile = "pc_fx_proj", pc_fx_ritual = "pc_fx_ritual" }
    local prefabs, placers = {}, {}
    local motion = require("palcraft/motion_assets")
    local rigs = require("palcraft/native_catalog")
    local global = {}
    for _, pack in ipairs(motion.All()) do
        assert(not global[pack], "Duplicate global motion pack: "..pack)
        assert(anim[pack], "Motion pack missing from UI preload: "..pack)
        global[pack] = true
    end
    for _, file in ipairs(env.PrefabFiles) do
        assert(files[file], "Unexpected or duplicate PrefabFile " .. file)
        files[file] = nil
        for _, def in ipairs({ dofile("scripts/prefabs/" .. file .. ".lua") }) do
            assert(def.name ~= "pc_fx_afterimage", "Character afterimages must not be registered")
            local inst = def.fn and def.fn() or def
            local name = def.name:gsub("_placer$", "")
            local id = companions[name]
            local rig = rigs[id]
            if carriers[name] then
                H.equal(inst.bank, nil) H.equal(inst.persists, false)
                H.equal(inst:HasTag("FX"), true) H.equal(inst:HasTag("NOCLICK"), true)
            elseif companions[name] == "beefalo" then
                beefaloLayers(inst, "pc_leaf")
                H.equal(inst._pc_native_skin, "pc_leaf") H.equal(inst.facings, 6)
            elseif companions[name] and require("palcraft/appearance").IsHound(companions[name]) then
                H.equal(inst.bank, "hound") H.equal(inst.build, require("palcraft/appearance").Hound.builds[companions[name]])
                H.equal(inst.facings, 4)
            elseif rig then
                H.equal(inst.bank, rig.bank) H.equal(inst.build, require("palcraft/companion_outfit").Base(id,rig.skin))
                H.equal(inst._pc_native_skin, rig.skin) H.equal(inst.facings, rig.facings)
            elseif id then
                H.equal(inst.bank,"pc_buddy_"..id) H.equal(inst.build,inst.bank)
                H.equal(inst.facings,2) H.equal(inst._pc_painted,true)
                H.equal(inst._pc_native_skin,nil)
            else
                bundle(inst.bank)
                H.equal(inst.bank, defaults[name] or expected(name))
                H.equal(inst.build, inst.bank)
            end
            if def.fn then
                assert(not prefabs[name], name)
                prefabs[name] = inst
                local localAnim = declared(def.assets)
                if id then
                    local own = {}
                    for _, pack in ipairs(motion.ForSpecies(Species.Get(id))) do
                        assert(not own[pack], id.." duplicate motion pack: "..pack)
                        assert(global[pack] and localAnim[pack], id.." missing motion pack: "..pack)
                        own[pack] = true
                    end
                    for pack in pairs(localAnim) do
                        assert(own[pack], id.." unexpected local motion pack: "..pack)
                    end
                    if id == "beefalo" then
                        assert(own.beefalo_basic and own.beefalo_actions and own.beefalo_build)
                        assert(own.pc_ox_contract and not own.pc_beefalo_skin and not own.pc_buddy_beefalo)
                    elseif appearance.IsHound(id) then
                        assert(own.hound_basic and own[inst.build] and not own["pc_buddy_"..id])
                        for pack in pairs(own) do
                            assert(pack=="hound_basic" or pack==inst.build or pack=="pc_canine_contract"
                                or id=="hound" and pack=="pc_hound_leaders",pack)
                        end
                    else
                        local base = "pc_buddy_"..id
                        assert(own[base] and own[base.."_shiny"])
                        for _, form in ipairs(inst.pal_species.forms) do assert(own[base.."_"..form.id]) end
                        if rig then
                            for _, pack in ipairs(rig.assets) do assert(own[pack]) end
                            assert(own[inst.build] and own[require("palcraft/companion_parts")[rig.skin].pack])
                            if id=="pigman" then
                                assert(own.pig_build and own.werepig_build and own.pc_swine_contract)
                                assert(not own.pc_pig_lumber_anim and not own.pc_pig_lumber_build and not own.pc_pig_lumber_shiny_build)
                                assert(not own.pc_pigman_chop_anim and not own[rig.forms.forest_foreman])
                            end
                        end
                    end
                elseif carriers[name] then H.equal(next(localAnim) ~= nil, true)
                else assert(localAnim[inst.bank], name .. " missing local ANIM " .. tostring(inst.bank)) end
                for bank in pairs(localAnim) do anim[bank] = true end
                if companions[name] then
                    H.equal(inst.pal_species.id, companions[name])
                    H.equal(inst.animation, (id=="beefalo" or id=="pigman") and "idle_loop" or "idle")
                elseif file=="pc_garden_flowers" then
                    H.equal(inst.animation,"idle")
                    texture(inventory, name .. ".tex")
                elseif not buildings[name] and file ~= "pc_fx_myth" and file ~= "pc_camp_fx" then
                    local skill = name:match("^pc_skillbook_(.+)")
                    itemIcon(inst, skill and "pc_skillbook_" .. Strings.SkillArt[skill] or inst.bank)
                    if file == "pc_supplies" or file == "pc_sphere_bag" then
                        H.equal(inst.animation, "idle")
                        H.equal(inst.tint, nil)
                    end
                    if inst.UpdatePalShell then
                        inst:UpdatePalShell({ nickname = "QA", level = 1 })
                        itemIcon(inst, inst.bank .. "_full")
                    end
                end
            else
                H.equal(def.name, name .. "_placer")
                assert(buildings[name] and not placers[name], def.name)
                placers[name] = def
            end
        end
    end
    assert(not next(files), "Missing PrefabFile " .. tostring(next(files)))
    H.equal(prefabs.pc_skill_fx, nil)
    for _, name in ipairs({ "pc_fx_ground_fx", "pc_fx_glow_fx", "pc_fx_slash_fx", "pc_fx_scatter_fx" }) do
        local fx = assert(prefabs[name], name)
        H.equal(type(fx.ConfigureFX), "function")
        H.equal(fx.persists, false)
        H.equal(fx:HasTag("FX") and fx:HasTag("NOCLICK"), true)
    end
    local glow = prefabs.pc_fx_glow_fx
    H.equal(glow:ConfigureFX("pc_fx_burst", "pc_fx_burst", "burst"), true)
    H.equal(glow.bank, "pc_fx_burst") H.equal(glow.build, glow.bank) H.equal(glow.animation, "burst")
    H.equal(anim[glow.bank], true)
    H.equal(type(prefabs.pc_fx_projectile.Launch), "function")
    H.equal(count(companions), 27)
    for name in pairs(companions) do assert(prefabs[name], "Missing companion " .. name) end
    for name in pairs(buildings) do
        local placer = assert(placers[name], "Missing placer " .. name)
        assert(anim[placer.bank], "Unregistered placer " .. name)
        H.equal(env.recipes[name].config.placer, placer.name)
    end
    checkArchives(anim)
    local book, skill = prefabs.pc_skill_book, Strings.SkillOrder[1]
    local savedArt = Strings.SkillArt[skill]
    Strings.SkillArt[skill] = nil
    local tier = require("palcraft/pal_skills").Books["pc_skillbook_" .. skill].tier
    local ok, changed = pcall(book.SetSkillBook, book, skill, tier, "qa")
    Strings.SkillArt[skill] = savedArt
    assert(ok, changed)
    H.equal(changed, false)
    H.equal(book._pal_skill_book, nil)
    itemIcon(book, "pc_skillbook")
    H.equal(#Strings.SkillOrder,46)
    H.equal(#Strings.BookOrder,40)
    for _, id in ipairs(Strings.BookOrder) do
        local name = "pc_skillbook_" .. id
        assert(prefabs[name], name)
        H.equal(book:SetSkillBook(id, require("palcraft/pal_skills").Books[name].tier, "qa"), true)
        itemIcon(book, "pc_skillbook_" .. Strings.SkillArt[id])
    end
    for _, id in ipairs(supplies) do
        local bank = "pc_" .. id
        assert(prefabs[bank], bank)
        H.equal(sources["supply_" .. id], "supplies/" .. bank .. ".png")
        H.equal(UI.assets[id].atlas, inventory)
        H.equal(UI.assets[id].texture, bank .. ".tex")
    end
    for _, bank in ipairs({ "pc_skillbook", "pc_pal_supply_crate", "pc_prop_pigking_crate" }) do
        H.equal(anim[bank], true)
        H.equal(icons[bank .. ".tex"], true)
    end
    H.equal(count(env.recipes), 35)
    for id, recipe in pairs(env.recipes) do
        assert(prefabs[id], id)
        local config = recipe.config
        texture(config.atlas, config.image)
        local binding = buildings[id] or { inventory, expected(id) .. ".tex" }
        H.equal(config.atlas, binding[1])
        H.equal(config.image, binding[2])
    end
end)

H.test("Assets: appearance handles omitted state and species without forms", function()
    local build, key = appearance.Resolve(Species.Get("hound"))
    H.equal(build, "hound_ocean")
    H.equal(key, "pet_hound_base")
    for _, def in ipairs({ { id = "hound" }, { id = "hound", forms = {} } }) do
        local bank, portrait, tint = appearance.Resolve(def, { stage = "ascended", shiny = true })
        H.equal(bank, build)
        H.equal(portrait, key)
        H.equal(tint, appearance.Shiny.hound)
    end
end)

H.test("Assets: growth tiles only reveal reached stages, including shiny companions", function()
    require("ui_support")()
    local pal = require("palcraft/snapshot").Pal(S.data(ThePlayer.userid, "hound", 12))
    pal.form = "flame_wolf"
    local profile = require("widgets/pccompanionprofile")(pal)
    local function tiles(stage, shiny)
        pal.stage, pal.shiny = stage, shiny
        profile.content:KillAllChildren()
        profile:Growth()
        local images, questions = {}, 0
        for tile in pairs(profile.content.children) do
            for child in pairs(tile.children) do
                if child.name == "WoodcutCompanionPortrait" then images[#images + 1] = child.image end
                if child.name == "LiveCompanionPreview" then
                    H.equal(profile.live_preview, child)
                    H.equal(child.data.stage,stage)
                    images[#images+1] = child.fallback
                end
                for mark in pairs(child.children) do
                    if mark.text == "?" then questions = questions+1 end
                end
            end
        end
        H.equal(#images,stage=="ascended" and 3 or stage=="evolved" and 2 or 1)
        H.equal(questions,3-#images)
        table.sort(images, function(a, b) return a.parent.parent:GetPosition().x < b.parent.parent:GetPosition().x end)
        return images
    end
    tiles("morphed",false)
    tiles("stage1",true)
    tiles("evolved",true)
    local evolved = tiles("evolved", false)
    H.equal(evolved[2].texture, "pc_pet_evo_hound_flame_wolf.tex")
    local ascended = tiles("ascended", false)
    H.equal(ascended[3].texture, "pc_pet_evo_hound_flame_wolf.tex")
    local shiny = tiles("ascended", true)
    H.equal(shiny[1].tint[1], appearance.Shiny.hound[1])
    for i=2,3 do
        H.equal(shiny[i].texture,"pc_pet_evo_hound_flame_wolf.tex")
        H.near(shiny[i].tint[1],appearance.Shiny.hound[1])
    end
end)

H.test("Assets: camp ration and saved first-kill contributors render their actual art", function()
    local env = require("t12").environment()
    require("ui_support")()
    local player = ThePlayer
    env.playerpost(player)
    local inst = S.base(player, 4)
    local hound, pig = S.pet("hound", player, 12), S.pet("pigman", player, 12)
    local function update(pet, form, shiny)
        local c = pet.components.pal_companion
        local d = c:GetRecord()
        d.form, d.shiny = form, shiny
        H.equal(c:ApplyRecord(d), true)
    end
    update(hound, "flame_wolf", false)
    update(pig, "forest_foreman", true)
    H.equal(require("palcraft/pal_world_loop").RecordBossKill("dragonfly", player.userid, { hound, pig }), true)
    local saved = {}
    player:OnSave(saved)
    player.pal_boss_progress = nil
    TheWorld.components.pal_society.boss_personal[player.userid] = nil
    local heroes = saved.pc_boss_progress.bosses.dragonfly.heroes
    heroes[3] = { id = "historical", species = "rabbit" }
    player:OnLoad(saved)
    local data = require("palcraft/management").BuildCampSnapshot(inst, player)
    local screen = require("screens/palmanagementscreen")(data)
    screen:Navigate("base")
    H.equal(screen.controls.iration.atlas, inventory)
    H.equal(screen.controls.iration.texture, "pc_pal_ration.tex")
    screen:Navigate("bosses")
    H.equal(screen.controls.pherodragonfly1.image.texture, "pc_pet_evo_hound_flame_wolf.tex")
    H.equal(screen.controls.pherodragonfly2.image.texture, "pc_pet_pigman_foreman.tex")
    H.near(screen.controls.pherodragonfly2.image.tint[1],appearance.Shiny.pigman[1])
    H.equal(screen.controls.pherodragonfly3.image.texture, "pc_pet_rabbit.tex")
end)

H.test("Assets: no vanilla or cargo substitutions in supply and bag bindings", function()
    for _, path in ipairs({ "prefabs/pc_supplies", "prefabs/pc_sphere_bag", "palcraft/bond_install", "palcraft/sphere_bag" }) do
        local file = assert(io.open("scripts/" .. path .. ".lua"))
        local code = file:read("*a")
        file:close()
        for _, banned in ipairs({ "goldnugget", "gold_nugget", "rocks", "papyrus", "images/inventoryimages.xml", "pc_cargo" }) do
            assert(not code:find(banned, 1, true), path .. " uses " .. banned)
        end
    end
end)
