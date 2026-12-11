local M = {}
local profiles = {
    grassgekko = { diet = "herbivore", foods = { "berries_cooked", "fruitmedley" }, rain = "likes", carry = 4,
        strength = "擅长播种，喜欢湿润农田", weakness = "拒绝肉食；高温干旱时劳动较慢" , hot = true },
    rabbit = { diet = "herbivore", foods = { "carrot_cooked", "berries" }, carry = 4, retreat = 0.4,
        strength = "耗粮低，适合小片浆果采集", weakness = "载重小；低血量时停止协战" },
    otter = { diet = "carnivore", foods = { "fishmeat_cooked", "fishsticks" }, water = true, carry = 8,
        strength = "近水收割高效，可兼顾少量搬运", weakness = "远离水边效率降低；不适合大宗运输" },
    hound = { diet = "carnivore", foods = { "meat_cooked", "meatballs" }, pack = true, carry = 4,
        strength = "群居守卫，与同伴协战更强", weakness = "不能生产；独处时攻击较弱" },
    firehound = { diet = "carnivore", foods = { "meat_cooked", "hotchili" }, rain = "dislikes", carry = 4,
        strength = "专业生火，可辅助初级冶炼", weakness = "雨天效率降低；冶炼成长上限低" },
    icehound = { diet = "carnivore", foods = { "fishmeat_cooked", "icecream" }, hot = true, carry = 4,
        strength = "专业灭火，可临时制冷", weakness = "高温时效率降低；辅助制冷不能完全保鲜" },
    penguin = { diet = "carnivore", foods = { "fishmeat_small_cooked", "icecream" }, cold = true, hot = true, carry = 4,
        strength = "专职制冷，三级岗位可停止腐败", weakness = "不灭火；高温下效率降低" },
    rocky = { diet = "mineral", foods = { "rocks", "flint", "taffy" }, shade = true, carry = 4,
        strength = "专精采矿，耐久高", weakness = "移动慢；不伐木、不承担散物运输" },
    rook = { diet = "mechanical", foods = { "gears", "nightmarefuel", "taffy" }, rain = "dislikes", carry = 4,
        strength = "专精伐木，可成排撞倒树木", weakness = "维护昂贵；雨天效率低，采矿仅初级" },
    spider_warrior = { diet = "carnivore", foods = { "monstermeat_cooked", "meatballs" }, nocturnal = true, shade = true, carry = 4,
        strength = "夜间守卫，暗处攻击更强", weakness = "日光下攻击减弱；没有生产职能" },
    tallbird = { diet = "omnivore", foods = { "seeds", "tallbirdegg_cooked" }, solitary = true, carry = 4,
        strength = "强力单独守卫，能做少量收割", weakness = "周围同伴过多时不满、攻击降低" },
    leif = { diet = "herbivore", foods = { "fruitmedley", "dragonpie" }, rain = "likes", hot = true, carry = 4,
        strength = "专精浇水，提供局部湿润", weakness = "拒绝肉食；不承担伐木，移动较慢" },
    lavae = { diet = "omnivore", foods = { "hotchili", "meatballs" }, rain = "dislikes", warm = true, carry = 4,
        strength = "专职冶炼，喜欢温暖岗位", weakness = "怕雨；辅助生火只有一级" },
    frostfirehound = { diet = "carnivore", foods = { "icecream", "hotchili" }, unstable = true, carry = 4,
        strength = "可切换生火与制冷两个岗位", weakness = "两项都止于二级；换岗需要调适，不能兼任灭火或冶炼" },
    pigman = { diet = "omnivore", foods = { "meatballs", "meat_cooked" }, pack = true, carry = 8,
        strength = "专业伐木，能顺路少量搬运", weakness = "不采矿；独处时劳动效率降低" },
    bunnyman = { diet = "herbivore", foods = { "carrot_cooked", "ratatouille" }, nocturnal = true, shade = true, carry = 4,
        strength = "夜间收割农作物，可辅助照料", weakness = "拒绝肉食；日照下劳动较慢" },
    beefalo = { diet = "herbivore", foods = { "cutgrass", "dragonpie" }, carry = 40, cold = true, hot = true,
        strength = "专职大宗运输，一次最多搬四十件", weakness = "耗粮高、移动慢；没有采集或战斗专精" },
    mole = { diet = "mineral", foods = { "flint", "rocks", "taffy" }, nocturnal = true, shade = true, carry = 4,
        strength = "低后勤的浅层矿工", weakness = "不搬运；不能开采金矿、月亮玻璃矿和再生矿脉", shallow = true },
    crow = { diet = "omnivore", foods = { "seeds", "corn" }, carry = 5, rain = "dislikes", retreat = 0.5,
        strength = "移动快，适合轻型搬运与零散浆果", weakness = "一次只搬五件，雨天效率低，血量低时停战" },
    butterfly = { diet = "herbivore", foods = { "petals", "fruitmedley" }, rain = "dislikes", carry = 4, retreat = 0.6,
        strength = "低消耗照料农田，能做少量浇水", weakness = "怕雨、脆弱；不能播种或采蜜" },
    bee = { diet = "herbivore", foods = { "honey", "pumpkincookie" }, cold_bad = true, rain = "dislikes", carry = 4,
        strength = "专职采蜜，不抢其他农田工作", weakness = "怕冷怕雨；采蜜还要消耗木炭" },
    lightninggoat = { diet = "herbivore", foods = { "cutgrass", "carrot_cooked" }, rain = "likes", carry = 10,
        strength = "雨天守卫较强，可辅助搬运", weakness = "干燥天气协战较弱；搬运能力有限" },
    catcoon = { diet = "carnivore", foods = { "fishmeat_small_cooked", "meatballs" }, solitary = true, carry = 4,
        strength = "专职浆果采集，喜欢清静", weakness = "不运输、不巡逻；周围同伴过多时效率降低" },
}
local special = {
    rocks = { hunger = 8, sanity = 2, health = 0, diet = "mineral" },
    flint = { hunger = 6, sanity = 1, health = 0, diet = "mineral" },
    cutgrass = { hunger = 3, sanity = 0, health = 0, diet = "herbivore", species = { beefalo = true, lightninggoat = true } },
    gears = { hunger = 25, sanity = 8, health = 0, diet = "mechanical" },
    nightmarefuel = { hunger = 8, sanity = 5, health = 0, diet = "mechanical" },
}
function M.Get(id) return profiles[id] end
function M.IsFavorite(id, prefab)
    for _, name in ipairs(profiles[id].foods) do if name == prefab then return true end end
    return false
