local gear = require("palcraft/pal_gear")
local strings = require("palcraft/strings")
local UI = require("palcraft/forgeui")
local items = require("palcraft/items")
local M = {}
function M.EmptySpheres(player)
    local result = {}
    items.Visit(player.components.inventory, function(item)
        local capture = item.components.pal_capture
        if item.prefab == "pc_pal_sphere" and capture and not capture.record and not capture.binding and not capture._flight
            and not capture._busy and not item.components.inventoryitem.islockedinslot then result[#result + 1] = item end
    end)
    table.sort(result, function(a, b) return a.GUID < b.GUID end)
    return result
end
local function usesSphere(id)
    return require("palcraft/tuning").SPHERES[id] ~= nil and id ~= "pc_pal_sphere"
end
function M.CanCraft(player, id)
    local definition = gear.Gear[id] or require("palcraft/tuning").SPHERES[id]
    if not definition or not player then return false end
    local ok, reason = gear.Meets(gear.ProgressFor(player), definition.bosses_all, definition.bosses_any)
    if not ok then return false, reason end
    if usesSphere(id) and #M.EmptySpheres(player) == 0 then return false, "EMPTY_UNBOUND_SPHERE_REQUIRED" end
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
        { numtogive = 4, atlas = UI.atlases.inventory, image = "pc_pal_ration.tex" }, { "FOOD" })
    env.AddRecipe2("pc_tribute_crate", { env.Ingredient("boards", 1), env.Ingredient("rope", 1) }, G.TECH.SCIENCE_TWO,
        { atlas = UI.atlases.inventory, image = "pc_prop_pigking_crate.tex" }, { "STRUCTURES" })
    env.AddRecipe2("pc_ley_essence", { env.Ingredient("nightmarefuel", 2), env.Ingredient("livinglog", 1), env.Ingredient("charcoal", 4) }, G.TECH.SCIENCE_TWO,
        { atlas = UI.atlases.inventory, image = "pc_ley_essence.tex" }, { "REFINE" })
    env.AddComponentPostInit("builder", function(builder)
        local ingredients = builder.GetIngredients
        if ingredients then builder.GetIngredients = function(self, id, ...)
            local result = ingredients(self, id, ...)
            if usesSphere(id) and type(result) == "table" then
                local sphere = M.EmptySpheres(self.inst)[1]
                -- DST RemoveIngredients consumes this entity/count map. Replace
                -- only the sphere selection, leaving native discounts and costs intact.
                result.pc_pal_sphere = sphere and { [sphere] = 1 } or {}
            end
            return result
        end end
        for _, name in ipairs({ "CanBuild", "DoBuild" }) do
            local method, original = name, builder[name]
            if original then builder[name] = function(self, id, ...)
                if gear.Gear[id] or require("palcraft/tuning").SPHERES[id] then
                    local ok, reason = M.CanCraft(self.inst, id)
                    if not ok then return false, reason end
                end
                if method == "DoBuild" and usesSphere(id) then
                    if self._pc_sphere_crafting then return false, "BUSY" end
                    local inv = self.inst.components.inventory
                    local consume = inv.ConsumeByName
                    self._pc_sphere_crafting = true
                    inv.ConsumeByName = function(component, prefab, amount, ...)
                        if prefab ~= "pc_pal_sphere" then return consume(component, prefab, amount, ...) end
                        local candidates = M.EmptySpheres(self.inst)
                        if #candidates < amount then return false end
                        for i = 1, amount do local piece = items.TakeOne(candidates[i]) if not piece then return false end piece:Remove() end
                        return true
                    end
                    local result = { pcall(original, self, id, ...) }
                    inv.ConsumeByName, self._pc_sphere_crafting = consume, nil
                    if not result[1] then error(result[2], 0) end
                    return unpack(result, 2)
                end
                return original(self, id, ...)
            end end
        end
    end)
end
return M
