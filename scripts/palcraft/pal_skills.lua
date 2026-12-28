local tuning = require("palcraft/tuning")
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
    if d.no_book then return end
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
add("flower_sow", "播撒花种", "life", "work", { "flower" }, 0, "在指定范围内依次播种", { no_book = true, source = "growth" })
add("flower_maintain", "花圃维护", "life", "work", { "flower" }, 0, "按原品种补种花圃空位", { no_book = true, source = "growth" })
add("flower_design", "花艺造景", "life", "work", { "flower" }, 0, "按预览图案逐点栽种", { no_book = true, source = "growth" })
add("pollen_mist", "花粉迷雾", "life", "passive", { "flower" }, 20, "遇险撤离时提速并减伤 3 秒", { preset = "adventure" })
add("fragrant_company", "芬芳陪伴", "life", "passive", { "flower" }, 30, "陪主人赏花，恢复 1 点精神", { preset = "adventure" })
add("farm_care", "农田照料", "life", "work", { "flower", "tend", "plant", "water", "harvest" }, 0, "照料时兼顾附近 1 株作物", { no_book = true, source = "mentor" })
add("instinct_strike", "本能反击", "combat", "active", { "all_combat" }, 6, "以自身属性反击，造成 80% 伤害", { power = 0.8, no_book = true, source = "growth" })
add("echo_strike", "回声震慑", "combat", "active", { "control" }, 8, "回声造成 80% 暗伤并打断普通怪", { element = "dark", power = 0.8, interrupt = true, no_book = true, source = "growth" })
add("pack_pounce", "群猎扑击", "combat", "active", { "attack" }, 6, "扑击威胁主人的目标并标记", { element = "dark", power = 1, mark = 6 })
add("shadow_fang", "影牙破甲", "combat", "active", { "attack" }, 8, "高防或标记目标受 135% 破甲伤害", { element = "dark", power = 1, power_condition = "marked_or_armored", conditional_power = 1.35, armor_pierce = 0.25, source = "ancient", level_alternative = 12 })
add("flame_combo", "炽焰连袭", "combat", "active", { "attack" }, 7, "两次火焰咬击，烧网不烧家", { element = "fire", power = 1.4, hits = 2, hit_interval = .18,
    hit_beats = { { delay = 0, weight = .42, intensity = "light" }, { delay = .20, weight = .58, intensity = "heavy" } },
    melt = true, burn_web = true })
add("firestorm", "烈焰风暴", "combat", "active", { "attack" }, 14, "范围高热爆发并融冻", { element = "fire", power = 1.8, radius = 3, melt = true, burn_web = true, tier = 3, bosses_all = { "dragonfly" } })
add("cold_breath", "寒流吐息", "combat", "active", { "control" }, 8, "扇形减速 30%，潮湿普通怪冻结", { element = "ice", power = 1, cone = true, radius = 3, slow = 0.7, duration = 4, freeze_wet = true })
add("ice_shatter", "碎冰重击", "combat", "active", { "attack", "control" }, 9, "对减速冻结目标 150% 重击", { element = "ice", power = 1, power_condition = "slowed_or_frozen", conditional_power = 1.5, tier = 2, bosses_all = { "deerclops" } })
add("thunder_interrupt", "雷鸣打断", "combat", "active", { "control" }, 8, "打断普通怪，雨天连锁 3 敌", { element = "thunder", power = 1, interrupt = true, chain = 3 })
add("thunder_descent", "苍雷降临", "combat", "active", { "control" }, 14, "范围落雷麻痹减速", { element = "thunder", power = 1.5, interrupt = true, radius = 3, slow = 0.7, duration = 4, tier = 2, bosses_all = { "moose" } })
add("horn_intercept", "铁角截击", "combat", "active", { "guard" }, 8, "吸引 3 格仇恨，替低血队友分伤", { element = "rock", power = 1, taunt = 3, share_damage = 0.2, duration = 4 })
add("rock_shell", "岩盾缩壳", "combat", "active", { "guard" }, 12, "缩壳 4 秒减伤 60%，保护身后队友", { element = "rock", reduction = 0.6, duration = 4, shield_allies = true })
add("thorn_aura", "反震荆棘", "combat", "passive", { "guard" }, 0, "反弹受击伤害 20%，减速近敌", { reflect = 0.2, slow = 0.9, tier = 2, bosses_all = { "antlion" } })
add("combo_slam", "连击重压", "combat", "active", { "attack", "guard" }, 10, "震晕普通怪并破甲", { element = "rock", power = 1.5, interrupt = true, armor_pierce = 0.2, tier = 2, bosses_all = { "bearger" } })
add("web_ambush", "织网伏击", "combat", "active", { "control" }, 9, "洒网减速 4 秒", { element = "dark", power = 0.8, slow = 0.6, duration = 4 })
add("honey_aid", "蜂蜜急救", "combat", "active", { "support" }, 6, "急救低血友军并清减速，可用 1 蜂蜜强化", { honey = 1, heal = 0.45, radius = 4, cleanse_slow = true, friendly = true })
add("life_bloom", "生命绽放", "combat", "aura", { "support" }, 16, "持续回血 6 秒，可用 2 蜂蜜强化", { honey = 2, heal = 0.3, duration = 6, radius = 4, hot = true, friendly = true, tier = 3, bosses_all = { "beequeen" } })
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

