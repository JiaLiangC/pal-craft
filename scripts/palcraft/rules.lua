local tuning = require("palcraft/tuning")
local species = require("palcraft/species")
local M = {}

function M.AlivePlayer(doer)
    return doer ~= nil and doer:IsValid() and doer:HasTag("player")
        and not doer:HasTag("playerghost") and doer.userid ~= nil
        and doer.components.health ~= nil and not doer.components.health:IsDead()
end

function M.SafeGround(x, y, z)
    local map = TheWorld.Map
    return map:IsPassableAtPoint(x, y, z)
        and not map:IsOceanAtPoint(x, y, z, true)
        and not map:IsPointNearHole(Vector3(x, y, z))
end

function M.Target(doer, target)
    if not M.AlivePlayer(doer) or target == nil or not target:IsValid()
        or target:IsInLimbo() or target.components.health == nil
        or target.components.health:IsDead() or target.components.health:IsInvincible() then
        return false, "INVALID"
    end
    local companion = target.components.pal_companion
    if companion ~= nil then
        if target.components.pal_sanity ~= nil and target.components.pal_sanity:IsShadow() then
            return false, "INVALID"
        end
        local deserter = target.components.pal_upkeep ~= nil and target.components.pal_upkeep.data.deserted
        if not deserter and companion.owner ~= doer.userid then
            return false, "NOT_OWNER"
        end
    elseif species.FromWild(target.prefab) == nil then
        return false, "UNSUPPORTED"
    elseif target.components.follower ~= nil and target.components.follower.leader ~= nil then
        return false, "NOT_OWNER"
    end
    if target.components.rideable ~= nil and target.components.rideable:GetRider() ~= nil then return false, "INVALID" end
    if target.components.saddler ~= nil and target.components.saddler:GetSaddle() ~= nil then return false, "INVALID" end
    if target.components.burnable ~= nil and target.components.burnable:IsBurning() then
        return false, "INVALID"
    end
    if not M.SafeGround(target.Transform:GetWorldPosition()) then
        return false, "UNSAFE"
    end
    return true
end

function M.StatusMultiplier(target)
    if (target.components.freezable ~= nil and target.components.freezable:IsFrozen())
        or (target.components.sleeper ~= nil and target.components.sleeper:IsAsleep())
        or (target.sg ~= nil and (target.sg:HasStateTag("electrocute") or target.sg:HasStateTag("electrocuted"))) then
        return 1.5
    end
    return target.sg ~= nil and target.sg:HasStateTag("hit") and 1.3 or 1
end

function M.CanFight(inst, target)
    local companion = inst.components.pal_companion
    local leader = companion:GetOwnerPlayer()
    local sanity = inst.components.pal_sanity
    if sanity ~= nil and sanity:IsShadow() then
        return not inst.components.health:IsDead() and target ~= nil and target:IsValid()
            and target:HasTag("player") and M.AlivePlayer(target)
            and inst:GetDistanceSqToInst(target) < 20 ^ 2 and inst.components.combat:CanTarget(target)
    end
    if sanity ~= nil and not sanity:CanAct() then return false end
    local worker = inst.components.pal_worker
    if worker ~= nil and worker.standby then return false end
    local base = worker ~= nil and worker.base or nil
    local stationed = base ~= nil and base:IsValid()
    local guard = worker ~= nil and worker:Level("guard") > 0
    local anchor = stationed and (guard and base or inst) or leader
    local leash = stationed and guard and base.components.pal_base_terminal.radius or (guard and tuning.COMBAT_LEASH or 8)
    local retaliation = target ~= nil and companion._retaliation == target and GetTime() <= (companion._retaliation_until or 0)
    if worker and (worker.in_routine or worker.rest_left) and not retaliation then return false end
    if guard then
        local readiness = require("palcraft/readiness")
        if retaliation then
            anchor, leash = inst, 8
        elseif not readiness.CanPatrol(inst) then return false
        elseif stationed then
            local area, radius = readiness.Anchor(inst)
            if area ~= nil then anchor, leash = area, radius end
        end
    end
    local preference = inst.pal_species ~= nil and inst.pal_species.ecology or nil
    if preference ~= nil and preference.retreat ~= nil and inst.components.health:GetPercent() < preference.retreat then return false end
    if inst.components.health:IsDead() or (not M.AlivePlayer(leader) and not stationed)
        or target == nil or not target:IsValid()
        or target:IsInLimbo() or target:HasTag("player") or target:HasTag("pal_companion")
        or target.components.health == nil or target.components.health:IsDead()
        or target.components.combat == nil
        or inst:GetDistanceSqToInst(anchor) > leash ^ 2
        or target:GetDistanceSqToInst(anchor) > leash ^ 2 then
        return false
    end
    local follower = target.components.follower
    if stationed and not guard and not retaliation then
        return false
    end
    if follower ~= nil and follower.leader ~= nil then
        local owner = follower.leader
        if owner == leader or owner:HasTag("player") then
            return false
        end
        if owner.components.inventoryitem ~= nil then
            owner = owner.components.inventoryitem:GetGrandOwner()
            if owner ~= nil and owner:HasTag("player") then
                return false
            end
        end
    end
    return inst.components.combat:CanTarget(target)
end

return M
