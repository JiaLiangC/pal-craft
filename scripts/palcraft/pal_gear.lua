local M = { Gear = {}, Ordered = {} }
local function add(id, name, tier, tech, cost, effect, modifiers, gate)
    M.Ordered[#M.Ordered + 1] = id
    local d = gate or {}
    d.id, d.name, d.tier, d.tech, d.cost, d.effect = id, name, tier, tech, cost, effect
    d.slot, d.modifiers = "gear", modifiers
    d.mount = { slot = "slot_gear", symbol = "swap_body", build = id, override_symbol = "gear" }
    M.Gear[id] = d
end
add("pc_work_gear", "工匠齿轮", 1, "SCIENCE_ONE", { { "boards", 2 }, { "gears", 1 }, { "flint", 2 } },
    "生活作业速度 +20%", { work = 1.2 })
add("pc_large_pack", "大号驮包", 1, "SCIENCE_ONE", { { "rope", 3 }, { "beefalowool", 3 }, { "pigskin", 1 } },
    "工作货舱 +30%，满载不减速", { cargo = 1.3, full_load_speed = true })
add("pc_warm_bell", "暖心铃铛", 1, "SCIENCE_ONE", { { "goldnugget", 2 }, { "rope", 1 }, { "fireflies", 1 } },
    "干活心情消耗 -25%，夜间微光", { mood_drain = 0.75, light = true })
add("pc_shield_collar", "坚盾项圈", 1, "SCIENCE_TWO", { { "armorwood", 1 }, { "marble", 2 }, { "rope", 2 } },
    "受到伤害 -15%，抗击退", { reduction = 0.15, knockback_resist = true })
add("pc_fang_badge", "尖牙徽章", 1, "SCIENCE_TWO", { { "houndstooth", 4 }, { "goldnugget", 2 }, { "nightmarefuel", 1 } },
    "攻击力 +15%", { damage = 1.15 })
add("pc_lucky_clover", "幸运四叶草", 1, "SCIENCE_TWO", { { "petals", 6 }, { "seeds", 4 }, { "goldnugget", 2 } },
    "采集伐木采矿 12% 几率多 1 份基础材料", { bonus_drop = 0.12 })
add("pc_dragon_collar", "龙鳞护甲项圈", 3, "SCIENCE_TWO", { { "dragon_scales", 1 }, { "pigskin", 2 }, { "redgem", 1 } },
    "物理减伤 20%，免疫火焰灼烧", { reduction = 0.2, fire_immune = true }, { bosses_all = { "dragonfly" } })
add("pc_queen_crown", "蜂王蜜冠", 3, "SCIENCE_TWO", { { "royal_jelly", 1 }, { "goldnugget", 2 }, { "honey", 4 } },
    "治疗照料 +25%，30% 几率省 1 蜂蜜", { healing = 1.25, care = 1.25, honey_save = 0.3 }, { bosses_all = { "beequeen" } })
add("pc_precision_gear", "发条精工齿轮", 3, "SCIENCE_TWO", { { "wagpunk_bits", 4 }, { "gears", 2 }, { "transistor", 1 } },
    "生活作业速度 +30%，工具消耗减半", { work = 1.3, tool_wear = 0.5 }, { bosses_all = { "daywalker2" } })
add("pc_dreadstone_collar", "绝望石护领", 4, "SHADOWFORGING_TWO", { { "dreadstone", 3 }, { "horrorfuel", 2 } },
    "物减 20%，位面防御 +10，缓慢自愈，暗影阵营", { reduction = 0.2, planar_defense = 10, regeneration = 1, faction = "shadow" },
    { bosses_all = { "daywalker" } })
add("pc_void_fang", "虚空獠牙徽章", 4, "SHADOWFORGING_TWO", { { "horrorfuel", 3 }, { "voidcloth", 2 } },
    "普攻 +12 位面暗影伤，克月亮 +20%，暗影阵营", { planar_damage = 12, faction = "shadow", faction_bonus = 0.2 },
    { bosses_all = { "stalker_atrium", "shadowthrall_hands", "shadowthrall_wings", "shadowthrall_horns" } })
add("pc_lunar_blade", "亮茄魔刃徽章", 4, "LUNARFORGING_TWO", { { "purebrilliance", 3 }, { "lunarplant_husk", 2 } },
    "普攻 +12 位面月伤，亮茄弹射，克暗影 +20%，月亮阵营", { planar_damage = 12, faction = "lunar", faction_bonus = 0.2, ricochet = true },
    { bosses_all = { "alterguardian_phase3", "lunarthrall_plant" } })
add("pc_lunar_collar", "辉煌护甲项圈", 4, "LUNARFORGING_TWO", { { "purebrilliance", 2 }, { "lunarplant_husk", 3 } },
    "物减 20%，位面防御 +12，免酸雨与疯癫，月亮阵营", { reduction = 0.2, planar_defense = 12, acid_immune = true, insanity_immune = true, faction = "lunar" },
    { bosses_all = { "alterguardian_phase3", "lunarthrall_plant" } })
add("pc_lunar_saddle", "辉煌保鲜鞍囊", 4, "LUNARFORGING_TWO", { { "moonglass_charged", 4 }, { "lunarplant_husk", 2 }, { "beefalowool", 4 } },
    "货舱 +40%，食材腐败与注能月亮碎片融化 -80%", { cargo = 1.4, perish = 0.2, melt = 0.2, faction = "lunar" },
    { bosses_any = { "lunar_rift", "mutateddeerclops", "mutatedbearger", "mutatedwarg" }, bosses_all = { "moon_hail" } })

-- Progress is an authority-owned map, or { bosses = map }; entries are true or kill counts.
function M.HasProgress(progress, id)
    local map = type(progress) == "table" and (progress.bosses or progress) or {}
    local value = map[id]
    return value == true or (type(value) == "number" and value > 0)
end
function M.Meets(progress, all, any)
    for _, id in ipairs(all or {}) do if not M.HasProgress(progress, id) then return false, id end end
    if any and #any > 0 then
        for _, id in ipairs(any) do if M.HasProgress(progress, id) then return true end end
        return false, table.concat(any, "/")
    end
    return true
end
function M.ProgressFor(inst)
    if inst.pal_boss_progress then return inst.pal_boss_progress end
    local companion = inst.components and inst.components.pal_companion
    local owner = companion and companion:GetOwnerPlayer() or inst
    if owner and owner.pal_boss_progress then return owner.pal_boss_progress end
    local society = TheWorld and TheWorld.components and TheWorld.components.pal_society
    if society and society.GetBossProgress then return society:GetBossProgress(owner and owner.userid or inst.owner) end
    return {}
end
function M.IsUnlocked(gear_id, boss_progress)
    local d = M.Gear[gear_id]
    if not d then return false, "GEAR" end
    return M.Meets(boss_progress, d.bosses_all, d.bosses_any)
end
local function state(inst) return inst.components and inst.components.pal_genetics or inst end
local function refresh(inst)
    local g = inst.components and inst.components.pal_genetics
    if g and g.RefreshStats then g:RefreshStats() end
    if inst.PushEvent then inst:PushEvent("pal_gear_changed", { gear = state(inst).gear }) end
end
function M.Equip(inst, gear_id, boss_progress)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ok, reason = M.IsUnlocked(gear_id, boss_progress or M.ProgressFor(inst))
    if not ok then return false, reason end
    local s = state(inst)
    local previous = s.gear
    s.gear = gear_id
    refresh(inst)
    return true, previous
end
function M.Unequip(inst)
    if TheWorld and TheWorld.ismastersim == false then return nil, "SERVER_ONLY" end
    local s = state(inst)
    local previous = s.gear
    s.gear = nil
    refresh(inst)
    return previous
end
function M.GetModifiers(inst)
    local d = M.Gear[state(inst).gear]
    local result = { work = 1, damage = 1, cargo = 1, mood_drain = 1, tool_wear = 1, hunger = 1,
        perish = 1, melt = 1, healing = 1, care = 1, planar_damage = 0, planar_defense = 0, reduction = 0, honey_save = 0 }
    for k, v in pairs(d and d.modifiers or {}) do result[k] = v end
    return result
end
return M