function M.DefaultSkillFor(species_id, stage, branch)
    return require("palcraft/talents").DefaultSkillFor(species_id, stage, branch)
end
local function state(inst) return inst.components and inst.components.pal_genetics or inst end
local function growth(inst) local s = state(inst) return s.growth or s end
function M.SlotCount(inst)
    local g = growth(inst)
    if (g.level or 1) >= 12 and (g.stage == "evolved" or g.stage == "ascended") then return 3 end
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
local function definition(inst)
    return inst.pal_species or require("palcraft/species").Get(state(inst).species)
end
local function branch(inst)
    local s, g = state(inst), growth(inst)
    if g.stage == "ascended" and s.career and s.career.ascended_from then return s.career.ascended_from end
    return g.form or ((g.stage == "evolved" or g.stage == "ascended") and "evolved" or "base")
end
local function combatRole(def)
    return def.combat_role == "auxiliary" and "attack" or def.combat_role
end
function M.Compatible(inst, skill_id)
    local skill, def = M.Skills[skill_id], definition(inst)
    if not skill or not def or (skill.category ~= "life" and not def.can_fight) then return false end
    if skill_id == "flower_maintain" and (growth(inst).level or 1) < 5 then return false end
    if skill.category == "endgame" then
        return skill.roles.all_combat == true or skill.roles[combatRole(def)] == true
    end
    return require("palcraft/talents").Compatible(def.id, skill_id, branch(inst)) == true
end
-- Only validation may recognize obsolete v4 combinations. Neither books,
-- inheritance nor mentors are allowed to grant these legacy permissions.
function M.CanRemember(inst, skill_id)
    if M.Compatible(inst, skill_id) then return true end
    local skill, def = M.Skills[skill_id], definition(inst)
    if not skill or not def then return false end
    local talents = require("palcraft/talents")
    for _, form in ipairs(def.forms) do
        if talents.Compatible(def.id, skill_id, form.id) then return true end
    end
    if skill.no_book or skill_id == "pollen_mist" or skill_id == "fragrant_company" then return false end
    if skill.category ~= "life" then
        return skill.roles.all_combat == true or skill.roles[combatRole(def)] == true
            or (def.noncombatant == true and skill.roles.attack == true)
    end
    if skill.roles.all_life and def.cargo > 0 then return true end
    for role in pairs(def.work_roles) do if skill.roles[role] then return true end end
    return false
