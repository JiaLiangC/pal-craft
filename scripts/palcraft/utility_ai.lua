-- Server-side intent selection. Probing a candidate must not reserve it,
-- spend an invitation, advance a job or settle a gameplay event.
local access = require("palcraft/access")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local M = { PERIOD = .5, RETRY = 10, STALL = 8, LEASE = 3 }
local INERTIA = 8
local greeting = { lively=38, quiet=16 }

local function distance(pet, target)
    return math.sqrt(pet:GetDistanceSqToInst(target))
end

-- A failed path is a short-lived observation, never part of the save record.
function M.Failed(w, target)
    if target then
        w._failed_paths = w._failed_paths or setmetatable({}, { __mode = "k" })
        w._failed_paths[target] = GetTime() + M.RETRY
    end
end

function M.Avoid(w, target)
    return w._failed_paths ~= nil and (w._failed_paths[target] or 0) > GetTime()
end

-- Lexicographic picker: an ineligible candidate has no score, not a zero.
function M.Better(target, score, best, bestScore, tier, bestTier)
    if not best then return true end
    if tier ~= bestTier then return tier > bestTier end
    return score > bestScore or score == bestScore and target.GUID < best.GUID
end

-- Enforce eligibility before calling this function. No finite distance or
-- aptitude bonus can overtake fire control or an explicitly preferred duty.
function M.WorkScore(w, kind, target, preference, shortage)
    local pet = w.inst
    local profile = pet.components.pal_career and pet.components.pal_career.profile
    local tier = kind == "extinguish" and 5 or target.prefab == "moonglass_charged" and 4
        or profile and profile.duty_mode == "prefer" and profile.duty_role == kind and 3
        or kind == "haul" and 2 or 1
    local score = preference + 4 * w:Level(kind) + 16 * (shortage or 0) - distance(pet, target)
    return tier, score
end

-- The camp selects responders globally. Compare scores only inside a single
-- duty tier, never use a high personal score to jump the three-seat limit.
function M.ResponseScore(w, target)
    local pet = w.inst
    local continuing = pet._pal_defense and pet._pal_defense.target == target
    return 4 * w:Level("guard") + (continuing and INERTIA or 0)
        + 6 * pet.components.health:GetPercent() - .4 * distance(pet, target)
end

function M.StationAllowed(w, station)
    local pet = w.inst
    if not station or not station:IsValid() or station:IsInLimbo()
        or station:HasTag("burnt") or station:HasTag("fire") or station:HasTag("smolder")
        or M.Avoid(w, station) or not access.CanShare(station, pet) then return false end
    if w.base and not w.followonly then
        if not w.base:IsValid() then return false end
        local base = w.base.components.pal_base_terminal
        return base:IsMember(pet.components.pal_companion.owner)
            and w.base:GetDistanceSqToInst(station) <= base.radius ^ 2
    end
    -- A follower must not walk across the world to a distant owned feeder.
    return pet:GetDistanceSqToInst(station) <= 40 ^ 2
end

-- Normalized deficit curve: neither full health nor satiety earns a bonus.
local function need(value)
    local missing = 1 - math.min(1, math.max(0, value))
    return missing * missing
end

local function stationScore(w, station, hunger, hp, mood, night)
    if not station:IsValid() then return end
    local c, pet = station.components, w.inst
    if not (c.pal_rest or c.pal_feeder) or not M.StationAllowed(w, station) then return end
    local travel = math.min(30, distance(pet, station) * .8)
    local stick = w.recovery_goal == station and INERTIA or 0
    if c.pal_feeder and hunger < 70 and c.pal_feeder:HasFoodFor(pet) then
        return 100 * need(hunger / 100) + stick - travel, "eat"
    end
    local rest = c.pal_rest
    if not rest or not rest:CanRest(pet) then return end
    if not night and not w.rest_requested and (not rest.spa or hp >= .6 and mood >= 35) then return end
    local quality = rest:Quality() / 75
    local score = math.max(100 * need(hp), 65 * need(mood / 100), night and 40 or 0)
    if rest.spa and hp < .5 then score = score + 15 end
    return score * quality + stick - travel, rest.spa and "spa" or "bed"
end

function M.Recovery(w)
    local c = w.inst.components
    local hp, needs = c.health:GetPercent(), c.pal_sanity
    local hunger, mood = needs.hunger, needs.mood
    local night = w:NightRestDue()
    local best, value, purpose, bestTier
    for _, station in registry.CareStations() do
        local score, reason = stationScore(w, station, hunger, hp, mood, night)
        local tier = hunger < 20 and reason == "eat" and 2 or 1
        if score and M.Better(station, score, best, value, tier, bestTier) then
            best, value, purpose, bestTier = station, score, reason, tier
        end
    end
    return best, value, purpose
