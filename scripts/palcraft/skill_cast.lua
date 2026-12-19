-- One request lives in the current swing/cast's state memory. Interrupting the
-- graph drops it without spending a cooldown or leaving a delayed callback.
local skills = require("palcraft/pal_skills")
local combat = require("palcraft/pal_combat")
local rules = require("palcraft/rules")
local M = {}

local ranged = {
    web_ambush = true, cold_breath = true, echo_strike = true,
    thunder_interrupt = true, thunder_descent = true, enlightened_beam = true,
    firestorm = true, crystal_burst = true,
}

local function inRange(inst, target, id)
    if ranged[id] then return inst:GetDistanceSqToInst(target) <= 6 * 6 end
    local combatant = inst.components.combat
    if combatant.CalcAttackRangeSq then return inst:GetDistanceSqToInst(target) <= combatant:CalcAttackRangeSq(target) end
    local reach = combatant.GetAttackRange and combatant:GetAttackRange() or combatant.attackrange or 1.5
    if target.GetPhysicsRadius then reach = reach + target:GetPhysicsRadius(0) end
    return inst:GetDistanceSqToInst(target) <= reach * reach
end

local function valid(inst, cast)
    local c, target = inst.components, cast.target
    local worker, genes = c.pal_worker, c.pal_genetics
    if not inst:IsValid() or inst:IsInLimbo() or inst:IsAsleep()
        or worker.virtual or worker.in_routine or worker.returning
        or c.freezable and c.freezable:IsFrozen() or c.sleeper and c.sleeper:IsAsleep() then
        return false, "BUSY"
    end
    if c.pal_companion.owner ~= cast.owner or worker.base ~= cast.base
        or worker.followonly ~= cast.followonly or inst._pal_defense ~= cast.duty
        or inst.pal_combat_order ~= cast.order or genes.gear ~= cast.gear
        or skills.ActivePreset(inst) ~= cast.preset then return false, "CHANGED" end
    local ok, reason = skills.CanUseSkill(inst, cast.skill)
    if not ok then return false, reason end
    if cast.synergy then
        local owner = cast.synergy
        if (inst._pal_synergy_after or 0) > GetTime() or not owner:IsValid()
            or owner.userid ~= cast.owner or c.pal_companion:GetOwnerPlayer() ~= owner
            or not worker.followonly or inst:GetDistanceSqToInst(owner) > 25
            or not combat.CanTarget(inst, cast.trigger) then return false, "SYNERGY" end
    end
    if target then
        if cast.auto and c.combat.target ~= target or not combat.CanTarget(inst, target) or target:IsAsleep()
            or not rules.CanFight(inst, target) then return false, "TARGET" end
        if not inRange(inst, target, cast.skill) then return false, "RANGE" end
    end
    local d = skills.Skills[cast.skill]
    if d.friendly and not combat.SupportTargets(inst, d) then return false, "NO_INJURY" end
    return true
end

local function settle(inst, cast)
    local ok, result = skills.TriggerSkill(inst, cast.skill, cast.target, cast.manual)
    if ok and cast.synergy then inst._pal_synergy_after = GetTime() + 8 end
    return ok, result
end

local function release(inst, cast)
    local sg = inst.sg
    if not sg or sg.currentstate.name ~= "pal_cast" or sg.statemem.cast ~= cast or cast.released then return false end
    cast.released = true
    if not valid(inst, cast) then return false end
    return settle(inst, cast)
end

local function start(inst, cast)
    local sg = inst.sg
    sg:GoToState("pal_cast", cast)
    return sg.currentstate.name == "pal_cast" and sg.statemem.cast == cast
end

function M.TryQueued(inst)
    local sg = inst.sg
    local cast = sg and sg.currentstate.name == "attack" and sg.statemem.next_cast
    if not cast then return false end
    sg.statemem.next_cast = nil
    return valid(inst, cast) and start(inst, cast)
end

function M.Request(inst, id, target, options)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local d, sg = skills.Skills[id], inst.sg
    options = options or {}
    if not d or d.category == "life" or d.trigger == "passive" then
        return skills.TriggerSkill(inst, id, target, options.manual)
    end
    local cast = { skill = id, target = target, synergy = options.synergy, manual = options.manual }
    -- Headless balance simulations have no animation timeline.
    if not sg then return settle(inst, cast) end
    if sg.currentstate.name ~= "attack" and sg:HasStateTag("busy") then return false, "BUSY" end
    if d.power and not target then return false, "TARGET" end
    local c = inst.components
    cast.clip, cast.release = d.power and "cast" or "guard", release
    cast.auto, cast.trigger = options.auto, options.synergy and target
    if not d.power then cast.target = nil end
    cast.base, cast.followonly = c.pal_worker.base, c.pal_worker.followonly
    cast.owner, cast.gear = c.pal_companion.owner, c.pal_genetics.gear
    cast.duty, cast.order, cast.preset = inst._pal_defense, inst.pal_combat_order, skills.ActivePreset(inst)
    local ok, reason = valid(inst, cast)
    if not ok then return false, reason end
    -- Auto-casts and normal attacks can both tick at 2 s. A single slot in
    -- this swing avoids perpetual lockstep without interrupting a basic hit.
    if sg.currentstate.name == "attack" then
        if sg.statemem.next_cast then return false, "BUSY" end
        sg.statemem.next_cast = cast
        return true, "QUEUED"
    end
    return start(inst, cast)
end

return M