end
function M.LockReason(inst, skill_id)
    if M.Compatible(inst, skill_id) then return nil end
    local skill, def = M.Skills[skill_id], definition(inst)
    if skill and def and skill.category ~= "life" and not def.can_fight then return "普通蝴蝶不能参战" end
    if skill_id == "flower_maintain" and def and def.id == "butterfly" then return "Lv.5 蜕变后可用" end
    if def then
        for _, form in ipairs(def.forms) do
            if require("palcraft/talents").Compatible(def.id, skill_id, form.id) then return "需要进化为" .. form.name end
        end
    end
    return "当前物种或工种不适用"
end
local function contains(list, id)
    for _, v in ipairs(list or {}) do if v == id then return true end end
    return false
end
function M.IsEquipped(inst, id)
    return contains(state(inst).skills, id) and M.Compatible(inst, id)
end
function M.Knows(inst, id)
    return contains(state(inst).learned_skills, id)
end
function M.IsDefending(inst)
    -- Fire response and evacuation keep the work preset but still lock edits.
    return inst._pal_defense ~= nil or state(inst)._defense ~= nil
end
function M.CanDemonstrate(teacher, pupil)
    local a, b = teacher.components.pal_worker, pupil.components.pal_worker
    if not a or not b or M.IsDefending(teacher) or M.IsDefending(pupil) then return false end
    local role = a.plan and a.plan.role
    if not role or role == "auto" then
        role = a.productive_role
        if not role or a:Level(role) <= 0 then role = require("palcraft/pal_growth").GetStats(teacher).role end
    end
    return role ~= nil and a:Level(role) > 0 and b:Level(role) > 0
end
local function defaultMode(inst)
    local s, def = state(inst), definition(inst)
    if not def or not def.can_fight then return "work" end
    if s.career and s.career.mode then return s.career.mode end
    local form = require("palcraft/species").Form(def.id, growth(inst).form)
    return (form and form.role or def.primary) == "guard" and "combat" or "work"
end
function M.ActivePreset(inst)
    local career = state(inst).career
    return career and career.preset or (defaultMode(inst) == "combat" and "adventure" or "camp")
end
local function opposite(preset)
    return preset == "camp" and "adventure" or "camp"
end
-- Preserve every legal slot, then prefer the right category for vacancies.
-- A preset can always reuse skills learned for the other one.
local function preferred(id, preset)
    local skill = M.Skills[id]
    return (skill.preset or (skill.category == "life" and "camp" or "adventure")) == preset
