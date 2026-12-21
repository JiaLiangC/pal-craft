local M = { atlas = "images/inventoryimages/pc_items.xml" }
local spheres = { "shadow", "bait", "dusk", "heavy", "void", "brilliant" }
function M.Install(env)
    local UI, S = require("palcraft/forgeui"), require("palcraft/strings")
    for _, entry in ipairs({ { M.atlas, "images/inventoryimages/pc_items.tex" }, { UI.atlases.portrait, "images/ui/pc_portraits.tex" }, { UI.atlases.boss, "images/ui/pc_bosses.tex" } }) do
        env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ATLAS", entry[1])
        env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("IMAGE", entry[2])
    end
    for _, id in ipairs(spheres) do
        env.RegisterInventoryItemAtlas(M.atlas, "pc_sphere_" .. id .. ".tex")
        env.RegisterInventoryItemAtlas(M.atlas, "pc_sphere_" .. id .. "_full.tex")
    end
    for _, id in ipairs(S.GearOrder) do env.RegisterInventoryItemAtlas(M.atlas, "pc_gear_" .. S.GearArt[id] .. ".tex") end
    for _, id in ipairs(S.BookOrder) do env.RegisterInventoryItemAtlas(M.atlas, "pc_skillbook_" .. S.SkillArt[id] .. ".tex") end
    for _, flower in ipairs(require("palcraft/flowers").Pool) do
        env.RegisterInventoryItemAtlas(M.atlas, flower.prefab .. ".tex")
    end
    local function anim(name)
        env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ANIM", "anim/" .. name .. ".zip")
    end
    for _, key in ipairs(UI.inventoryItems) do
        env.RegisterInventoryItemAtlas(M.atlas, UI.tex(key))
        anim("pc_" .. key)
    end
    local Species = require("palcraft/species")
    local appearance = require("palcraft/appearance")
    for _, name in ipairs(appearance.NativeAssets) do anim(name) end
    for _, id in ipairs(Species.Ordered) do
        local bank = "pc_buddy_" .. id
        if id == "beefalo" then
            anim(bank)
            anim(bank .. "_caravan_leader")
        elseif not appearance.IsHound(id) then
            anim(bank)
            anim(bank .. "_shiny")
            for _, form in ipairs(Species.Get(id).forms) do anim(bank .. "_" .. form.id) end
        end
    end
    for _, id in ipairs(spheres) do env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ANIM", "anim/pc_sphere_" .. id .. ".zip") end
    for _, id in ipairs(S.GearOrder) do env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ANIM", "anim/pc_gear_" .. S.GearArt[id] .. ".zip") end
    for level = 1, 5 do env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ANIM", "anim/pc_dark_terminal_lv" .. level .. ".zip") end
    for _, id in ipairs({ "pc_motion_fx", "pc_pal_bed_upgraded", "pc_archive", "pc_prop_cargo_logs", "pc_prop_work_axe", "pc_prop_work_pickaxe", "pc_prop_work_trowel" }) do
        env.Assets[#env.Assets + 1] = env.GLOBAL.Asset("ANIM", "anim/" .. id .. ".zip")
    end
end
function M.Apply(item, kind, _, filled)
    if not require("palcraft/strings").Spheres[kind] then return false end
    local inventory = item.components.inventoryitem
    if not inventory then return false end
    inventory.atlasname = M.atlas
    inventory:ChangeImageName("pc_sphere_" .. kind .. (filled and "_full" or ""))
    return true
end
function M.ApplyGear(item, id)
    if not require("palcraft/strings").Gear[id] or not item.components.inventoryitem then return false end
    item.components.inventoryitem.atlasname = M.atlas
    item.components.inventoryitem:ChangeImageName("pc_gear_" .. require("palcraft/strings").GearArt[id])
    return true
end
return M
