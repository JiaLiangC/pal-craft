-- Record v4, 27 species, 20 traits, 46 skills, 14 single-slot items.
-- Phase 2 callers use record.FromInst/ApplyTo and the five pal_* module APIs.
-- Crafting/network/factory wiring stays with its owners; no legacy save migration.
-- Boss gates read pal_boss_progress (boolean/count map, optionally under bosses).
-- Work executors consume GetStats and pal_skills.GetWorkModifiers/TriggerSkill.
-- Factory wiring consumes species.native_stategraph/assets and ApplyPalAppearance.
-- Recipe installers must honor tech/boss gates and use only empty unbound spheres.
local M = {}
local species = require("palcraft/species")
local aptitude = require("palcraft/aptitude")
local tuning = require("palcraft/tuning")
local traits = require("palcraft/pal_traits")
local gear = require("palcraft/pal_gear")
local skills = require("palcraft/pal_skills")
M.XpThresholds = { 0, 25, 60, 105, 160, 220, 285, 355, 435, 525, 625, 735, 845, 955, 1065, 1175, 1285, 1390, 1495, 1600 }
M.XpBudgets = { time = 45, contribution = 45, milestone = 30 }
local scales = { cub = 0.72, stage1 = 1, morphed = 1.05, evolved = 1.12, ascended = 1.15 }
local function finite(n) return type(n) == "number" and n == n and math.abs(n) < math.huge end
function M.LevelForXp(xp)
    if not finite(xp) then return 1 end
    for level = 20, 1, -1 do if xp >= M.XpThresholds[level] then return level end end
    return 1
end
function M.State(inst)
    local g = inst.components and inst.components.pal_genetics
    return g and g.growth or inst
end
local function genetics(inst) return inst.components and inst.components.pal_genetics or inst end
local function definition(inst)
    return inst.pal_species or species.Get(inst.species or genetics(inst).species)
end
local function refresh(inst)
    local g = genetics(inst)
    if g.RefreshStats then g:RefreshStats() end
end
local function emit(inst, event, data) if inst.PushEvent then inst:PushEvent(event, data) end end
function M.AddXp(inst, amount, source)
    if TheWorld and TheWorld.ismastersim == false then return 0, "SERVER_ONLY" end
    if not finite(amount) or amount < 0 then return 0, "AMOUNT" end
    local request = type(source) == "table" and source or { type = source or "contribution" }
    local category = ({ work = "time", combat = "time", output = "contribution", healing = "contribution", handoff = "contribution", goal = "milestone" })[request.type] or request.type
    local budget = M.XpBudgets[category]
    if not budget then return 0, "SOURCE" end
    local g, s = M.State(inst), genetics(inst)
    local day = TheWorld and TheWorld.state.cycles or g.xp_day or 0
    s.career = s.career or {}
    if g.xp_day ~= day then g.xp_day, g.xp_today, s.career.xp_budget = day, 0, nil end
    local used = s.career.xp_budget
    if not used or used.day ~= day then
        local spent = g.xp_today or 0
        used = { day = day, time = math.min(45, spent), contribution = math.min(45, math.max(0, spent - 45)), milestone = math.max(0, spent - 90) }
        s.career.xp_budget = used
    end
    if category == "time" and request.completed then amount = math.max(amount, budget - (used[category] or 0)) end
    local gain = math.max(0, math.min(amount, budget - (used[category] or 0), 120 - (g.xp_today or 0), 1600 - (g.xp or 0)))
    used[category], g.xp_today = (used[category] or 0) + gain, (g.xp_today or 0) + gain
    local previous = g.level or 1
    g.xp, g.level = (g.xp or 0) + gain, M.LevelForXp((g.xp or 0) + gain)
    if g.level >= 5 and (g.stage == "cub" or g.stage == "stage1") then
        g.stage = "morphed"
        skills.UnlockDefaults(inst)
    end
    if g.level >= 12 and g.stage == "morphed" and #definition(inst).forms == 1 then M.Evolve(inst, nil, { natural_only = true }) end
    if g.level > previous then emit(inst, "pal_level_up", { previous = previous, level = g.level, mentor = g.level == 20 }) end
    refresh(inst)
    return gain, g.level
end
local function owner(inst)
    local c = inst.components and inst.components.pal_companion
    return c and c:GetOwnerPlayer()
