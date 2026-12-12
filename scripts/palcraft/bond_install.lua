local data = require("palcraft/bond_data")
local UI = require("palcraft/forgeui")
local M = {}

function M.Install(env)
    local G = env.GLOBAL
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
