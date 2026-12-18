local M = { Skills = {}, Books = {}, Ordered = {}, BossBooks = {} }
local function set(list)
    local result = {}
    for _, id in ipairs(list) do result[id] = true end
    return result
end
local function add(id, name, category, trigger, roles, cooldown, effect, options)
    local d = options or {}
    d.id, d.name, d.category, d.trigger = id, name, category, trigger
    d.roles, d.cooldown, d.description = set(roles), cooldown, effect
    M.Skills[id], M.Ordered[#M.Ordered + 1] = d, id
    local book = "pc_skillbook_" .. id
    M.Books[book] = { id = book, skill = id, tier = d.tier or 1, bosses_all = d.bosses_all,
        bosses_any = d.bosses_any, source = d.source or (d.tier and "boss" or "tribute") }
    for _, boss in ipairs(d.bosses_all or d.bosses_any or {}) do
        M.BossBooks[boss] = M.BossBooks[boss] or {}
        M.BossBooks[boss][#M.BossBooks[boss] + 1] = book
    end
end
add("work_chant", "干劲号子", "life", "work", { "chop" }, 0, "伐木提速 18%，鼓舞 6 格内同伴", { work = 1.18, aura_radius = 6 })
add("timber_combo", "连斧破木", "life", "work", { "chop" }, 0, "砍大树少挥 2 刀，顺手劈树根", { fewer_swings = 2, clear_stump = true })
add("replant", "顺手补种", "life", "work", { "chop", "plant", "tend", "harvest" }, 0, "完工顺手补种，遵守种子底线", { replant = true, source = "mentor" })
add("rock_smash", "重锤碎石", "life", "work", { "mine" }, 0, "采矿效率 +20%", { work = 1.2 })
add("ore_scent", "矿脉嗅觉", "life", "work", { "mine" }, 0, "优先高产矿点，15% 多 1 块矿石", { high_yield = true, bonus_drop = 0.15 })
add("bulk_haul", "大宗驮运", "life", "work", { "haul" }, 0, "合并顺路货，装卸快 25%", { merge_routes = true, handling = 1.25 })
add("rush_delivery", "急单飞奔", "life", "work", { "haul", "gather" }, 0, "配送药品口粮与告急物资时移速 +25%", { urgent_move = 1.25 })
add("fresh_saddle", "保鲜鞍囊", "life", "passive", { "haul", "gather", "harvest", "sort" }, 0, "背负食物腐败速度减半", { perish = 0.5 })
add("tidy_pickup", "顺手归拢", "life", "work", { "all_life" }, 0, "自动归拢 4 格内散落物", { pickup_radius = 4 })
add("hearth_cook", "灶火掌勺", "life", "work", { "kindle", "smelt" }, 0, "烹饪冶炼快 20%，出品易带营地香气", { work = 1.2, aroma = true })
add("frugal_recipe", "精打细算", "life", "work", { "kindle", "smelt" }, 0, "20% 几率省 1 份配料或燃料", { ingredient_save = 0.2 })
add("frost_firefight", "冰霜灭火", "life", "work", { "extinguish", "cool" }, 0, "连扑相邻火点，平日看护冰箱", { chain_extinguish = true, refrigerate = true })
add("honey_tend", "蜜香照料", "life", "work", { "plant", "water", "tend", "apiary" }, 0, "照料顺带催长花草，采蜜不惊蜂", { grow_flowers = true, bee_safe = true })
add("sample_sort", "样品整理", "life", "work", { "sort", "gather", "harvest", "fish", "haul" }, 0, "按箱内样品归类，优先抢收月光碎片", { sample_sort = true, charged_glass_priority = true })
add("pack_pounce", "群猎扑击", "combat", "active", { "attack" }, 6, "扑击威胁主人的目标并标记", { element = "dark", power = 1, mark = 6 })
add("shadow_fang", "影牙破甲", "combat", "active", { "attack" }, 8, "高防或标记目标受 135% 破甲伤害", { element = "dark", power = 1, conditional_power = 1.35, armor_pierce = 0.25, source = "ancient", level_alternative = 12 })
add("flame_combo", "炽焰连袭", "combat", "active", { "attack" }, 7, "两次火焰咬击，烧网不烧家", { element = "fire", power = 1.4, hits = 2, melt = true, burn_web = true })
add("firestorm", "烈焰风暴", "combat", "active", { "attack" }, 14, "范围高热爆发并融冻", { element = "fire", power = 1.8, radius = 3, melt = true, burn_web = true, tier = 3, bosses_all = { "dragonfly" } })
add("cold_breath", "寒流吐息", "combat", "active", { "control" }, 8, "扇形减速 30%，潮湿普通怪冻结", { element = "ice", power = 1, cone = true, radius = 3, slow = 0.7, duration = 4, freeze_wet = true })
add("ice_shatter", "碎冰重击", "combat", "active", { "attack", "control" }, 9, "对减速冻结目标 150% 重击", { element = "ice", power = 1, conditional_power = 1.5, tier = 2, bosses_all = { "deerclops" } })
add("thunder_interrupt", "雷鸣打断", "combat", "active", { "control" }, 8, "打断普通怪，雨天连锁 3 敌", { element = "thunder", power = 1, interrupt = true, chain = 3 })
add("thunder_descent", "苍雷降临", "combat", "active", { "control" }, 14, "范围落雷麻痹减速", { element = "thunder", power = 1.5, interrupt = true, radius = 3, slow = 0.7, duration = 4, tier = 2, bosses_all = { "moose" } })
add("horn_intercept", "铁角截击", "combat", "active", { "guard" }, 8, "吸引 3 格仇恨，替低血队友分伤", { element = "rock", power = 1, taunt = 3, share_damage = 0.2, duration = 4 })
add("rock_shell", "岩盾缩壳", "combat", "active", { "guard" }, 12, "缩壳 4 秒减伤 60%，保护身后队友", { element = "rock", reduction = 0.6, duration = 4, shield_allies = true })
add("thorn_aura", "反震荆棘", "combat", "passive", { "guard" }, 0, "反弹受击伤害 20%，减速近敌", { reflect = 0.2, slow = 0.9, tier = 2, bosses_all = { "antlion" } })
add("combo_slam", "连击重压", "combat", "active", { "attack", "guard" }, 10, "震晕普通怪并破甲", { element = "rock", power = 1.5, interrupt = true, armor_pierce = 0.2, tier = 2, bosses_all = { "bearger" } })
add("web_ambush", "织网伏击", "combat", "active", { "control" }, 9, "洒网减速 4 秒", { element = "dark", power = 0.8, slow = 0.6, duration = 4 })
add("honey_aid", "蜂蜜急救", "combat", "active", { "support" }, 6, "耗 1 蜂蜜，回复 4 格内低血友军 45% 生命，清减速", { honey = 1, heal = 0.45, radius = 4, cleanse_slow = true, friendly = true })
add("life_bloom", "生命绽放", "combat", "aura", { "support" }, 16, "耗 2 蜂蜜，友军持续回血 6 秒", { honey = 2, heal = 0.3, duration = 6, radius = 4, hot = true, friendly = true, tier = 3, bosses_all = { "beequeen" } })
add("agile_escape", "灵动脱身", "combat", "passive", { "all_combat" }, 20, "低于 35% 生命脱身，3 秒减伤 30%", { reduction = 0.3, duration = 3, health_below = 0.35, source = "growth", level_alternative = 5,
    bosses_any = { "klaus", "malbatross", "crabking", "sharkboi" } })
add("shadow_curtain", "暗影幕布", "endgame", "aura", { "all_combat" }, 18, "4 格队友获 6 秒位面减伤，挡一次重击 40%", { faction = "shadow", radius = 4, duration = 6, planar_defense = 10, heavy_block = 0.4, friendly = true, tier = 4, bosses_all = { "stalker_atrium" } })
add("despair_hammer", "绝望重锤", "endgame", "active", { "attack", "guard" }, 10, "高额位面暗影破甲猛击", { faction = "shadow", power = 1.5, planar = 18, armor_pierce = 0.3, tier = 4, bosses_all = { "daywalker" } })
add("void_raid", "虚空突袭", "endgame", "active", { "attack" }, 9, "闪避弹道并位面背刺，对月亮 +25%", { faction = "shadow", power = 1.5, planar = 16, versus_bonus = 0.25, projectile_dodge = true, tier = 4,
    bosses_all = { "shadowthrall" } })
add("abyss_devour", "深渊吞噬", "endgame", "active", { "attack", "control" }, 10, "位面暗影伤，吸血 25%，破防 4 秒", { faction = "shadow", power = 1.3, planar = 16, lifesteal = 0.25, vulnerability = 0.15, duration = 4, tier = 4, bosses_all = { "worm_boss" } })
add("enlightened_beam", "启迪光束", "endgame", "active", { "attack", "control" }, 10, "穿透月辉射线并照明，对暗影 +25%", { faction = "lunar", power = 1.4, planar = 16, versus_bonus = 0.25, beam = true, light = true, radius = 6, tier = 4, bosses_all = { "alterguardian_phase3" } })
add("crystal_burst", "晶霜爆裂", "endgame", "active", { "attack", "control" }, 12, "范围位面冰伤，获得临时冰盾", { faction = "lunar", element = "ice", power = 1.3, planar = 16, radius = 3, reduction = 0.2, duration = 4, tier = 4, bosses_all = { "mutateddeerclops" } })
add("lunar_stomp", "月震重踏", "endgame", "active", { "guard" }, 12, "位面月伤，5 秒抗击退并吸引仇恨", { faction = "lunar", element = "rock", power = 1.2, planar = 16, taunt = 4, knockback_resist = true, duration = 5, tier = 4, bosses_all = { "mutatedbearger" } })
add("lunar_shelter", "月华庇护", "endgame", "aura", { "support" }, 16, "驱毒雾恐惧酸雨，回血并获 6 秒位面减伤", { faction = "lunar", heal = 0.15, radius = 4, duration = 6, planar_defense = 10, cleanse = true, friendly = true, tier = 4, bosses_all = { "mutatedwarg" } })

local defaults = {
    pigman = { "work_chant", "timber_combo", "replant" }, rabbit = { "sample_sort", "tidy_pickup", "fresh_saddle" },
    grassgekko = { "honey_tend", "tidy_pickup", "replant" }, otter = { "sample_sort", "tidy_pickup", "fresh_saddle" },
    hound = { "pack_pounce", "agile_escape", "shadow_fang" }, firehound = { "hearth_cook", "tidy_pickup", "frugal_recipe" },
    icehound = { "frost_firefight", "tidy_pickup", "cold_breath" }, penguin = { "frost_firefight", "tidy_pickup", "agile_escape" },
    rocky = { "rock_smash", "tidy_pickup", "ore_scent" }, rook = { "work_chant", "timber_combo", "replant" },
    spider_warrior = { "web_ambush", "agile_escape", "cold_breath" }, tallbird = { "pack_pounce", "agile_escape", "shadow_fang" },
    leif = { "honey_tend", "tidy_pickup", "replant" }, lavae = { "hearth_cook", "tidy_pickup", "frugal_recipe" },
    frostfirehound = { "hearth_cook", "frost_firefight", "tidy_pickup" }, bunnyman = { "sample_sort", "tidy_pickup", "replant" },
    beefalo = { "bulk_haul", "rush_delivery", "fresh_saddle" }, mole = { "rock_smash", "tidy_pickup", "ore_scent" },
    crow = { "rush_delivery", "tidy_pickup", "fresh_saddle" }, butterfly = { "honey_tend", "tidy_pickup", "replant" },
    bee = { "honey_tend", "agile_escape", "honey_aid" }, lightninggoat = { "thunder_interrupt", "agile_escape", "web_ambush" },
    catcoon = { "sample_sort", "tidy_pickup", "fresh_saddle" }, moonmoth = { "lunar_shelter", "agile_escape", "honey_aid" },
    saladmander = { "flame_combo", "agile_escape", "shadow_fang" }, shadow_monkey = { "sample_sort", "agile_escape", "shadow_fang" },
    cave_bat = { "web_ambush", "agile_escape", "cold_breath" },
}
M.Defaults = defaults
M.CombatDefaults = {
    attack = { "pack_pounce", "agile_escape", "shadow_fang" }, guard = { "horn_intercept", "agile_escape", "rock_shell" },
    control = { "web_ambush", "agile_escape", "cold_breath" }, support = { "honey_aid", "agile_escape", "honey_tend" },
    rocky = { "rock_shell", "agile_escape", "horn_intercept" }, firehound = { "flame_combo", "agile_escape", "shadow_fang" },
    lavae = { "flame_combo", "agile_escape", "shadow_fang" }, icehound = { "cold_breath", "agile_escape", "web_ambush" },
    lightninggoat = { "thunder_interrupt", "agile_escape", "web_ambush" }, moonmoth = { "lunar_shelter", "agile_escape", "honey_aid" },
}
M.WorkDefaults = {
    tallbird = { "sample_sort", "tidy_pickup", "replant" }, lightninggoat = { "bulk_haul", "rush_delivery", "fresh_saddle" },
    moonmoth = { "honey_tend", "tidy_pickup", "replant" }, saladmander = { "sample_sort", "tidy_pickup", "fresh_saddle" },
    shadow_monkey = { "sample_sort", "rush_delivery", "fresh_saddle" }, cave_bat = { "tidy_pickup", "agile_escape", "web_ambush" },
}
function M.DefaultSkillFor(species_id, stage, mode)
    local index = (stage == "evolved" or stage == "ascended") and 3 or (stage == "morphed" and 2 or 1)
    local def = require("palcraft/species").Get(species_id)
    local list = defaults[species_id]
    if def and mode == "combat" and def.can_fight then list = M.CombatDefaults[species_id] or M.CombatDefaults[def.combat_role] end
    if mode == "work" and M.WorkDefaults[species_id] then list = M.WorkDefaults[species_id] end
    return list and list[index]
end
local function state(inst) return inst.components and inst.components.pal_genetics or inst end
local function growth(inst) local s = state(inst) return s.growth or s end
function M.SlotCount(inst)
    local g = growth(inst)
    if g.stage == "evolved" or g.stage == "ascended" then return 3 end
    return (g.level or 1) >= 5 and 2 or 1
end
function M.CleanList(list, maximum)
    if type(list) ~= "table" then return nil end
    local result, seen, count = {}, {}, 0
    for k, id in pairs(list) do
        if type(k) ~= "number" or k % 1 ~= 0 or k < 1 or k > maximum or not M.Skills[id] or seen[id] then return nil end
        result[k], seen[id], count = id, true, count + 1
    end
    for i = 1, count do if result[i] == nil then return nil end end
    return result
end
function M.Compatible(inst, skill_id)
    local skill = M.Skills[skill_id]
    local id = inst.pal_species and inst.pal_species.id or inst.species or state(inst).species
    local def = require("palcraft/species").Get(id)
    if not skill or not def then return false end
    if skill.category ~= "life" then
        if def.noncombatant or (skill.power and not def.can_fight) then return false end
        return skill.roles.all_combat == true or skill.roles[def.combat_role] == true
    end
    if skill.roles.all_life and def.cargo > 0 then return true end
    for role in pairs(def.work_roles) do if skill.roles[role] then return true end end
    return false
end
local function contains(list, id)
    for _, v in ipairs(list or {}) do if v == id then return true end end
    return false
end
function M.UnlockDefaults(inst)
    local s, g = state(inst), growth(inst)
    local id = inst.pal_species and inst.pal_species.id or inst.species or s.species
    s.skills, s.learned_skills = s.skills or {}, s.learned_skills or {}
    local count = M.SlotCount(inst)
    for i = 1, count do
        local stage = i == 3 and "evolved" or i == 2 and "morphed" or "stage1"
        local skill = M.DefaultSkillFor(id, stage, s.career and s.career.mode)
        if skill and not contains(s.learned_skills, skill) then s.learned_skills[#s.learned_skills + 1] = skill end
        if skill and #s.skills < i and not contains(s.skills, skill) then s.skills[#s.skills + 1] = skill end
    end
end
function M.SetMode(inst, mode)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if mode ~= "work" and mode ~= "combat" then return false, "MODE" end
    local s = state(inst)
    local id = inst.pal_species and inst.pal_species.id or inst.species
    local def = require("palcraft/species").Get(id)
    if not def or mode == "work" and def.cargo == 0 or mode == "combat" and not def.can_fight then return false, "ROLE" end
    s.career = s.career or {}
    s.career.mode, s.skills = mode, {}
    M.UnlockDefaults(inst)
    if s.RefreshStats then s:RefreshStats() end
    return true
end
function M.EquipSkill(inst, slot, skill_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local s = state(inst)
    if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > M.SlotCount(inst) then return false, "SLOT" end
    if not M.Compatible(inst, skill_id) then return false, "ROLE" end
    if not contains(s.learned_skills, skill_id) then return false, "UNLEARNED" end
    for i, id in ipairs(s.skills or {}) do if i ~= slot and id == skill_id then return false, "DUPLICATE" end end
    if slot > #(s.skills or {}) + 1 then return false, "SLOT" end
    s.skills[slot] = skill_id
    if s.RefreshStats then s:RefreshStats() end
    if inst.PushEvent then inst:PushEvent("pal_skills_changed", { slot = slot, skill = skill_id }) end
    return true
end
function M.Learn(inst, skill_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if not M.Compatible(inst, skill_id) then return false, "ROLE" end
    local s = state(inst)
    s.learned_skills = s.learned_skills or {}
    if contains(s.learned_skills, skill_id) then return false, "KNOWN" end
    s.learned_skills[#s.learned_skills + 1] = skill_id
    if inst.PushEvent then inst:PushEvent("pal_skill_learned", { skill = skill_id }) end
    return true
end
function M.LearnFromBook(inst, book_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local b, gear = M.Books[book_id], require("palcraft/pal_gear")
    if not b then return false, "BOOK" end
    local skill, g = M.Skills[b.skill], growth(inst)
    local alternative = skill.level_alternative and (g.level or 1) >= skill.level_alternative
    local ok, reason = gear.Meets(gear.ProgressFor(inst), b.bosses_all, b.bosses_any)
    if not ok and not alternative then return false, reason end
    if b.source == "ancient" and not alternative and not gear.HasProgress(gear.ProgressFor(inst), "ancient_explored") then return false, "ANCIENT" end
    return M.Learn(inst, b.skill)
end
function M.GetWorkModifiers(inst, role, context)
    local result = { work = 1, move = 1, handling = 1, perish = 1, bonus_drop = 0, ingredient_save = 0 }
    for _, id in ipairs(state(inst).skills or {}) do
        local d = M.Skills[id]
        if d and d.category == "life" and (d.roles.all_life or d.roles[role]) then
            result.work = result.work * (d.work or 1)
            result.handling = result.handling * (d.handling or 1)
            result.perish = result.perish * (d.perish or 1)
            if d.urgent_move and context and context.urgent then result.move = result.move * d.urgent_move end
            result.bonus_drop = math.max(result.bonus_drop, d.bonus_drop or 0)
            result.ingredient_save = math.max(result.ingredient_save, d.ingredient_save or 0)
            for _, key in ipairs({ "aura_radius", "fewer_swings", "clear_stump", "replant", "high_yield", "merge_routes", "pickup_radius", "aroma",
                "chain_extinguish", "refrigerate", "grow_flowers", "bee_safe", "sample_sort", "charged_glass_priority" }) do
                if d[key] ~= nil then result[key] = d[key] end
            end
        end
    end
    return result
end
local function now() return GetTime and GetTime() or 0 end
local function finisher(skill)
    return skill and skill.category == "endgame" and skill.power ~= nil
end

-- Keep support slots in place, rotate only the offensive finishers. Otherwise
-- the first two ready skills can indefinitely starve the third.
function M.AutoOrder(s)
    if not s.last_finisher then return s.skills end
    local slots, order, last = {}, {}, nil
    for i,id in ipairs(s.skills) do
        order[i]=id
        if finisher(M.Skills[id]) then
            slots[#slots+1]=i
            if id==s.last_finisher then last=#slots end
        end
    end
    if not last then return s.skills end
    for i,slot in ipairs(slots) do order[slot]=s.skills[slots[(last+i-1)%#slots+1]] end
    return order
end

function M.CanUseSkill(inst, skill_id)
    local d, s = M.Skills[skill_id], state(inst)
    if not d or not contains(s.skills, skill_id) then return false, "UNEQUIPPED" end
    if not M.Compatible(inst, skill_id) then return false, "ROLE" end
    local stats = require("palcraft/pal_growth").GetStats(inst)
    if stats and (d.category == "life" and stats.mode ~= "work" or d.category ~= "life" and stats.mode ~= "combat") then return false, "MODE" end
    if inst.pal_species and inst.pal_species.temperature_forms and d.element == "fire" and not inst._pal_heated then return false, "HEAT" end
    if inst.components then
        local c = inst.components
        if c.health and c.health:IsDead() then return false, "DEAD" end
        if c.pal_sanity and not c.pal_sanity:CanAct() then return false, "HUNGRY" end
    end
    if (s.skill_cooldowns and s.skill_cooldowns[skill_id] or 0) > now() then return false, "COOLDOWN" end
    if finisher(d) then
        -- Use the existing persisted deadlines, including recently unequipped skills.
        for id,deadline in pairs(s.skill_cooldowns or {}) do
            local other=M.Skills[id]
            if finisher(other) and deadline - other.cooldown + 6 > now() then return false, "COOLDOWN" end
        end
    end
    return true
end
function M.TriggerSkill(inst, skill_id, target)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ok, reason = M.CanUseSkill(inst, skill_id)
    if not ok then return false, reason end
    local d, s = M.Skills[skill_id], state(inst)
    if d.category == "life" then
        local role = target and target.role or inst.pal_species.primary
        local modifiers = M.GetWorkModifiers(inst, role, target)
        if inst.PushEvent then inst:PushEvent("pal_work_skill", { skill = skill_id, context = target, modifiers = modifiers }) end
        return true, modifiers
    end
    local combat = require("palcraft/pal_combat")
    if d.health_below and (not inst.components.health or inst.components.health:GetPercent() >= d.health_below) then return false, "HEALTH" end
    if d.power and not combat.CanTarget(inst, target) then return false, "TARGET" end
    if d.friendly and not combat.HasInjuredAlly(inst, d.radius or 4) and d.heal and not d.cleanse then return false, "NO_INJURY" end
    if d.honey and not combat.ConsumeHoney(inst, d.honey) then return false, "HONEY" end
    s.skill_cooldowns = s.skill_cooldowns or {}
    s.skill_cooldowns[skill_id] = now() + d.cooldown
    if finisher(d) then s.last_finisher=skill_id end
    if d.friendly then combat.Support(inst, d) end
    if not d.friendly and d.reduction then combat.Buff(inst, skill_id, { reduction = d.reduction, shell = skill_id == "rock_shell", knockback_resist = d.knockback_resist }, d.duration) end
    if skill_id == "agile_escape" then combat.Escape(inst) end
    if d.shield_allies then combat.ProtectAllies(inst, d) end
    if d.projectile_dodge then combat.Buff(inst, skill_id, { projectile_dodge = true }, 1) end
    local dealt = 0
    if d.power then
        for _, enemy in ipairs(combat.SkillTargets(inst, target, d)) do
            for hit = 1, d.hits or 1 do
                local _, parts = combat.ComputeDamage(inst, enemy, inst.pal_species.damage / (d.hits or 1), skill_id)
                local hit_ok, actual = combat.DealDamage(inst, enemy, parts)
                if hit_ok then
                    dealt = dealt + actual
                    combat.SkillEffects(inst, enemy, d)
                    if inst.PushEvent then inst:PushEvent("pal_skill_hit", { skill = skill_id, target = enemy, hit = hit }) end
                end
            end
        end
    end
    if d.lifesteal and dealt > 0 then inst.components.health:DoDelta(dealt * d.lifesteal, true, "pal_lifesteal") end
    if d.taunt then combat.Taunt(inst, d.taunt, d.duration or 4) end
    if inst.PushEvent then inst:PushEvent("pal_skill_used", { skill = skill_id, target = target }) end
    return true, dealt
end
return M