end
function M.Context(inst, catalyst)
    local ctx = {}
    for k, v in pairs(require("palcraft/ecology").Context(inst)) do ctx[k] = v end
    local supplied = catalyst or inst.pal_evolution_context
    if type(supplied) == "string" then ctx.materials = { [supplied] = 1 }
    elseif type(supplied) == "table" and supplied.prefab then
        ctx.item = supplied
        ctx.materials = { [supplied.prefab] = supplied.components and supplied.components.stackable and supplied.components.stackable:StackSize() or 1 }
    elseif type(supplied) == "table" then for k, v in pairs(supplied) do ctx[k] = v end end
    ctx.progress = ctx.progress or ctx.boss_progress or gear.ProgressFor(inst)
    local player = owner(inst)
    ctx.inventory = ctx.inventory or (player and player.components.inventory)
    return ctx
end
local function has(ctx, id, count)
    if ctx.materials and (ctx.materials[id] or 0) >= count then return true end
    if ctx.inventory and ctx.inventory.Has then return ctx.inventory:Has(id, count) end
    return false
end
function M.PayMaterials(inst, ctx, cost)
    for id, count in pairs(cost) do if not has(ctx, id, count) then return false, "MATERIALS" end end
    if ctx.consume then return ctx.consume(cost) == true end
    -- Item interactions pay from their owning inventory, including multi-item branches.
    if ctx.inventory then
        for id, count in pairs(cost) do
            if not ctx.inventory:Has(id, count) then return false, "MATERIALS" end
        end
        for id, count in pairs(cost) do ctx.inventory:ConsumeByName(id, count) end
        return true
    end
    if ctx.item then
        local total = 0
        for id, count in pairs(cost) do if id ~= ctx.item.prefab then return false, "MATERIALS" end total = total + count end
        if total > 0 then
            local stack = ctx.item.components and ctx.item.components.stackable
            if stack and stack:StackSize() > total then stack:Get(total):Remove() else ctx.item:Remove() end
        end
        return true
    end
    -- Offline callers own this material ledger and commit it with the record.
    for id, count in pairs(cost) do ctx.materials[id] = ctx.materials[id] - count end
    return true
end
local function bond(inst)
    local c = inst.components and inst.components.pal_bond
    return c and c.value or inst.bond or genetics(inst).bond or 25
end
local function checkForm(inst, f, ctx)
    if ctx.natural_only and (f.materials or f.catalyst_any or f.faction) then return false, "CATALYST" end
    if f.bond and bond(inst) < f.bond then return false, "BOND" end
    if f.fullmoon and not ctx.fullmoon then return false, "FULLMOON" end
    if f.thunderstorm and not ctx.thunderstorm then return false, "THUNDERSTORM" end
    if f.faction and not gear.HasProgress(ctx.progress, f.faction == "shadow" and "stalker_atrium" or "alterguardian_phase3") then return false, "BOSS" end
    local cost = {}
    for id, count in pairs(f.materials or {}) do
        if not has(ctx, id, count) then return false, "MATERIALS" end
        cost[id] = count
    end
    local chosen
    for _, id in ipairs(f.catalyst_any or {}) do if has(ctx, id, 1) then chosen = id break end end
    local career = genetics(inst).career or inst.career or {}
    local rescue = ctx.rescue == true or (career.rescues or 0) > 0
    if f.condition_any then
        if not chosen and not (f.rescue and rescue) then return false, "RESCUE_OR_CATALYST" end
    elseif f.catalyst_any and not chosen then return false, "MATERIALS" end
    if chosen then cost[chosen] = 1 end
    return true, cost
end
function M.CanEvolve(inst, catalyst_or_ctx)
    local g, def = M.State(inst), definition(inst)
    if not def then return false, "SPECIES" end
    if (g.level or 1) < 12 then return false, "LEVEL" end
    if g.stage == "evolved" or g.stage == "ascended" then return false, "EVOLVED" end
    local ctx = M.Context(inst, catalyst_or_ctx)
    local reason = "FORM"
    for _, f in ipairs(def.forms) do
        if not ctx.form_id or ctx.form_id == f.id then
            local ok, cost = checkForm(inst, f, ctx)
            if ok then
                local allowed, why = skills.CanSetMode(inst, f.role == "guard" and "combat" or "work", 3)
                if not allowed then return false, why end
                return true, f.id, cost
            end
            reason = cost
        end
    end
    return false, reason
