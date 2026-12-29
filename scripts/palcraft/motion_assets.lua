-- A single inventory feeds early UI preload and per-prefab declarations.
-- Only registered builds and their own clips are dependencies.
local bank = require("palcraft/motion_bank")
local appearance = require("palcraft/appearance")
local M = {}

function M.ForSpecies(def)
    local id, names = def.id, {}
    local function add(name) names[#names+1] = name end
    local body = "pc_buddy_"..id
    if appearance.IsHound(id) then
        add(appearance.Hound.bank.."_basic")
        add(appearance.Hound.builds[id])
        add("pc_canine_contract")
        if id == "hound" then add("pc_hound_leaders") end
    elseif id == "beefalo" then
        add("beefalo_basic")
        add("beefalo_actions")
        add(appearance.Beefalo.build)
        add(appearance.Beefalo.outfit)
    else
        add(body)
        add(body.."_shiny")
        for _, form in ipairs(def.forms or {}) do add(body.."_"..form.id) end
        local rig = bank.Rigs[id]
        if rig then
            for _, pack in ipairs(rig.assets) do add(pack) end
            if id == "pigman" then
                add("pig_build")
                add("werepig_build")
                add("pc_swine_contract")
            elseif id == "bee" then
                add("bee_build")
                add("pc_honey_contract")
            else
                add(rig.skin)
                add(rig.shiny)
                for _, form in ipairs(def.forms or {}) do add(assert(rig.forms[form.id])) end
            end
        end
    end
    return names
end

function M.All()
    local species = require("palcraft/species")
    local inventory, seen = {}, {}
    for _, id in ipairs(species.Ordered) do
        for _, name in ipairs(M.ForSpecies(species.Get(id))) do
            if not seen[name] then
                seen[name] = true
                inventory[#inventory+1] = name
            end
        end
    end
    return inventory
end

return M
