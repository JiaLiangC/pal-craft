local M = { Natures = {}, Abilities = {} }
local function nature(id, name, habit)
    M.Natures[id] = { id = id, name = name, habit = habit }
end
nature("diligent", "勤勉", "干完活拍拍工具，主动接下一单")
nature("steady", "稳重", "安静守岗，步态沉稳")
nature("lively", "活泼", "蹦跳迎接主人，展示收获")
nature("quiet", "安静", "独处时抬头致意")
nature("alert", "警觉", "敌人靠近时竖耳示警")
nature("brave", "勇敢", "遇险迎前一步")
nature("cautious", "谨慎", "雷雨时靠近火堆，闲暇找安全位")
nature("gluttonous", "贪吃", "闻到喜欢的料理摇尾期盼")
nature("nocturnal", "夜行", "黄昏精神十足")
nature("curious", "好奇", "指向稀有资源与新建筑")
nature("stubborn", "倔强", "专注目标，不轻言退缩")
nature("gentle", "温柔", "陪伴伤员与幼崽")
local function ability(id, name, color, description, effects)
    M.Abilities[id] = { id = id, name = name, color = color, description = description, effects = effects }
end
ability("lumber_pro", "老林工", "white", "伐木与采矿效率 +15%", { chop = 1.15, mine = 1.15 })
ability("swift_foot", "飞毛腿", "white", "移动速度 +15%", { move = 1.15 })
ability("huge_power", "大力士", "blue", "工作载货量 +25%，攻击 +10%", { cargo = 1.25, damage = 1.1 })
ability("frugal", "省力手", "white", "干活心情消耗 -20%，工具消耗 -15%", { mood_drain = 0.8, tool_wear = 0.85 })
ability("pickup", "顺手拾遗", "white", "路过同类散落物时顺手捎带", { pickup = true })
ability("iron_gut", "铁胃", "white", "怪肉与生食不伤身、不扣心情", { iron_gut = true })
ability("glutton", "贪吃鬼", "blue", "干活与攻击 +20%，平时饭量 +25%", { work = 1.2, damage = 1.2, hunger = 1.25 })
ability("early_bird", "浅眠快充", "white", "回窝恢复速度 +30%", { rest = 1.3 })
ability("gourmet", "美食家", "purple", "喜爱料理或招牌菜使当天效率 +15%", { gourmet = true })
ability("night_owl", "夜猫子", "blue", "黄昏和夜间干活效率 +15%", { night_owl = true })
ability("lightning_rod", "避雷针", "purple", "雷雨不受惊、速度 +15%，雷伤减半", { lightning_rod = true, lightning_damage = 0.5, thunder_fear_immune = true })
ability("ice_coat", "冷链皮毛", "blue", "免疫严寒减速，食材变质 -25%", { cold_immune = true, perish = 0.75 })
ability("flame_body", "耐热体魄", "blue", "熔炉酷暑不掉状态，抗轻度灼烧", { heat_immune = true, light_burn_immune = true })
ability("flower_veil", "花间灵韵", "blue", "花田蜂箱附近干活 +15%，缓缓回心情", { flower_veil = true })
ability("sturdy", "铁壁", "blue", "最大生命 +15%，抗重击击退", { health = 1.15, knockback_resist = true })
ability("tough_claws", "尖牙利爪", "blue", "基础攻击 +12%，强化破甲", { damage = 1.12, armor_pierce = 0.1 })
ability("healer", "神医手", "purple", "治疗照料 +25%，25% 几率省 1 蜂蜜", { healing = 1.25, care = 1.25, honey_save = 0.25 })
ability("loyal_guard", "忠心护主", "purple", "主人血量低于 50% 时加速 20% 并驰援", { loyal_guard = true })
ability("lunar_grace", "月神眷顾", "gold", "月圆或月岛全能力 +20%，免月灵干扰", { lunar_grace = true, gestalt_immune = true })
ability("planar_bond", "位面亲和", "gold", "普攻附加 6 点位面伤害", { planar_damage = 6 })

-- Filter new rolls and inheritance, not old v4 records. Dual-purpose traits
-- still help a butterfly at work even though its combat budget stays zero.
local combatOnly = { tough_claws = true, planar_bond = true, loyal_guard = true, healer = true }
function M.AllowsAbility(species_id, id)
    return M.Abilities[id] ~= nil and not (species_id == "butterfly" and combatOnly[id])
