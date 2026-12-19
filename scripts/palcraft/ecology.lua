local M, profiles = {}, {}
local function add(ids, diet, activity, foods, extra)
    for _, id in ipairs(ids) do
        local p = {}
        for k, v in pairs(extra or {}) do p[k] = v end
        p.diet, p.activity, p.foods = diet, activity, foods
        p.nocturnal = activity == "night" or activity == "cave"
        profiles[id] = p
    end
end
add({ "pigman" }, "omnivore", "day", { "meatballs", "meat_cooked" })
add({ "rabbit" }, "herbivore", "day", { "carrot_cooked", "berries" })
add({ "grassgekko" }, "herbivore", "day", { "berries_cooked", "fruitmedley" })
add({ "otter" }, "carnivore", "dusk", { "fishmeat_cooked", "fishsticks" }, { water = true })
add({ "hound", "firehound", "icehound" }, "carnivore", "all", { "meat_cooked", "meatballs" })
add({ "penguin" }, "carnivore", "day", { "fishmeat_small_cooked", "icecream" })
add({ "rocky" }, "mineral", "cave", { "rocks", "flint" })
add({ "rook" }, "mechanical", "all", { "gears", "slurtleslime" })
add({ "spider_warrior" }, "carnivore", "night", { "monstermeat_cooked", "meatballs" })
add({ "tallbird" }, "omnivore", "day", { "seeds", "tallbirdegg_cooked" })
add({ "leif" }, "herbivore", "all", { "fruitmedley", "dragonpie" })
add({ "lavae" }, "fuel", "all", { "ash", "charcoal" })
add({ "frostfirehound" }, "omnivore", "all", { "icecream", "hotchili" })
add({ "bunnyman" }, "herbivore", "night", { "carrot_cooked", "ratatouille" })
add({ "beefalo" }, "herbivore", "day", { "cutgrass", "dragonpie" })
add({ "mole" }, "mineral", "dusk", { "flint", "rocks" }, { shallow = true })
add({ "crow" }, "seeds", "day", { "seeds", "corn" })
add({ "butterfly" }, "nectar", "day", { "petals", "honey" })
add({ "bee" }, "herbivore", "day", { "honey", "pumpkincookie" })
add({ "lightninggoat" }, "herbivore", "day", { "cutgrass", "carrot_cooked" })
add({ "catcoon" }, "carnivore", "day", { "fishmeat_small_cooked", "meatballs" })
add({ "moonmoth" }, "nectar", "all", { "petals", "honey" }, { moonlight = true })
add({ "saladmander" }, "herbivore", "all", { "berries", "dragonpie" }, { heat_food = true })
add({ "shadow_monkey" }, "herbivore", "cave", { "cave_banana", "cave_banana_cooked" })
add({ "cave_bat" }, "carnivore", "cave", { "monstermeat", "monstermeat_cooked" })
local materials = {
    rocks = { diet = "mineral", hunger = 8 }, flint = { diet = "mineral", hunger = 6 },
    nitre = { diet = "mineral", hunger = 6 }, gears = { diet = "mechanical", hunger = 25 },
    slurtleslime = { diet = "mechanical", hunger = 12 }, ash = { diet = "fuel", hunger = 8 },
    charcoal = { diet = "fuel", hunger = 15 }, log = { diet = "fuel", hunger = 12 },
    cutgrass = { diet = "herbivore", hunger = 6 }, petals = { diet = "nectar", hunger = 6 },
}
function M.Get(id) return profiles[id] end
function M.IsFavorite(id, prefab)
    for _, name in ipairs(profiles[id] and profiles[id].foods or {}) do if name == prefab then return true end end
    return false
end
function M.IsSpecialFood(prefab) return materials[prefab] ~= nil end
function M.CanMaterial(id, prefab)
    local p, m = profiles[id], materials[prefab]
    return p ~= nil and m ~= nil and p.diet == m.diet
