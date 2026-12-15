local gear = require("palcraft/pal_gear")
local strings = require("palcraft/strings")
local UI = require("palcraft/forgeui")
local M = {}
function M.CanCraft(player, id)
    local definition = gear.Gear[id] or require("palcraft/tuning").SPHERES[id]
    if not definition or not player then return false end
    local ok, reason = gear.Meets(gear.ProgressFor(player), definition.bosses_all, definition.bosses_any)
    if not ok then return false, reason end
    local inv = player.components.inventory
    if inv then
        for _, slots in ipairs({ inv.itemslots or {}, { inv:GetActiveItem() }, inv:GetOverflowContainer() and inv:GetOverflowContainer().slots or {} }) do
            for _, item in pairs(slots) do
                if item.prefab == "pc_pal_sphere" and item.components.pal_capture
                    and (item.components.pal_capture.record or item.components.pal_capture.binding or item.components.pal_capture._flight) then
                    if require("palcraft/tuning").SPHERES[id] and id ~= "pc_pal_sphere" then return false, "EMPTY_UNBOUND_SPHERE_REQUIRED" end
                end
            end
        end
    end
    return true
end
function M.Install(env)
    local G = env.GLOBAL
    local function recipe(id, spec, art)
        local ingredients = {}
        for _, part in ipairs(spec.cost) do ingredients[#ingredients + 1] = env.Ingredient(part[1], part[2]) end
        local atlas, texture = UI.Resolve(art)
        env.AddRecipe2(id, ingredients, G.TECH[spec.tech], { atlas = atlas, image = texture,
            nounlock = spec.tier == 4 or spec.bosses_all ~= nil,
            canbuild = function(_, player) return M.CanCraft(player, id) end }, { "TOOLS", "MAGIC" })
    end
    for _, id in ipairs(gear.Ordered) do recipe(id, gear.Gear[id], "gear_" .. id) end
    for _, id in ipairs({ "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere" }) do
        recipe(id, require("palcraft/tuning").SPHERES[id], "sphere_" .. strings.SphereArt[id])
    end
    env.AddRecipe2("pc_pal_ration", { env.Ingredient("berries", 3), env.Ingredient("seeds", 3) }, G.TECH.SCIENCE_ONE,
        { numtogive = 4, atlas = UI.atlas, image = UI.tex("ration") }, { "FOOD" })
    env.AddRecipe2("pc_tribute_crate", { env.Ingredient("boards", 1), env.Ingredient("rope", 1) }, G.TECH.SCIENCE_TWO,
        { atlas = UI.atlases.inventory, image = "pc_prop_pigking_crate.tex" }, { "STRUCTURES" })
    env.AddRecipe2("pc_ley_essence", { env.Ingredient("nightmarefuel", 2), env.Ingredient("livinglog", 1), env.Ingredient("charcoal", 4) }, G.TECH.SCIENCE_TWO,
        { atlas = "images/inventoryimages.xml", image = "goldnugget.tex" }, { "REFINE" })
    env.AddComponentPostInit("builder", function(builder)
        for _, name in ipairs({ "CanBuild", "DoBuild" }) do
            local original = builder[name]
            if original then builder[name] = function(self, id, ...)
                if gear.Gear[id] or require("palcraft/tuning").SPHERES[id] then
                    local ok, reason = M.CanCraft(self.inst, id)
                    if not ok then return false, reason end
                end
                return original(self, id, ...)
            end end
        end
    end)
end
return M
