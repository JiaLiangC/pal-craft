local H, S = require("harness"), require("support")
local Species, Strings = require("palcraft/species"), require("palcraft/strings")
local UI, appearance = require("palcraft/forgeui"), require("palcraft/appearance")
local inventory = "images/inventoryimages/pc_items.xml"
local portraits = "images/ui/pc_portraits.xml"
local bosses = "images/ui/pc_bosses.xml"

-- Lua 5.1 has no JSON/XML/ZIP readers. Use the standard library and require
-- a final success marker, since Lua 5.1 popen does not report the exit code.
local function catalogue()
    local pipe = assert(io.popen([=[
python3 -I - <<'PY'
import json, struct, zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path("art_raw").resolve()
ids, paths = set(), set()
for name in ("mvp-0.8", "pack-0.9", "pack-0.10", "pack-tierc"):
    for item in json.loads(Path("tools/art", name + ".json").read_text(encoding="utf8"))["items"]:
        key, out = item["id"], Path(item["out"])
        path = (root / out).resolve()
        assert key and key not in ids and path not in paths, item
        assert not out.is_absolute() and path.is_relative_to(root) and path.suffix == ".png", out
        assert path.is_file() and path.stat().st_size > 0, path
        ids.add(key)
        paths.add(path)
        print("source", key, out)
assert len(ids) == len(paths) == 161
assert paths == {p.resolve() for p in root.rglob("*.png")}

for xml in ("inventoryimages/pc_items", "pc_forge", "ui/pc_portraits", "ui/pc_bosses"):
    path = Path("images", xml + ".xml")
    tree = ET.parse(path)
    tex = path.parent / tree.find("Texture").attrib["filename"]
    assert tex == path.with_suffix(".tex") and tex.stat().st_size > 0, path
    if xml == "ui/pc_portraits":
        with tex.open("rb") as stream:
            assert struct.unpack("<4s4xHH", stream.read(12)) == (b"KTEX", 2048, 4096)
    for element in tree.findall("./Elements/Element"):
        print("texture", path, element.attrib["name"])

for path in Path("anim").glob("pc_*.zip"):
    assert not path.match("pc_buddy_*_evolved.zip"), path
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None, path
        for member in ("anim.bin", "build.bin", "atlas-0.tex"):
            assert archive.getinfo(member).file_size > 0, (path, member)
        print("bundle", path.stem, "ok")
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
        elseif kind == "bundle" then bundles[key] = true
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
local function registered()
    local anim, icons = {}, {}
    local env = { GLOBAL = _G, Assets = {}, RegisterInventoryItemAtlas = function(atlas, image)
        H.equal(atlas, inventory)
        texture(atlas, image)
        icons[image] = true
    end }
    require("palcraft/sphere_icons").Install(env)
    for _, asset in ipairs(env.Assets) do
        if asset.kind == "ANIM" then
            local name = asset.path:match("^anim/(pc_.+)%.zip$")
            bundle(name)
            anim[name] = true
        end
    end
    for image in pairs(elements[inventory]) do assert(icons[image], "Unregistered " .. image) end
    return anim, icons
end

H.test("Assets: 161 sources, inventory registration, five terminal levels and 48 Boss cards", function()
    H.equal(count(sources), 161)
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
H.test("Assets: 27 base, 44 branch and 27 shiny world builds match actual portrait widgets", function()
    require("ui_support")()
    local Portrait = require("widgets/pcportrait")
    local anim = registered()
    local forms, seen = 0, {}
    H.equal(#Species.Ordered, 27)
    for _, id in ipairs(Species.Ordered) do
        local def, pet = Species.Get(id), S.entity(id)
        pet.pal_species = def
        local widget = Portrait({ species = id })
        local function check(state, suffix, key, tint)
            local bank = "pc_buddy_" .. id .. suffix
            assert(anim[bank], "Unregistered " .. bank)
            H.equal(appearance.Apply(pet, state), bank)
            H.equal(pet.bank, bank)
            H.equal(pet.build, bank)
            H.equal(pet._pc_appearance.shiny_tier, 1)
            state.species = id
            widget:SetSpecies(state)
            local image = "pc_" .. key .. ".tex"
            assert(sources[key], key)
            H.equal(UI.assets[key].atlas, portraits)
            H.equal(UI.assets[key].texture, image)
            H.equal(widget.image.atlas, portraits)
            H.equal(widget.image.texture, image)
            texture(portraits, image)
            seen[image] = true
            for i = 1, 4 do
                H.equal(pet.symbol_tints.body[i], tint[i])
                H.equal(widget.image.tint[i], tint[i])
            end
        end
        local base = "pet_" .. (id == "frostfirehound" and "frostfire_hound" or id)
        if sources[base .. "_base"] then base = base .. "_base" end
        check({ stage = "stage1" }, "", base, white)
        for _, stage in ipairs({ "cub", "stage1", "morphed", "ascended" }) do
            check({ stage = stage, shiny = true, everstone = stage == "ascended" }, "", base, appearance.Shiny[id])
        end
        for index, form in ipairs(def.forms) do
            forms = forms + 1
            local suffix = "_" .. form.id
            local key = "pet_" .. (aliases[form.id] or "evo_" .. id .. suffix)
            if not aliases[form.id] then H.equal(sources[key], "pets/evo_" .. id .. suffix .. ".png") end
            for _, stage in ipairs({ "evolved", "ascended" }) do
                check({ stage = stage, form = form.id }, suffix, key, white)
                check({ stage = stage, form = form.id, shiny = true }, "_shiny", "pet_" .. id .. "_shiny", white)
            end
            if index == 1 then
                check({ stage = "evolved" }, suffix, key, white)
                check({ stage = "ascended", form = "obsolete" }, suffix, key, white)
            end
        end
    end
    H.equal(forms, 44)
    H.equal(count(seen), 98)
    H.equal(count(elements[portraits]), 98)
    local buddies = 0
    for name in pairs(bundles) do if name:match("^pc_buddy_") then buddies = buddies + 1 end end
    H.equal(buddies, 98)
end)

local banks = { pc_skill_book = "pc_skillbook", pc_tribute_crate = "pc_prop_pigking_crate",
    pc_pal_archive = "pc_archive", pc_pal_bed_improved = "pc_pal_bed_upgraded" }
local function expected(name)
    if Strings.SphereArt[name] then return "pc_sphere_" .. Strings.SphereArt[name] end
    if Strings.GearArt[name] then return "pc_gear_" .. Strings.GearArt[name] end
    if name:match("^pc_skillbook_") then return "pc_skillbook" end
    return banks[name] or name
end

H.test("Assets: every prefab, placer, generated skill book and recipe binds custom art", function()
    require("ui_support")()
    local anim, icons = registered()
    local env = require("t12").environment()
    local function itemIcon(item, key)
        local inv = item.components.inventoryitem
        H.equal(inv.atlasname, inventory)
        H.equal(inv.imagename, key)
        H.equal(icons[key .. ".tex"], true)
    end
    local prefabs = {}
    for _, file in ipairs({ "pc_supplies", "pc_sphere_bag", "pc_structures", "pc_pal_sphere",
        "pc_pal_gear", "pc_pal_vein", "pc_pal_archive" }) do
        for _, def in ipairs({ dofile("scripts/prefabs/" .. file .. ".lua") }) do
            local inst = def.fn and def.fn() or def
            local name = def.name:gsub("_placer$", "")
            bundle(inst.bank)
            H.equal(inst.bank, expected(name))
            H.equal(inst.build, inst.bank)
            if def.fn then
                assert(not prefabs[name], name)
                prefabs[name] = inst
                if file ~= "pc_structures" and file ~= "pc_pal_vein" and file ~= "pc_pal_archive" then
                    H.equal(anim[inst.bank], true)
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
            end
        end
    end
    for _, id in ipairs(Strings.SkillOrder) do
        local name = "pc_skillbook_" .. id
        assert(prefabs[name], name)
        local book = prefabs.pc_skill_book
        H.equal(book:SetSkillBook(id, require("palcraft/pal_skills").Books[name].tier, "qa"), true)
        itemIcon(book, "pc_skillbook_" .. Strings.SkillArt[id])
    end
    for _, id in ipairs({ "ley_essence", "season_core_spring", "season_core_summer", "season_core_autumn",
        "season_core_winter", "pal_ration", "sphere_bag" }) do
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
    local buildings = {}
    for _, def in ipairs(require("palcraft/pal_world_loop").BuildingRecipes) do
        buildings[def.prefab] = def.icon
    end
    H.equal(buildings.pc_pal_bed_improved, "bed_upgraded")
    H.equal(buildings.pc_pal_furnace, "furnace")
    H.equal(buildings.pc_pal_archive, "archive")
    H.equal(count(env.recipes), 35)
    for id, recipe in pairs(env.recipes) do
        assert(prefabs[id], id)
        local config = recipe.config
        texture(config.atlas, config.image)
        H.equal(config.atlas, buildings[id] and "images/pc_forge.xml" or inventory)
        H.equal(config.image, buildings[id] and UI.tex(buildings[id]) or expected(id) .. ".tex")
    end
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
