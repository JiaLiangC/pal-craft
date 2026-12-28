-- Native attacks go straight to GetAttacked_Internal in DST. Wrap only one entry.
local M = {}
local traits = require("palcraft/pal_traits")
local gear = require("palcraft/pal_gear")
local growth = require("palcraft/pal_growth")

local function available(guard)
    return guard and guard:IsValid() and guard.components.combat and guard.components.health
        and not guard:HasTag("INLIMBO") and not (guard.IsInLimbo and guard:IsInLimbo())
        and not guard.components.health:IsDead()
end

function M.Link(target, attacker)
    local link = target._pal_guard
    if not link or target._pc_transferred or link.until_time <= GetTime() then return end
    local guard = link.inst
    if guard ~= attacker and guard ~= target and available(guard) then return link end
end

-- Bind a charge to the exact projected instance, never just the buff name.
-- On rejection release this table, not a replacement granted during the hit.
function M.Claim(target, id, expected)
    local charge = target._pal_combat_buffs and target._pal_combat_buffs[id]
    if not charge or not charge.heavy_block or charge.spent or charge.until_time <= (GetTime and GetTime() or 0)
        or expected and expected ~= charge then return end
    charge.spent = true
    return charge
end

function M.Transfer(link, attacker, raw)
    local guard = link.inst
    if raw <= 0 or not available(guard) or guard._pc_transferred then return end
    -- The guardian still uses its own armor, but mutual links cannot bounce a hit.
    guard._pc_transferred = true
    local ok, err = pcall(guard.components.combat.GetAttacked, guard.components.combat, attacker, raw * link.share)
    guard._pc_transferred = nil
    if not ok then error(err, 0) end
end

local function finish(charge, link, attacker, raw, health, before, ok, ...)
    if not ok or (...) == false then
        if charge then charge.spent = nil end
        if not ok then error((...), 0) end
    elseif link and health.currenthealth < before then
        M.Transfer(link, attacker, raw)
    end
    return ...
end

function M.Install(inst, combat, playerUntil)
    local c = inst.components
    if not c.combat or not c.health then return end
    if playerUntil then
        c.combat._pc_cover_until = math.max(c.combat._pc_cover_until or 0, playerUntil)
    end
    if c.combat._pc_incoming then return end
    local entry = c.combat.GetAttacked_Internal and "GetAttacked_Internal" or "GetAttacked"
    local attacked = c.combat[entry]
    if not attacked then return end
    c.combat._pc_incoming = true
    c.combat[entry] = function(component, attacker, damage, weapon, stimuli, spdamage, ...)
        if inst._pal_calculated_damage or not c.health
            or playerUntil and component._pc_cover_until <= GetTime() then
            return attacked(component, attacker, damage, weapon, stimuli, spdamage, ...)
        end
        local reduction, defense, heavy, link = combat.Defense(inst, attacker, playerUntil ~= nil)
        local raw = damage
        local block = damage and heavy and damage >= c.health.maxhealth * .15
        damage = damage and damage * (1 - reduction) or damage
        if spdamage and spdamage.planar then
            local base = not playerUntil and growth.GetStats(inst).planar_defense or 0
            if defense > base then
                local modified = {}
                for k, v in pairs(spdamage) do modified[k] = v end
                modified.planar = math.max(0, modified.planar - (defense - base))
                spdamage = modified
            end
        end
        if not playerUntil then
            if stimuli == "electric" then damage = damage and damage * traits.GetEffect(inst, "lightning_damage") end
            local item = gear.GetModifiers(inst)
            if stimuli == "fire" and (item.fire_immune or traits.GetEffect(inst, "light_burn_immune") and (damage or 0) <= c.health.maxhealth * 0.02) then damage = 0 end
            if stimuli == "acid" and (item.acid_immune or inst.pal_species.cleanse) then damage = 0 end
            for _, buff in pairs(inst._pal_combat_buffs or {}) do
                if buff.until_time > GetTime() and buff.projectile_dodge and weapon and weapon.HasTag and weapon:HasTag("projectile") then return false end
            end
        end
        if (block or link) and damage and damage > 0 and not c.health:IsDead()
            and not (c.health.IsInvincible and c.health:IsInvincible()) then
            local charge = block and M.Claim(inst,heavy.id,heavy.instance)
            if charge then damage = damage * (1 - heavy.value) end
            return finish(charge, link, attacker, raw, c.health, c.health.currenthealth,
                pcall(attacked, component, attacker, damage, weapon, stimuli, spdamage, ...))
        end
        return attacked(component, attacker, damage, weapon, stimuli, spdamage, ...)
    end
end
return M