end

local function followTarget(w)
    local c = w.inst.components
    if not c.pal_sanity:CanAct() then return end
    return c.pal_career and c.pal_career:GetStation()
        or w.base and w.base:IsValid() and w.base or c.pal_companion:GetOwnerPlayer()
end

local function idleChoice(w)
    local pet = w.inst
    local target = followTarget(w)
    local follow = target and distance(pet, target) * 5 or 0
    local owner = pet.components.pal_companion:GetOwnerPlayer()
    if owner and pet:GetDistanceSqToInst(owner) <= 12 ^ 2 and w:MayInvite() then
        -- Nature is cosmetic: only choose between greeting and staying close.
        local nature = pet.components.pal_genetics.nature
        local greet = greeting[nature] or 25
        if w.invite_until and w.invite_until > GetTime() then greet = greet + INERTIA end
        if greet >= follow then return "leisure", owner, "greet", greet end
    end
    if target then return "follow", target, "stay_close", follow end
    return "idle", nil, "no_target", 0
end

local function mandatory(w)
    local pet = w.inst
    local c, sg, duty = pet.components, pet.sg, pet._pal_defense
    if not TheWorld.ismastersim or w.virtual or pet:IsAsleep() or pet:IsInLimbo() or c.health:IsDead()
        or sg and sg:HasStateTag("frozen") then return "wait", nil, "inactive" end
    if w.pending_base_id or w.pending_release then return "wait", nil, "ownership" end
    local order = pet.pal_combat_order
    if order and order.type == "retreat" then return "wait", nil, "recall" end
    if duty and duty.kind == "evacuate" then return "defense", duty.target, "evacuate" end
    if pet.pal_species.id == "butterfly" and require("palcraft/talents").Threatened(pet) then
        return "flee", nil, "danger"
    end
    if (w.retreat_until or 0) > GetTime() then return "wait", nil, "escaping" end
    if w.standby or w.returning then return "hold", w.base, w.returning and "return" or "standby" end
    local enemy = c.combat.target
    if duty and (duty.kind ~= "intercept" or c.health:GetPercent() < .3) then
        return "defense", duty.target, duty.kind
    end
    if not duty and w.followonly and order and c.pal_genetics.career
        and c.pal_genetics.career.cautious and c.health:GetPercent() < .35 then
        return "wait", nil, "cautious"
    end
    if enemy and pet.pal_species.can_fight ~= false and rules.CanFight(pet, enemy) then
        return "combat", enemy, "engaged"
    end
    if duty then return "defense", duty.target, duty.kind end
    if order and order.type == "hold" then return "wait", nil, "hold_position" end
    if sg and sg:HasStateTag("busy") and not sg:HasStateTag("palworking")
        and sg.currentstate.name ~= "pal_resting" then return "wait", nil, "committed" end
end

-- Return executor, target, reason and optional utility. Mandatory orders are
-- gates, not oversized scores. Only optional care competes with automatic work.
function M.Choose(w)
    local mode, target, reason = mandatory(w)
    if mode then return mode, target, reason end
    local pet, c = w.inst, w.inst.components
    local required = w:NeedsRecovery()
    local job, needs = w.job, c.pal_sanity
    if job and (not job.target:IsValid() or job.target:IsInLimbo() or w.deadline and GetTime() > w.deadline) then
        return "job", job.target, "invalidate"
    end
    if not required then
        if w.quick then return "quick", w.quick, "command" end
        if job and (w.working or job.field or job.kind == "tribute" or job.kind == "deliver"
            or job.kind == "extinguish" or job.seed_source or w.plan and w.plan.role and w.plan.role ~= "auto") then
            return "job", job.target, "assigned"
        end
    end

    local work = job and 28 + 4 * w:Level(job.kind) + math.min(10, (w.progress or 0) * 5)
        - math.min(16, distance(pet, job.target) * .4) or 0
    if required or w.base and w.base:IsValid() and
        (needs.hunger < 50 or c.health:GetPercent() < .6 or needs.mood < 35) then
        local station, score, goal = M.Recovery(w)
        if station and (required or score > work + (job and INERTIA or 0)) then
            return "recover", station, goal, score
        end
        if required then return "recover", nil, "blocked" end
    end
    if job then return "job", job.target, "auto", work end
    return idleChoice(w)
end

return M