end
function M.IsSpecialFood(prefab) return special[prefab] ~= nil end
function M.CanMaterial(id, prefab)
    local value = special[prefab]
    return value ~= nil and value.diet == profiles[id].diet and (value.species == nil or value.species[id] == true)
end
function M.FoodValues(inst, food)
    local profile = profiles[inst.pal_species.id]
    local material = special[food.prefab]
    if M.CanMaterial(inst.pal_species.id, food.prefab) then
        return { hunger = material.hunger, sanity = material.sanity, health = material.health, material = true }
    end
    local edible = food.components.edible
    if edible == nil then return nil end
    local allowed = food:HasTag("pal_feed") or M.IsFavorite(inst.pal_species.id, food.prefab)
    local plant = edible.foodtype == "VEGGIE" or edible.foodtype == "SEEDS" or edible.foodtype == "GOODIES" or edible.foodtype == "GENERIC"
    if profile.diet == "herbivore" then allowed = allowed or plant end
    if profile.diet == "carnivore" then allowed = allowed or edible.foodtype == "MEAT" or edible.foodtype == "GENERIC" end
    if profile.diet == "omnivore" then allowed = allowed or plant or edible.foodtype == "MEAT" end
    if not allowed then return nil end
    return { hunger = edible:GetHunger(inst), sanity = edible:GetSanity(inst), health = edible:GetHealth(inst) }
end
function M.Context(inst)
    local cached = inst._pal_ecology_context
    if cached ~= nil and GetTime() - cached.time < 5 then return cached end
    local x, y, z = inst.Transform:GetWorldPosition()
    local profile = profiles[inst.pal_species.id]
    local context = { time = GetTime(), rain = TheWorld.state.israining, night = TheWorld.state.isnight,
        temperature = TheWorld.state.temperature or 20, nearby = inst.components.pal_career ~= nil and inst.components.pal_career.nearby or 0 }
    if profile.shade then context.dark = context.night or TheSim:GetLightAtPoint(x, y, z) < 0.15 end
    if profile.water then
        local map = TheWorld.Map
        context.water = map:IsOceanAtPoint(x + 6, y, z) or map:IsOceanAtPoint(x - 6, y, z)
            or map:IsOceanAtPoint(x, y, z + 6) or map:IsOceanAtPoint(x, y, z - 6)
    end
    inst._pal_ecology_context = context
    return context
end
function M.WorkMultiplier(inst)
    local profile, context = profiles[inst.pal_species.id], M.Context(inst)
    local value = 1
    if profile.water then value = value * (context.water and 1.1 or 0.85) end
    if profile.rain == "likes" and context.rain then value = value * 1.1 end
    if profile.rain == "dislikes" and context.rain then value = value * 0.8 end
    if profile.hot and context.temperature > 35 then value = value * 0.8 end
    if profile.cold_bad and context.temperature < 5 then value = value * 0.75 end
    if profile.cold and context.temperature < 10 then value = value * 1.1 end
    if profile.warm and context.temperature >= 20 and context.temperature <= 35 then value = value * 1.1 end
    if profile.shade then value = value * (context.dark and 1.1 or 0.85) end
    if profile.pack then value = value * (context.nearby > 0 and 1.1 or 0.9) end
    if profile.solitary and context.nearby > 1 then value = value * 0.9 end
    return math.max(0.6, math.min(1.1, value))
end
function M.CombatMultiplier(inst)
    local id, context = inst.pal_species.id, M.Context(inst)
    if id == "spider_warrior" then return context.dark and 1.1 or 0.75 end
    if id == "hound" then return context.nearby > 0 and 1.1 or 0.85 end
    if id == "tallbird" and context.nearby > 1 then return 0.85 end
    if id == "lightninggoat" then return context.rain and 1.1 or 0.9 end
    return 1
end
function M.AllowsTarget(inst, kind, target)
    if kind == "mine" then
        local grades = { rock1 = 2, rock2 = 3, rock_moon = 3, rock_petrified_tree = 3,
            moonglass_rock = 3, moonglass_rock_fused = 3, pc_pal_vein = 3 }
        if (inst.pal_species.skills.mine or 0) < (grades[target.prefab] or 1) then return false end
    end
    if profiles[inst.pal_species.id].shallow and kind == "mine" then
        local allowed = { rock1 = true, rock_flintless = true, rock_ice = true, rock_avocado_fruit = true }
        if not allowed[target.prefab] then return false end
    end
    return true
end
function M.WorkCap(level) return level >= 3 and 2.5 or (level == 2 and 1.75 or 1.15) end
return M
