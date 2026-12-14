local UI = require("palcraft/forgeui")
local M = {}

local function search(slots, predicate)
    for _, item in pairs(slots or {}) do
        if item:IsValid() then
            if item.components.pal_capture and predicate(item) then return item end
            if item.prefab == "pc_sphere_bag" and item.components.container then
                local sphere = search(item.components.container.slots, predicate)
                if sphere then return sphere end
            end
        end
    end
end

function M.Find(player, predicate)
    local inventory = player.components.inventory
    if not inventory then return end
    local backpack = inventory:GetOverflowContainer()
    return search({ inventory.activeitem }, predicate)
        or search(inventory.itemslots, predicate)
        or search(backpack and backpack.slots, predicate)
end

function M.Install(env)
    local G = env.GLOBAL
    G.STRINGS.NAMES.PC_SPHERE_BAG = "伙伴球袋"
    G.STRINGS.RECIPE_DESC.PC_SPHERE_BAG = "能装九颗捕捉球，随身右键打开。"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.PC_SPHERE_BAG = "九个隔间，省得捕捉球撞来撞去。"
    local icon = UI.tex("cargo")
    env.RegisterInventoryItemAtlas(UI.atlas, icon)
    env.AddRecipe2("pc_sphere_bag", {
        env.Ingredient("cutgrass", 6), env.Ingredient("rope", 2), env.Ingredient("silk", 2),
    }, G.TECH.SCIENCE_ONE, { atlas = UI.atlas, image = icon }, { "TOOLS", "MAGIC" })
end

return M