end
local nature_ids, ordinary, butterfly = {}, {}, {}
for id in pairs(M.Natures) do nature_ids[#nature_ids + 1] = id end
for id, d in pairs(M.Abilities) do if d.color ~= "gold" then ordinary[#ordinary + 1] = id end end
table.sort(nature_ids)
table.sort(ordinary)
for _, id in ipairs(ordinary) do
    if M.AllowsAbility("butterfly", id) then butterfly[#butterfly + 1] = id end
end
function M.CleanNature(id) return type(id) == "string" and M.Natures[id] ~= nil and id or nil end
function M.CleanAbilities(list)
    if type(list) ~= "table" then return nil end
    local result, seen, count = {}, {}, 0
    for k, id in pairs(list) do
        if type(k) ~= "number" or k % 1 ~= 0 or k < 1 or k > 2 or not M.Abilities[id] or seen[id] then return nil end
        result[k], seen[id], count = id, true, count + 1
    end
    if count < 1 or count > 2 or result[1] == nil or (count == 2 and result[2] == nil) then return nil end
    return result
end
function M.RollWild(species_id, world_ctx)
    if TheWorld and TheWorld.ismastersim == false then return nil, "SERVER_ONLY" end
    if not require("palcraft/species").Get(species_id) then return nil, "SPECIES" end
    local ctx = world_ctx or {}
    local random = ctx.random or math.random
    local special = ctx.fullmoon and "lunar_grace" or (ctx.thunderstorm and "lightning_rod")
        or (ctx.winternight and "ice_coat") or (ctx.heatwave and "flame_body")
    local pool = species_id == "butterfly" and butterfly or ordinary
    return { nature = nature_ids[random(#nature_ids)], abilities = { special or pool[random(#pool)] },
        shiny = random(ctx.stray and 50 or 200) == 1 }
end
local aliases = { combat = "damage", carry = "cargo", work_sanity = "mood_drain", rest_sanity = "rest", wear = "tool_wear", planar = "planar_damage" }
local additive = { planar_damage = true, armor_pierce = true, honey_save = true, mood_regen = true }
local flags = { pickup = true, iron_gut = true, cold_immune = true, heat_immune = true, light_burn_immune = true,
    knockback_resist = true, thunder_fear_immune = true, gestalt_immune = true,
    gourmet = true, night_owl = true, lightning_rod = true, flower_veil = true, loyal_guard = true, lunar_grace = true }
function M.GetEffect(inst, key)
    key = aliases[key] or key
    local g = inst.components and inst.components.pal_genetics or inst
    local list = g.abilities or {}
    local value = additive[key] and 0 or 1
    if flags[key] then value = false end
    local ctx = require("palcraft/ecology").Context(inst)
    for _, id in ipairs(list) do
        local def = M.Abilities[id]
        local effect = def and def.effects[key]
        if flags[key] then value = value or effect == true
        elseif effect then value = additive[key] and value + effect or value * effect end
        if key == "work" then
            if id == "night_owl" and (ctx.night or ctx.dusk) then value = value * 1.15 end
            local career = g.career or inst.career or {}
            local day = TheWorld and TheWorld.state.cycles or inst.xp_day or 0
            if id == "gourmet" and career.meal_day == day then value = value * 1.15 end
            if id == "flower_veil" and ctx.flower_area then value = value * 1.15 end
        end
        if key == "mood_regen" and id == "flower_veil" and ctx.flower_area then value = value + 4 end
        if key == "move" and id == "lightning_rod" and ctx.thunderstorm then value = value * 1.15 end
        if key == "move" and id == "loyal_guard" then
            local companion = inst.components and inst.components.pal_companion
            local owner = companion and companion:GetOwnerPlayer()
            if owner and owner.components.health:GetPercent() < 0.5 then value = value * 1.2 end
        end
        if id == "lunar_grace" and (ctx.fullmoon or ctx.moonisland)
            and (key == "work" or key == "damage" or key == "health" or key == "move" or key == "healing" or key == "care" or key == "cargo") then
            value = value * 1.2
        end
    end
    return value
end
return M
