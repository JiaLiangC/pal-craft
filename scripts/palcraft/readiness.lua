local tuning = require("palcraft/tuning")
local M = {}
local COST = { log = 2, rocks = 1, cutgrass = 2 }
local COST_TEXT = "木头×2、石头×1、草×2"
local policies = {
    rest = { name = "休整", rate = 0, bonus = 1, hint = "不领战备，仅自卫；回营吃饱后每天恢复两成生命。" },
    normal = { name = "常规", rate = 1, bonus = 1.10, hint = "战备消耗正常，备齐后战力 +10%。" },
    high = { name = "加强", rate = 1.5, bonus = 1.20, hint = "战备消耗 1.5 倍，备齐后战力 +20%。" },
    full = { name = "全面动员", rate = 2.5, bonus = 1.35, hint = "战备消耗 2.5 倍，战力 +35%，出勤累积疲劳。" },
}
function M.Clean(value) return policies[value] ~= nil and value or "normal" end

local function terminal(pet)
    local base = pet.components.pal_worker.base
    return base ~= nil and base:IsValid() and base.components.pal_base_terminal or nil
end
local function station(pet)
    local career = pet.components.pal_career
    return career ~= nil and career.profile.station ~= nil and career:GetStation() or nil
end
local function data(pet)
    local upkeep = pet.components.pal_upkeep
    return upkeep ~= nil and upkeep.data or nil
end
local function assigned(pet)
    local worker = pet.components.pal_worker
    if worker == nil or worker:Level("guard") <= 0 or worker.standby or worker.returning then return false end
    if worker.followonly then return true end
    local post = station(pet)
    if post and not post.components.pal_workplace.configurable then return post.components.pal_workplace.role == "guard" end
    local career = pet.components.pal_career
    local role = career ~= nil and career.profile.duty_role or nil
    return role == "guard" or (role == nil and pet.pal_species.primary == "guard")
        or (worker.job ~= nil and worker.job.kind == "guard")
end
local function policyFor(pet)
    local base = terminal(pet)
    return policies[M.Clean(base and base.readiness)]
end
local function onBreak(pet)
    local worker, career = pet.components.pal_worker, pet.components.pal_career
    return worker.standby or worker.returning or worker.recovering or worker.in_routine or worker.rest_left or worker.rest_target ~= nil
        or (not worker.followonly and career ~= nil and not career:DutyAvailable())
end

function M.CanPatrol(pet)
    local worker, needs = pet.components.pal_worker, pet.components.pal_sanity
    if pet.components.health:GetPercent() < .3 then return false, "重伤，回营吃到五成饱后休养；恢复三成生命后出勤" end
    if needs ~= nil and (needs.hunger < 30 or not needs:CanAct()) then return false, "先喂食或休养，再安排守卫" end
    if worker.returning or worker.standby then return false, "已停勤，重新安排工作后恢复" end
    if onBreak(pet) then return false, "休息中，下一班再出勤" end
    if worker.followonly then return true end
    local career = pet.components.pal_career
    local post = station(pet)
    if (post and not post.components.pal_workplace.configurable and post.components.pal_workplace.role ~= "guard")
        or (career and career.profile.duty_mode == "only" and career.profile.duty_role ~= "guard") then
        return false, "已指定其他专职，只在遇袭时自卫"
    end
    if policyFor(pet).rate == 0 then return false, "守卫休整中，可在监工台切换战备" end
    local d = data(pet)
    if d and (d.kit_shortage or 0) >= 1 then return false, "战备耗尽，回营等候：" .. COST_TEXT end
    return true
end

function M.Escort(pet)
    local d, base = data(pet), terminal(pet)
    if not (d and d.escort and base and assigned(pet)) or station(pet) ~= nil then return nil end
    local nearest, distance
    for other in pairs(base.workers) do
        if other ~= pet and other:IsValid() and not other.components.health:IsDead() then
            local w = other.components.pal_worker
            if w.base == base.inst and w.job and (w.job.kind == "haul" or w.job.kind == "deliver") then
                if other == pet._pal_escort then return other end
                local range = pet:GetDistanceSqToInst(other)
                if not nearest or range < distance then nearest, distance = other, range end
            end
        end
    end
    pet._pal_escort = nearest
    return nearest
end