end
local function transformed(inst, g, form_id)
    skills.UnlockDefaults(inst)
    refresh(inst)
    local companion = inst.components and inst.components.pal_companion
    if companion and companion.GetRecord then
        require("palcraft/pal_world_loop").RememberCompanion(companion:GetRecord())
    end
    emit(inst, "pal_evolution_started", { form = form_id, stage = g.stage, duration = 1.5 })
    if inst.Transform and SpawnPrefab and TheWorld and TheWorld.ismastersim then
        pcall(require("palcraft/motion_effects").PlayRitual, inst, g.rift_affinity and "rift_" .. g.rift_affinity or "evolve")
    end
    if inst.DoTaskInTime then
        inst:DoTaskInTime(1.5, function() emit(inst, "pal_evolution_finished", { form = form_id, stage = g.stage }) end)
    end
end
function M.Evolve(inst, form_id, catalyst)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ctx = M.Context(inst, catalyst)
    ctx.form_id = form_id or ctx.form_id
    local ok, selected, cost = M.CanEvolve(inst, ctx)
    if not ok then return false, selected end
    local paid, reason = M.PayMaterials(inst, ctx, cost)
    if not paid then return false, reason end
    local g = M.State(inst)
    local f = species.Form(definition(inst).id, selected)
    local previous_mode = M.GetStats(inst).mode
    g.stage, g.form, g.rift_affinity = "evolved", selected, f.faction
    local mode = f.role == "guard" and "combat" or "work"
    if mode ~= previous_mode then skills.SetMode(inst, mode) end
    transformed(inst, g, selected)
    return true, selected
end
function M.AscensionCost(inst, affinity)
    local def = definition(inst)
    for _, f in ipairs(def and def.forms or {}) do
        if f.faction == affinity and f.materials then return f.materials end
    end
    return affinity == "shadow" and { horrorfuel = 1 } or { purebrilliance = 1 }
end
function M.CanAscend(inst, affinity, progress)
    if affinity ~= "shadow" and affinity ~= "lunar" then return false, "AFFINITY" end
    local g = M.State(inst)
    if g.stage ~= "evolved" and g.stage ~= "ascended" then return false, "EVOLVE_FIRST" end
    if g.rift_affinity == affinity then return false, "AFFINITY_UNCHANGED" end
    if progress ~= nil and type(progress) ~= "table" then return false, "PROGRESS" end
    local ctx = M.Context(inst, progress)
    if progress and not progress.progress and not progress.boss_progress then ctx.progress = progress.bosses or progress end
    if not gear.HasProgress(ctx.progress, affinity == "shadow" and "stalker_atrium" or "alterguardian_phase3") then return false, "BOSS" end
    for id, count in pairs(M.AscensionCost(inst, affinity)) do if not has(ctx, id, count) then return false, "MATERIALS" end end
    return true
end
function M.Ascend(inst, affinity)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local ctx = M.Context(inst)
    local ok, reason = M.CanAscend(inst, affinity, ctx)
    if not ok then return false, reason end
    local paid, why = M.PayMaterials(inst, ctx, M.AscensionCost(inst, affinity))
    if not paid then return false, why end
    local g, def = M.State(inst), definition(inst)
    local selected = affinity .. "_" .. def.id
    for _, f in ipairs(def.forms) do if f.faction == affinity then selected = f.id break end end
    local s = genetics(inst)
    s.career = s.career or {}
    if g.stage == "evolved" then s.career.ascended_from = g.form end
    g.stage, g.form, g.rift_affinity = "ascended", selected, affinity
    transformed(inst, g, selected)
    return true, selected
end
function M.SetEverstone(inst, enabled)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if type(enabled) ~= "boolean" then return false, "BOOLEAN" end
    local s, g = genetics(inst), M.State(inst)
    s.career = s.career or {}
    if enabled and not g.everstone then
        s.career.visual_stage = (g.stage == "cub" or s.career.origin == "born") and "cub" or "stage1"
    end
    g.everstone = enabled
    refresh(inst)
    return true
end
function M.GetVisualScale(inst)
    local g, s = M.State(inst), genetics(inst)
    if g.everstone then return s.career and s.career.visual_stage == "cub" and 0.72 or 1 end
    return scales[g.stage] or 1
end
function M.WorkSpeed(stats, modifier)
    return math.min(stats.work_cap, stats.work * (modifier or 1))