end
local function fill(inst, list, preset, unlocked)
    local selected, used, n = {}, {}, M.SlotCount(inst)
    for index, id in ipairs(list or {}) do
        if index <= n and M.Compatible(inst, id) then selected[index], used[id] = id, true end
    end
    if unlocked and not selected[n] and not used[unlocked] and preferred(unlocked, preset) then
        selected[n], used[unlocked] = unlocked, true
    end
    local nextslot = 1
    for pass = 1, 2 do
        for _, id in ipairs(state(inst).learned_skills or {}) do
            while selected[nextslot] do nextslot = nextslot + 1 end
            if nextslot > n then return selected end
            if (pass == 2 or preferred(id, preset)) and not used[id] and M.Compatible(inst, id) then
                selected[nextslot], used[id] = id, true
            end
        end
    end
    local compact = {}
    for i = 1, n do if selected[i] then compact[#compact + 1] = selected[i] end end
    return compact
end
function M.NormalizePresets(inst, unlocked)
    local s, preset = state(inst), M.ActivePreset(inst)
    s.career.preset = preset
    s.skills = fill(inst, s.skills, preset, unlocked)
    if s.career.reserve_skills then
        s.career.reserve_skills = fill(inst, s.career.reserve_skills, opposite(preset), unlocked)
    end
end
function M.UnlockDefaults(inst)
    local s, g = state(inst), growth(inst)
    s.career, s.learned_skills = s.career or {}, s.learned_skills or {}
    local skill = M.DefaultSkillFor(definition(inst).id, g.stage, branch(inst))
    if not M.Compatible(inst, skill) then skill = nil end
    local learned = skill and not contains(s.learned_skills, skill) and skill or nil
    if learned then s.learned_skills[#s.learned_skills + 1] = learned end
    M.NormalizePresets(inst, skill)
    if s.species == "butterfly" then require("palcraft/flowers").Normalize(s, s.career) end
    return learned
end
-- v4 "skills" remains authoritative. Only the inactive array needs a new
-- field, lazily seeded from the shared learned pool on its first use.
local function switch(inst, preset, mode)
    local s = state(inst)
    s.career = s.career or {}
    local current = M.ActivePreset(inst)
    if current ~= preset then
        s.skills, s.career.reserve_skills = fill(inst, s.career.reserve_skills, preset), s.skills
    end
    s.career.preset = preset
    if mode then s.career.mode = mode end
    if s.RefreshStats then s:RefreshStats() end
    if inst.PushEvent then inst:PushEvent("pal_skills_changed", { preset = preset }) end
    return true
end
function M.SetPreset(inst, preset)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if preset ~= "camp" and preset ~= "adventure" then return false, "PRESET" end
    if M.IsDefending(inst) or state(inst)._studying then return false, "BUSY" end
    if M.ActivePreset(inst) == preset then return true end
    return switch(inst, preset)
end
function M.PackFits(bag, limit)
    if bag and bag.GetNumSlots and bag.GetItemInSlot then
        for slot = limit + 1, bag:GetNumSlots() do
            if bag:GetItemInSlot(slot) then return false end
        end
    end
    return true
end
function M.CanSetMode(inst, mode, target_stage_index)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if mode ~= "work" and mode ~= "combat" then return false, "MODE" end
    local def = definition(inst)
    if not def or mode == "work" and def.cargo == 0 or mode == "combat" and not def.can_fight then return false, "ROLE" end
    if M.IsDefending(inst) or state(inst)._studying then return false, "BUSY" end
    local pack = mode == "combat" and (def.combat_pack or def.pack) or (def.work_pack or def.pack)
    local limit = pack[target_stage_index or M.SlotCount(inst)]
    if inst.components and not M.PackFits(inst.components.container, limit) then return false, "PACK_FULL" end
    return true
end
function M.SetMode(inst, mode)
    local ok, reason = M.CanSetMode(inst, mode)
    if not ok then return false, reason end
    return switch(inst, mode == "combat" and "adventure" or "camp", mode)
end
function M.BeginDefense(inst)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local s, def = state(inst), definition(inst)
    if not def or not def.can_fight then return false, "ROLE" end
    if s._studying then return false, "BUSY" end
    if s._defense then return true end
    s._defense = { mode = s.career and s.career.mode, pack_mode = defaultMode(inst), preset = M.ActivePreset(inst) }
    return switch(inst, "adventure", "combat")
end
function M.EndDefense(inst)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local s = state(inst)
    if not s._defense then return false, "MODE" end
    local previous = s._defense
    s._defense, s.career.mode = nil, previous.mode
    return switch(inst, previous.preset)
end
function M.SavePreset(inst, career)
    local s = state(inst)
    if not s._defense then return s.skills end
    career.mode, career.preset = s._defense.mode, s._defense.preset
    if career.preset == M.ActivePreset(inst) then return s.skills end
    local original = career.reserve_skills
    career.reserve_skills = s.skills
    return original
end
function M.CanPlaceSkill(inst, slot, skill_id)
    if M.IsDefending(inst) or state(inst)._studying then return false, "BUSY" end
    local s = state(inst)
    if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > M.SlotCount(inst) then return false, "SLOT" end
    if not M.Compatible(inst, skill_id) then return false, "ROLE" end
    for i, id in ipairs(s.skills or {}) do if i ~= slot and id == skill_id then return false, "DUPLICATE" end end
    if slot > #(s.skills or {}) + 1 then return false, "SLOT" end
    return true
end
function M.EquipSkill(inst, slot, skill_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ok, why = M.CanPlaceSkill(inst, slot, skill_id)
    if not ok then return false, why end
    if not M.Knows(inst, skill_id) then return false, "UNLEARNED" end
    local s = state(inst)
    s.skills[slot] = skill_id
    if s.RefreshStats then s:RefreshStats() end
    if inst.PushEvent then inst:PushEvent("pal_skills_changed", { slot = slot, skill = skill_id }) end
    return true
end
-- Acquired moves use the recipient's progress, never a parent or mentor's.
-- Native growth and existing v4 history are not acquisitions.
function M.CanLearn(inst, skill_id)
    if not M.Compatible(inst, skill_id) then return false, "ROLE" end
    if M.Knows(inst, skill_id) then return false, "KNOWN" end
    local d = M.Skills[skill_id]
    if d.level_alternative and (growth(inst).level or 1) >= d.level_alternative then return true end
    if d.bosses_all or d.bosses_any or d.source == "ancient" then
        local gear = require("palcraft/pal_gear")
        local progress = gear.ProgressFor(inst)
        local ok, why = gear.Meets(progress, d.bosses_all, d.bosses_any)
        if not ok then return false, why end
        if d.source == "ancient" and not gear.HasProgress(progress, "ancient_explored") then return false, "ANCIENT" end
    end
    return true
end
function M.Learn(inst, skill_id, slot, commit)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if state(inst)._studying then return false, "BUSY" end
    local ok, why = M.CanLearn(inst, skill_id)
    if not ok then return false, why end
    if slot ~= nil then
        ok, why = M.CanPlaceSkill(inst, slot, skill_id)
        if not ok then return false, why end
    end
    local s = state(inst)
    s.learned_skills = s.learned_skills or {}
    local learned, equipped = s.learned_skills, s.skills
    local index, previous = #learned + 1, slot and equipped[slot]
    -- Reentrant inventory/stat callbacks must not seed another preset from
    -- an uncommitted move.
    s._studying = true
    learned[index] = skill_id
    if slot then equipped[slot] = skill_id end
    -- Stage the replacement before consuming a physical book. Observers run
    -- after commit, so a failed listener cannot refund an already learned move.
    local refreshed = not slot or not s.RefreshStats or pcall(s.RefreshStats, s)
    local committed, accepted = true, true
    if refreshed and commit then committed, accepted = pcall(commit) end
    if not refreshed or not committed or not accepted then
        if learned[index] == skill_id then table.remove(learned, index) end
        if slot and equipped[slot] == skill_id then equipped[slot] = previous end
        if slot and s.RefreshStats then pcall(s.RefreshStats, s) end
        s._studying = nil
        return false, "ITEM"
    end
    s._studying = nil
    if inst.PushEvent then
        if slot then pcall(inst.PushEvent, inst, "pal_skills_changed", { slot = slot, skill = skill_id }) end
        pcall(inst.PushEvent, inst, "pal_skill_learned", { skill = skill_id })
    end
    return true
end
function M.ItemBook(item)
    if not item then return end
    if M.Books[item.prefab] then return M.Books[item.prefab] end
    local data = item._pal_skill_book
    if type(data) ~= "table" or type(data.skill_id) ~= "string" then return end
    local book = M.Books["pc_skillbook_" .. data.skill_id]
    if book and data.tier == book.tier then return book end
end
function M.CanRead(inst, item)
    local book = M.ItemBook(item)
    if not book then return false, "BOOK" end
    local stamp = item._pal_skill_book
    if stamp and book.tier > 1 and not require("palcraft/pal_world_loop").HasDefeated(
        inst.components.pal_companion.owner, stamp.source) then return false, stamp.source or "BOSS_PROGRESS_REQUIRED" end
    return M.CanLearnFromBook(inst, book.id)
end
function M.CanLearnFromBook(inst, book_id)
    local b = M.Books[book_id]
    if not b then return false, "BOOK" end
    return M.CanLearn(inst, b.skill)
end
function M.LearnFromBook(inst, book_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local book = M.Books[book_id]
    if not book then return false, "BOOK" end
    return M.Learn(inst, book.skill)
end
function M.GetWorkModifiers(inst, role, context)
    local result = { work = 1, move = 1, handling = 1, perish = 1, bonus_drop = 0, ingredient_save = 0 }
    for _, id in ipairs(state(inst).skills or {}) do
        local d = M.Skills[id]
        if d and d.category == "life" and (d.trigger == "passive" or d.roles.all_life or d.roles[role]) and M.Compatible(inst, id) then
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
local TIME_EPSILON = 1e-7
local function direct(skill)
    return skill and skill.power ~= nil
end

-- The same persisted deadlines cover automatic casts, owner synergies and
-- recent moves no longer equipped. There is no separately resettable timer.
function M.RecentAttack(inst, seconds)
    local since = now() - seconds
    for id, deadline in pairs(state(inst).skill_cooldowns or {}) do
        local move = M.Skills[id]
        if direct(move) and deadline - move.cooldown > since + TIME_EPSILON then return true end
    end
    return false
end

-- Keep support slots in place. Cycle through damaging moves so that a
-- six-second opener cannot indefinitely starve the other two slots.
function M.AutoOrder(s)
    if not s.last_finisher then return s.skills end
    local slots, order, last = {}, {}, nil
    for i,id in ipairs(s.skills) do
        order[i]=id
        if direct(M.Skills[id]) then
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
    if d.category ~= "life" and require("palcraft/rules").Disengaged(inst) then return false, "MODE" end
    local stats = require("palcraft/pal_growth").GetStats(inst)
    if stats and (d.category == "life" and stats.mode ~= "work" or d.category ~= "life" and stats.mode ~= "combat") then return false, "MODE" end
    if inst.pal_species and inst.pal_species.temperature_forms and d.element == "fire" and not inst._pal_heated then return false, "HEAT" end
    if inst.components then
        local c = inst.components
        if c.health and c.health:IsDead() then return false, "DEAD" end
        if c.pal_sanity and not c.pal_sanity:CanAct() then return false, "HUNGRY" end
    end
    if (s.skill_cooldowns and s.skill_cooldowns[skill_id] or 0) > now() + TIME_EPSILON then return false, "COOLDOWN" end
    if direct(d) and M.RecentAttack(inst, tuning.DIRECT_SKILL_INTERVAL) then
        return false, "COOLDOWN"
    end
    return true
end
function M.CommitCooldown(inst, skill_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local s, d = state(inst), M.Skills[skill_id]
    if not d or not M.IsEquipped(inst, skill_id) then return false, "UNEQUIPPED" end
    s.skill_cooldowns = s.skill_cooldowns or {}
    s.skill_cooldowns[skill_id] = now() + d.cooldown
    if direct(d) then s.last_finisher = skill_id end
    return true
end
-- Gameplay asks the state graph to cast. TriggerSkill remains the atomic
-- settlement path used at contact, and for skills with no wind-up.
function M.RequestSkill(inst, skill_id, target, options)
    return require("palcraft/skill_cast").Request(inst, skill_id, target, options)
end
function M.TriggerSkill(inst, skill_id, target, manual)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ok, reason = M.CanUseSkill(inst, skill_id)
    if not ok then return false, reason end
    local d = M.Skills[skill_id]
    if d.category == "life" then
        local role = target and target.role or inst.pal_species.primary
        local modifiers = M.GetWorkModifiers(inst, role, target)
        if inst.PushEvent then inst:PushEvent("pal_work_skill", { skill = skill_id, context = target, modifiers = modifiers }) end
        return true, modifiers
    end
    local combat = require("palcraft/pal_combat")
    if d.health_below and (not inst.components.health or inst.components.health:GetPercent() >= d.health_below) then return false, "HEALTH" end
    if d.power and not combat.CanTarget(inst, target) then return false, "TARGET" end
    local casting = require("palcraft/skill_cast")
    local projectile = d.power and casting.IsProjectile(skill_id) or false
    if projectile and not inst.DoTaskInTime then return false, "NO_CLOCK" end
    local allies = d.friendly and combat.SupportTargets(inst, d)
    if d.friendly and not allies then return false, "NO_INJURY" end
    local committed, why = M.CommitCooldown(inst, skill_id)
    if not committed then return false, why end
    local continuation = casting.Continuation(inst)
    local cast = require("palcraft/battle_supply").CastContext(inst, d)
    local recipients = d.friendly and combat.Support(inst, d, allies)
    if not d.friendly and d.reduction then combat.Buff(inst, skill_id, { reduction = d.reduction * combat.EffectScale(inst), shell = skill_id == "rock_shell", knockback_resist = d.knockback_resist }, d.duration) end
    if skill_id == "agile_escape" then combat.Escape(inst) end
    if d.shield_allies then combat.ProtectAllies(inst, d) end
    if d.projectile_dodge then combat.Buff(inst, skill_id, { projectile_dodge = true }, 1) end
    local dealt, primary_damage = 0, 0
    -- nil = no primary hit is due at release (support or flight).
    local primary_hit
    local timeline = require("palcraft/motion_timeline")
    local beats, origin = casting.HitBeats(d), timeline.HitOrigin(inst)
    local settled = {}
    local function hitEnemy(enemy, hit, deferred, source)
        if (deferred or hit > 1) and not casting.CanContinue(inst, skill_id, enemy, continuation) then return false end
        if not combat.CanTarget(inst, enemy) then return false end
        local hits = settled[enemy] or {}
        settled[enemy] = hits
        if hits[hit] then return false end
        hits[hit] = true
        local beat = beats[hit]
        local _, parts = combat.ComputeDamage(inst, enemy, inst.pal_species.damage, skill_id, nil, beat.weight)
        local hit_ok, actual = combat.DealDamage(inst, enemy, parts)
        if not hit_ok then return false end
        if enemy == target then
            primary_damage = primary_damage + actual
            if not deferred and hit == 1 then primary_hit = true end
        end
        dealt = dealt + actual
        local interrupted = combat.SkillEffects(inst, enemy, d) == true
        if d.lifesteal and actual > 0 and inst:IsValid() and not inst.components.health:IsDead() then
            inst.components.health:DoDelta(actual * d.lifesteal, true, "pal_lifesteal")
        end
        if inst.PushEvent then inst:PushEvent("pal_skill_hit", { skill = skill_id, target = enemy, hit = hit,
            primary = enemy == target and hit == 1 and not deferred, projectile = deferred, source = source,
            actual = actual, intensity = beat.intensity, interrupted = interrupted }) end
        return true
    end
    local function enhance()
        require("palcraft/battle_supply").Enhance(inst, d, target, primary_damage, manual, recipients, cast)
    end
    if d.power then
        if projectile then
            casting.DispatchProjectile(inst, target, skill_id, function()
                local landed = hitEnemy(target, 1, true, inst)
                if landed then enhance() end
            end)
        else
            primary_hit = false
            local targets = combat.SkillTargets(inst, target, d)
            local function beat(hit)
                local previous = inst
                for _, enemy in ipairs(targets) do
                    if hitEnemy(enemy, hit, false, previous) then previous = enemy end
                end
            end
            -- Arm before contact: retaliation during the first hit must also
            -- cancel every pending follow-up in the original action.
            for hit = 2, #beats do
                local index = hit
                timeline.QueueHit(inst, beats[hit].delay, function() beat(index) end, origin)
            end
            beat(1)
        end
    end
    if d.taunt then combat.Taunt(inst, d.taunt, d.duration or 4, d.share_damage) end
    if not projectile then enhance() end
    if inst.PushEvent then inst:PushEvent("pal_skill_used", { skill = skill_id, target = target }) end
    return true, dealt, projectile, primary_hit
end
return M