-- A target outside the camp must still be near a bound workpost or convoy.
function M.Anchor(pet)
    local post = station(pet)
    if post and (post.components.pal_workplace.configurable or post.components.pal_workplace.role == "guard") then
        return post, (post.components.pal_workplace.radius_tiles or 8) * 4
    end
    local escort = M.Escort(pet)
    if escort then return escort, tuning.COMBAT_LEASH end
end

local function activity(pet)
    local c, w = pet.components, pet.components.pal_worker
    if c.combat and c.combat.target ~= nil then return "fight" end
    if not assigned(pet) or onBreak(pet) then return nil end
    if w.followonly then
        local player = c.pal_companion:GetOwnerPlayer()
        return player and pet:GetDistanceSqToInst(player) <= tuning.COMBAT_LEASH ^ 2 and "travel" or nil
    end
    if not terminal(pet) or not M.CanPatrol(pet) then return nil end
    if w.job and w.job.kind ~= "guard" then return nil end
    if station(pet) or (w.job and w.job.kind == "guard") then return "patrol" end
    return "guard"
end

local function elite(pet)
    return (pet.pal_species.tier or 1) >= 2 and pet.components.pal_worker:Level("guard") >= 3
end

function M.HungerMultiplier(pet)
    local w = pet.components.pal_worker
    if not w then return .5 end
    local duty = activity(pet)
    if duty == "fight" then return elite(pet) and 3.5 or 3 end
    if duty == "travel" then return 2.5 end
    if duty == "patrol" then return 2 end
    if duty == "guard" then return 1.8 end
    if assigned(pet) and policyFor(pet).rate == 0 then return .6 end
    local job = w.job and w.job.kind
    local rate = w.working and tuning.MODES[w:EffectiveMode()].hunger or .5
    if job == "deliver" or job == "haul" then return math.max(rate, 1.4) end
    if w.working and (job == "mine" or job == "chop") then return math.max(rate, 1.2) end
    return rate
end

function M.CombatMultiplier(pet)
    local d = data(pet)
    if not d or (d.kit or 0) <= 0 or not assigned(pet) or not M.CanPatrol(pet) then return 1 end
    return policyFor(pet).bonus
end

local rates = { guard = 1, patrol = 1.25, travel = 1.5, fight = 2 }
local function kitRate(pet, duty)
    return (rates[duty] or 0) * policyFor(pet).rate * (elite(pet) and 1.25 or 1)
end

function M.Tick(pet, days)
    local d = data(pet)
    if d == nil or not assigned(pet) or d.deserted then return end
    local c, home = pet.components, terminal(pet)
    if days > 0 and home and c.health:GetPercent() < 1 and not c.combat.target
        and (home.readiness == "rest" or c.health:GetPercent() < .3)
        and c.pal_sanity.hunger >= 50 and c.pal_sanity:CanAct()
        and home.inst:GetDistanceSqToInst(pet) <= home.radius ^ 2 then
        c.health:DoDelta(days * .2 * c.health.maxhealth, false, "pal_recovery")
        return
    end
    local duty = activity(pet)
    local rate = kitRate(pet, duty)
    if rate == 0 and ((d.kit_shortage or 0) < 1 or onBreak(pet)) then return end
    if (d.kit or 0) <= 0 then
        local owner = c.pal_companion.owner
        local base = terminal(pet)
        if not base and owner and c.pal_worker.followonly then
            local nearby = require("palcraft/access").BaseFor(pet, owner)
            if nearby and nearby:GetDistanceSqToInst(pet) <= tuning.SUPPLY_RANGE ^ 2 then
                base = nearby.components.pal_base_terminal
            end
        end
        if not base or base.readiness == "rest" then return end
        if base.inst:GetDistanceSqToInst(pet) > base.radius ^ 2 then
            d.kit_shortage = 1
            return
        end
        if require("palcraft/economy").Spend(owner, COST, base.inst) then
            d.kit, d.kit_shortage = 1, 0
            if c.pal_career then c.pal_career:AddMetric("materials_consumed", 5) end
        else
            d.kit_shortage = math.min(1, (d.kit_shortage or 0) + days * rate)
            if d.kit_shortage >= 1 and c.pal_worker.job and c.pal_worker.job.kind == "guard" then
                c.pal_worker:CancelJob("resting")
            end
            return
        end
    end
    d.kit = math.max(0, d.kit - days * rate)
    if rate > 0 and policyFor(pet) == policies.full then
        c.pal_sanity.overwork = math.min(1000, c.pal_sanity.overwork + days)
    end