end
function M.GetStats(inst, work_role)
    local def, g = definition(inst), M.State(inst)
    if not def then return nil end
    local level = math.max(1, math.min(20, g.level or M.LevelForXp(g.xp or 0)))
    local profile = aptitude.Profile(inst)
    local f, item = species.Form(def.id, g.form), gear.GetModifiers(inst)
    local branch = species.Form(def.id, profile.form)
    local role = branch and branch.role or def.primary
    local s = genetics(inst)
    local mode = s.career and s.career.mode or (role == "guard" and "combat" or "work")
    if not def.can_fight then mode = "work" end
    if mode == "combat" then role = "guard"
    elseif role == "guard" then
        local best = 0
        for work_role, rank in pairs(def.work_roles) do
            if work_role ~= "guard" and (rank > best or rank == best and work_role < role) then role, best = work_role, rank end
        end
    end
    local index = level >= 12 and (g.stage == "evolved" or g.stage == "ascended") and 3 or (level >= 5 and 2 or 1)
    local pack_mode = s._defense and s._defense.pack_mode or mode
    local pack = pack_mode == "combat" and (def.combat_pack or def.pack) or (def.work_pack or def.pack)
    role = work_role or role
    local task = role == "deliver" and "haul" or role
    local work = skills.GetWorkModifiers(inst, task)
    local work_index = aptitude.WorkIndex(inst, task, profile)
    local base_work = aptitude.WorkScale(work_index) * (1 + (level - 1) * 0.02)
    local work_bonus = traits.GetEffect(inst, "work") * traits.GetEffect(inst, role) * item.work * work.work
    if task == "haul" then work_bonus = work_bonus * work.handling end
    local combat_scale = aptitude.CombatScale(profile)
    local health_base = def.health * (1 + (level - 1) * 0.015)
    local damage_base = def.damage * (1 + (level - 1) * 0.01) * combat_scale
    local element = f and f.element or def.element
    if def.temperature_forms then element = inst._pal_heated and "fire" or "grass" end
    return { level = level, budget = "standard", role = role, mode = mode, element = element,
        aptitude = profile, combat_scale = combat_scale,
        faction = item.faction or g.rift_affinity or def.faction,
        base_health = health_base, base_damage = damage_base,
        health = health_base * traits.GetEffect(inst, "health"), damage = damage_base * traits.GetEffect(inst, "damage") * item.damage,
        work_index = work_index, base_work = base_work, work_cap = base_work * tuning.WORK_SPEED_CAP,
        work = base_work * math.min(tuning.WORK_SPEED_CAP, work_bonus),
        move = (1 + (level - 1) * 0.005) * traits.GetEffect(inst, "move"), pack = pack[index],
        cargo = math.floor(def.cargo * traits.GetEffect(inst, "cargo") * item.cargo),
        hunger = traits.GetEffect(inst, "hunger"), mood_drain = traits.GetEffect(inst, "mood_drain") * item.mood_drain,
        tool_wear = traits.GetEffect(inst, "tool_wear") * item.tool_wear,
        perish = traits.GetEffect(inst, "perish") * item.perish * work.perish, melt = item.melt,
        -- Keep a flat endgame badge from dominating a low-attack worker's basic hit.
        planar_damage = math.min(damage_base * .4, math.min(1, combat_scale) * (traits.GetEffect(inst, "planar_damage") + item.planar_damage)),
        planar_defense = item.planar_defense,
        reduction = math.min(0.5, item.reduction), healing = combat_scale * traits.GetEffect(inst, "healing") * item.healing,
        care = traits.GetEffect(inst, "care") * item.care, scale = M.GetVisualScale(inst),
        ecology = { light = def.permanent_light or item.light, cleanse = def.cleanse, temperature_forms = def.temperature_forms,
            insanity_immune = def.insanity_immune or item.insanity_immune, acid_immune = item.acid_immune,
            fire_immune = item.fire_immune, heat_immune = traits.GetEffect(inst, "heat_immune"), cold_immune = traits.GetEffect(inst, "cold_immune"),
            knockback_resist = item.knockback_resist or traits.GetEffect(inst, "knockback_resist"), full_load_speed = item.full_load_speed,
            rift_pickup = def.rift_pickup, clear_lunarthralls = def.clear_lunarthralls, mark_veins = def.mark_veins,
            night_lifesteal = def.night_lifesteal } }
end
return M
