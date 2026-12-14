local species = require("palcraft/species")
local M = { atlas = "images/pc_spheres.xml" }

local function icon(tier, id, filled)
    return (tier == 2 and "pc_relic_" or "pc_bound_") .. id .. (filled and "_in" or "_out")
end

function M.Install(env)
    local assets, asset = env.Assets, env.GLOBAL.Asset
    assets[#assets + 1] = asset("ATLAS", M.atlas)
    assets[#assets + 1] = asset("IMAGE", "images/pc_spheres.tex")
    for _, id in ipairs(species.Ordered) do
        for tier = 1, 2 do
            env.RegisterInventoryItemAtlas(M.atlas, icon(tier, id, true) .. ".tex")
            env.RegisterInventoryItemAtlas(M.atlas, icon(tier, id, false) .. ".tex")
        end
    end
end

function M.Apply(item, tier, id, filled)
    local inventory = item.components.inventoryitem
    if species.Get(id) then
        inventory.atlasname = M.atlas
        inventory:ChangeImageName(icon(tier, id, filled))
    else
        inventory.atlasname = "images/pc_forge.xml"
        local key = tier == 2 and "pc_ancient" or "pc_sphere"
        inventory:ChangeImageName(filled and key .. "_full" or key)
    end
end

return M