end
function M.FoodValues(inst, food)
    local id = inst.pal_species.id
    local p, material = profiles[id], materials[food.prefab]
    if not p then return nil end
    if M.CanMaterial(id, food.prefab) then return { hunger = material.hunger, mood = 2, health = 0, material = true } end
    local edible = food.components and food.components.edible
    if not edible then return nil end
    local ft = edible.foodtype
    local plant = ft == "VEGGIE" or ft == "SEEDS" or ft == "GOODIES" or ft == "GENERIC"
    local allowed = M.IsFavorite(id, food.prefab) or (food.HasTag and food:HasTag("pal_feed"))
        or (p.diet == "herbivore" and plant) or (p.diet == "carnivore" and (ft == "MEAT" or ft == "GENERIC"))
        or (p.diet == "omnivore" and (plant or ft == "MEAT")) or (p.diet == "seeds" and ft == "SEEDS")
        or (p.diet == "nectar" and ft == "GOODIES")
    if not allowed then return nil end
    return { hunger = edible:GetHunger(inst), mood = edible:GetSanity(inst), health = edible:GetHealth(inst) }
end
function M.Context(inst)
    if inst.pal_world_context then return inst.pal_world_context end
    local time = GetTime and GetTime() or 0
    if inst._pal_ecology_context and time - inst._pal_ecology_context.time < 2 then return inst._pal_ecology_context end
    local s = TheWorld and TheWorld.state or {}
    local ctx = { rain = s.israining == true, night = s.isnight == true, dusk = s.isdusk == true,
        fullmoon = s.moonphase == "full", temperature = s.temperature or 20,
        cave = TheWorld and TheWorld.HasTag and TheWorld:HasTag("cave") or false,
        thunderstorm = s.israining == true and (s.precipitationrate or 0) >= 0.5,
        winter = s.season == "winter", summer = s.season == "summer", time = time }
    ctx.winternight, ctx.heatwave = ctx.winter and ctx.night, ctx.summer and ctx.temperature >= 70
    ctx.dark = ctx.night or ctx.cave
    if inst.Transform and TheWorld and TheWorld.Map then
        local x, y, z = inst.Transform:GetWorldPosition()
        local map = TheWorld.Map
        ctx.water = map:IsOceanAtPoint(x + 6, y, z) or map:IsOceanAtPoint(x - 6, y, z)
            or map:IsOceanAtPoint(x, y, z + 6) or map:IsOceanAtPoint(x, y, z - 6)
        ctx.moonisland = inst.HasTag and inst:HasTag("lunar_island") or false
        local node = map.NodeAtPoint and map:NodeAtPoint(x, y, z)
        for _, id in ipairs(node and node.tags or {}) do if id == "lunacyarea" then ctx.moonisland = true end end
        if TheSim then
            ctx.flower_area = #TheSim:FindEntities(x, y, z, 4, nil, { "INLIMBO" }, { "flower", "farm_plant", "beebox" }) > 0
            if inst.pal_species and inst.pal_species.temperature_forms then
                for _, heat in ipairs(TheSim:FindEntities(x, y, z, 4, nil, { "INLIMBO" }, { "fire", "campfire" })) do
                    local c = heat.components or {}
                    if c.burnable and c.burnable:IsBurning() or c.fueled and c.fueled:GetPercent() > 0 then ctx.near_heat = true break end
                end
            end
        end
    end
    inst._pal_ecology_context = ctx
    return ctx
end
function M.WorkMultiplier(inst)
    local p, ctx = profiles[inst.pal_species.id], M.Context(inst)
    return p and p.water and ctx.water and 1.1 or 1
end
function M.CombatMultiplier() return 1 end
local surface = { rock1 = true, rock_flintless = true, rock_ice = true, rock_avocado_fruit = true }
local hard = { rock2 = true, rock_moon = true, moonglass_rock = true, moonglass_rock_fused = true, pc_pal_vein = true }
function M.HardRock(target) return hard[target.prefab] == true end
function M.AllowsTarget(inst, kind, target)
    if kind ~= "mine" then return true end
    local p = profiles[inst.pal_species.id]
    if p and p.shallow then return surface[target.prefab] == true end
    local grade = M.HardRock(target) and 3 or 1
    return (inst.pal_species.work_roles.mine or 0) >= grade
end
function M.WorkCap() return 2.2 end
return M