end

function M.Describe(pet)
    local d = data(pet) or {}
    local base = terminal(pet)
    local available, reason = M.CanPatrol(pet)
    local eligible = assigned(pet)
    local role = not eligible and "未排守卫" or not base and "随行护卫" or station(pet) and "区域护卫" or d.escort and "护送货物" or "基地守卫"
    local state = not eligible and "可调整岗位" or not available and "暂停出勤"
        or (d.kit or 0) > 0 and ("战备余量 " .. math.ceil(d.kit * 100) .. "%") or "无战备加成"
    if not eligible then reason = "先在工作分配中安排守卫，再选护送或守家。" end
    return { role = role, state = state, eligible = eligible, escort = eligible and d.escort == true, hunger = M.HungerMultiplier(pet),
        bonus = M.CombatMultiplier(pet), hint = reason or ((d.kit or 0) > 0 and policyFor(pet).hint
            or "在补给仓备好" .. COST_TEXT .. "，随行时靠近监工台领取") }
end

function M.Snapshot(base)
    local policy = M.Clean(base.readiness)
    local rule = policies[policy]
    local economy = require("palcraft/economy")
    local sources = economy.Sources(base.owner, base.inst)
    local stock, needed = math.huge, {}
    for _, entry in ipairs({ {"log", "木头"}, {"rocks", "石头"}, {"cutgrass", "草"} }) do
        local prefab, name = entry[1], entry[2]
        local amount = economy.Count(sources, prefab)
        stock = math.min(stock, math.floor(amount / COST[prefab]))
        if amount < COST[prefab] then needed[#needed + 1] = name .. "×" .. (COST[prefab] - amount) end
    end
    local guards, active, daily, carried = 0, 0, 0, 0
    for pet in pairs(base.workers) do
        if pet:IsValid() and terminal(pet) == base and not pet.components.health:IsDead() and assigned(pet) then
            guards = guards + 1
            local rate = kitRate(pet, activity(pet))
            if rate > 0 then
                active, daily = active + 1, daily + rate
                carried = carried + ((data(pet) or {}).kit or 0)
            end
        end
    end
    local days = daily > 0 and (stock + carried) / daily or 0
    local alert
    if guards > 0 and policy ~= "rest" then
        if stock == 0 then alert = "补给仓再放" .. table.concat(needed, "、") .. "可凑一份战备。"
        elseif daily > 0 and days < 2 then alert = "按当前出勤量，战备不足两天。" end
    end
    return { policy = policy, name = rule.name, guards = guards, active = active, stock = stock,
        daily = math.floor(daily * 100 + .5) / 100, days = math.floor(days * 10) / 10,
        cost = COST_TEXT, hint = rule.hint, alert = alert }
end

function M.Handle(base, player, op, palid)
    if op == "readiness_set" then
        if player.userid ~= base.owner then return "只有基地主人能调整全营战备。" end
        if not policies[palid] then return "请选择有效的战备等级。" end
        base.readiness = palid
        for pet in pairs(base.workers) do
            if pet:IsValid() and terminal(pet) == base then
                local job = pet.components.pal_worker.job
                if palid == "rest" and job and job.kind == "guard" then pet.components.pal_worker:CancelJob("resting") end
            end
        end
        return "已切换至" .. policies[palid].name .. "。" .. policies[palid].hint
    elseif op == "readiness_escort" then
        local pet = require("palcraft/registry").Pal(palid)
        if not pet or terminal(pet) ~= base or pet.components.pal_companion.owner ~= player.userid then return "请选择自己驻守本营的伙伴。" end
        if station(pet) then return "已有指定区域，请先解除岗位牌绑定。" end
        if not assigned(pet) or not data(pet) then return "请先安排守卫岗位。" end
        local d = data(pet)
        d.escort = not d.escort
        pet._pal_escort = nil
        pet.components.pal_worker:CancelJob("idle")
        return d.escort and "已安排护送，优先跟随本营搬运伙伴。" or "已恢复基地守卫。"
    end
    return "未知战备操作。"
end
return M
