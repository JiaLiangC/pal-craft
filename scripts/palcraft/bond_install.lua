local data = require("palcraft/bond_data")
local UI = require("palcraft/forgeui")
local M = {}

function M.Install(env)
    local G = env.GLOBAL
    local namespace = env.modname
    env.AddModRPCHandler(namespace, "PAL_INHERIT", function(player, inst, slot)
        if not player or not player:IsValid() or (player._pal_inherit_next or 0) > G.GetTime() then return end
        if type(inst) ~= "table" or type(inst.IsValid) ~= "function" or not inst:IsValid()
            or inst.components == nil or inst.components.pal_nursery == nil then return end
        player._pal_inherit_next = G.GetTime() + .15
        local ok, reason = inst.components.pal_nursery:CycleParent(player, slot)
        if not ok and reason and player.components.talker then player.components.talker:Say(reason) end
    end)
    require("palcraft/network").CycleParent = function(inst, slot)
        G.SendModRPCToServer(G.MOD_RPC[namespace].PAL_INHERIT, inst, slot)
    end
    for _, id in ipairs(data.Ordered) do
        local spec, upper = data.Gear[id], string.upper(id)
        G.STRINGS.NAMES[upper] = spec.name
        G.STRINGS.RECIPE_DESC[upper] = spec.effect
        G.STRINGS.CHARACTERS.GENERIC.DESCRIBE[upper] = "伙伴专用 · " .. spec.effect
        local ingredients = {}
        for _, part in ipairs(spec.cost) do
            ingredients[#ingredients + 1] = env.Ingredient(part[1], part[2])
        end
        local image = UI.tex(id:sub(4))
        env.RegisterInventoryItemAtlas(UI.atlas, image)
        env.AddRecipe2(id, ingredients, spec.slot == "tool" and G.TECH.SCIENCE_ONE or G.TECH.SCIENCE_TWO,
            { atlas = UI.atlas, image = image }, { "TOOLS", "MAGIC" })
    end
end

return M
