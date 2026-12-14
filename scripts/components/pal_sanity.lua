local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local calendar = require("palcraft/calendar")
local readiness = require("palcraft/readiness")

local PalSanity = Class(function(self, inst)
    self.inst = inst
    self.hunger, self.sanity = 100, 100
    self.mode, self.stage = 2, "normal"
    self.overwork, self.shadow_risk = 0, false
    self._task = inst:DoPeriodicTask(2, function() self:Tick(2) end)
end)

function PalSanity:IsShadow() return self.stage == "shadow" end
function PalSanity:Crisis()
    if self.stage ~= "normal" then return self.stage end
    if self.hunger <= 0 or self.sanity <= 0 then return "critical" end
    if self.hunger < 30 or self.sanity < 20 then return "warning" end
    return "normal"
end
function PalSanity:CanAct()
    return self.stage == "normal" and self.hunger > 0
        and (self.inst.components.pal_upkeep == nil or not self.inst.components.pal_upkeep:IsOnStrike())
        and (self.strike_until == nil or self.strike_until <= GetTime())
end

function PalSanity:Sync()
    self.inst._pal_hunger:set(math.floor(self.hunger))
    self.inst._pal_sanity:set(math.floor(self.sanity))
    self.inst._pal_state:set(self.stage == "shadow" and 2 or (self.stage == "broken" and 1 or 0))
end

function PalSanity:Breakdown()
    if self.stage ~= "normal" then return end
    self.stage = "broken"
    self.shadow_risk = self.overwork >= tuning.OVERWORK_SHADOW_DAYS
    self.deadline = GetTime() + tuning.BREAKDOWN_TIME
    self.inst.components.pal_worker:CancelJob()
    self.inst.components.combat:SetTarget(nil)
    self.inst.components.locomotor:Stop()
    if self.effect == nil then
        self.effect = SpawnPrefab("shadow_despawn")
        if self.effect ~= nil then self.effect.Transform:SetPosition(self.inst.Transform:GetWorldPosition()) end
    end
    self:Sync()
end

function PalSanity:Calm(amount)
    if self:IsShadow() then return end
    self.sanity = math.min(100, self.sanity + amount)
    if self.stage == "broken" and self.sanity >= 20 then
        self.stage, self.deadline = "normal", nil
        self.shadow_risk = self.overwork >= tuning.OVERWORK_SHADOW_DAYS
        self.effect = nil
        if self.inst.components.pal_career ~= nil then self.inst.components.pal_career:OnRescued() end
    end
    self:Sync()
end

local function sleepRecovery(inst, station)
    if not station or not station:IsValid() or not station.components.pal_rest
        or inst:GetDistanceSqToInst(station) > 5 ^ 2
        or not require("palcraft/access").CanShare(station, inst) then return 50 end
    if station.components.pal_rest.spa then return 75 end
    local workplace = station.components.pal_workplace
    return workplace and workplace.quality == 2 and 65 or 55
end

-- DST reports phase progress from 0 to 1 regardless of season or clock segments.
function PalSanity:UpdateSleep(progress)
    local previous = self.sleep_progress
    if previous == nil or progress <= previous then return end
    self.sleep_progress = progress
    local c = self.inst.components
    if self:IsShadow() or c.health:IsDead() or c.combat.target or c.pal_worker.working then return end
    -- ExitRoutine clears rest_target before the stategraph settles the last interval.
    self.sleep_station = c.pal_worker.rest_target or self.sleep_station
    local amount = (progress - previous) * sleepRecovery(self.inst, self.sleep_station)
    self:Calm(amount * math.max(1, c.pal_genetics:Multiplier("rest_sanity")))
    local heal = math.min(c.health.maxhealth - c.health.currenthealth, c.health.maxhealth * amount / 100)
    if heal > 0 then c.health:DoDelta(heal, true, "pal_sleep") end
end

local function onNight(inst, isnight)
    local sanity = inst.components.pal_sanity
    if isnight then
        sanity.sleep_progress = 0
    else
        sanity:UpdateSleep(1)
        sanity.sleep_progress = nil
    end
end

function PalSanity:BeginSleep()
    self.sleep_station = self.inst.components.pal_worker.rest_target
    self.sleep_progress = TheWorld.state.isnight and TheWorld.state.timeinphase or nil
    self.inst:WatchWorldState("isnight", onNight)
end

function PalSanity:EndSleep()
    self.inst:StopWatchingWorldState("isnight", onNight)
    self:UpdateSleep(TheWorld.state.isnight and TheWorld.state.timeinphase or 1)
    self.sleep_progress, self.sleep_station = nil, nil
end

function PalSanity:BecomeShadow()
    if self:IsShadow() then return end
    self.stage, self.deadline = "shadow", nil
    self.inst:AddTag("pal_shadow")
    self.inst:AddTag("hostile")
    self.inst:RemoveTag("companion")
    self.inst.AnimState:SetMultColour(0.25, 0.12, 0.3, 1)
    self.inst.components.pal_worker:CancelJob()
    self.inst.components.pal_companion:Bind(nil)
    self.inst.components.pal_worker.base = nil
    if self.inst.components.pal_career ~= nil then self.inst.components.pal_career:RecordLoss("shadow") self.inst.components.pal_career:SetStatus("shadow") end
    self.inst.components.combat:SetDefaultDamage(self.inst.pal_species.damage * 1.5)
    self:Sync()
end

function PalSanity:FoodValues(item)
    if item == nil or not item:IsValid() then return nil end
    local values = require("palcraft/ecology").FoodValues(self.inst, item)
    if values == nil then return nil, self.inst.components.pal_genetics:Has("picky") and "PICKY" or "DIET" end
    local genetics = self.inst.components.pal_genetics
    if genetics:Has("picky") and (item.prefab:find("monster", 1, true) ~= nil
        or (not values.material and not item:HasTag("preparedfood") and not item:HasTag("dried") and not item:HasTag("pal_feed")
            and item.prefab:find("cooked", 1, true) == nil)) then
        return nil, "PICKY"
    end
    return values
end

function PalSanity:Feed(item, doer, manual)
    if self:IsShadow() then return false end
    local values, reason = self:FoodValues(item)
    if values == nil then
        if manual and reason == "PICKY" then
            self.strike_until = GetTime() + calendar.ToSeconds(0.125)
            self.inst.components.pal_worker:CancelJob()
        end
        if manual and self.inst.components.pal_career ~= nil then self.inst.components.pal_career:Emote("*这不是我想吃的东西*", false) end
        return false
    end
    local hunger, sanity, health = values.hunger, values.sanity, values.health
    hunger = hunger * self.inst.components.pal_genetics:Multiplier("meal_hunger")
    local career = self.inst.components.pal_career
    local prefab, quality = item.prefab, career ~= nil and career:FoodQuality(item) or 1
    local nourished = hunger > 0 and self.hunger <= 90
    local food = items.TakeOne(item)
    if food == nil then return false end
    food:Remove()
    self.hunger = math.max(0, math.min(100, self.hunger + hunger))
    self.sanity = math.max(0, math.min(100, self.sanity + sanity))
    self.inst.components.health:DoDelta(health, nil, "pal_food")
    if career ~= nil then career:OnMeal(prefab, quality) end
    if career ~= nil then career:AddMetric("food_consumed", 1) end
    if nourished and self.inst.components.pal_bond ~= nil then
        self.inst.components.pal_bond:OnMeal(career ~= nil and career.profile.favorite == prefab)
    end
    if sanity >= 15 and self.stage == "broken" then
        self:Calm(20)
    elseif self.sanity <= 0 then
        self:Breakdown()
    end
    self:Sync()
    return true
end

function PalSanity:UpdateOverwork(dt, working, mode)
    local worker, career = self.inst.components.pal_worker, self.inst.components.pal_career
    local rate
    if working then
        rate = mode == 3 and 1 or -(mode == 1 and tuning.OVERWORK_RELAXED_RECOVERY or tuning.OVERWORK_STANDARD_RECOVERY)
    else
        local resting = career ~= nil and (career.status == "resting" or career.status == "breaktime")
            or (self.inst.sg ~= nil and self.inst.sg.currentstate.name == "pal_resting")
        rate = -(worker.recovering and resting and tuning.OVERWORK_ACTIVE_RECOVERY or tuning.OVERWORK_IDLE_RECOVERY)
        local station = worker.rest_target
        if station ~= nil and station:IsValid() and station.components.pal_rest ~= nil
            and self.inst:GetDistanceSqToInst(station) <= 5 ^ 2
            and require("palcraft/access").CanShare(station, self.inst) then
            if station.components.pal_rest.spa then rate = rate * 3
            elseif career ~= nil and career:GetHome() == station and station.components.pal_workplace ~= nil then
                rate = rate * station.components.pal_workplace.quality
            end
        end
    end
    local previous = self.shadow_risk
    self.overwork = math.max(0, math.min(1000, self.overwork + rate * calendar.ToDays(dt)))
    self.shadow_risk = self.overwork >= tuning.OVERWORK_SHADOW_DAYS
    if self.shadow_risk and not previous and career ~= nil then
        career:Emote("*长期高压已经吃不消了，需要停下休养*", true)
    end
end

function PalSanity:Tick(dt)
    if self.sleep_progress ~= nil then self:UpdateSleep(TheWorld.state.timeinphase) end
    if self.inst.components.health:IsDead() then return end
    if self:IsShadow() then return end
    local worker = self.inst.components.pal_worker
    local genetics = self.inst.components.pal_genetics
    local effective_mode = worker:EffectiveMode()
    local mode = tuning.MODES[effective_mode] or tuning.MODES[2]
    local working = worker.working == true
    self:UpdateOverwork(dt, working, effective_mode)
    local food_rate = require("palcraft/value").FoodRate(self.inst)
    local drain = tuning.HUNGER_PER_DAY * readiness.HungerMultiplier(self.inst) * food_rate
        * genetics:Multiplier("hunger") * calendar.ToDays(dt)
    self.hunger = math.max(0, self.hunger - drain)
    local change = working and mode.sanity or 4
    if change < 0 then change = change * genetics:Multiplier("work_sanity") end
    if working and change < 0 and self.inst.components.pal_bond ~= nil then
        change = change * self.inst.components.pal_bond:StrainMultiplier()
    end
    if working and not genetics:Has("shadowworker") then
        if genetics:Has("innate_worker") and self.hunger < 30 then change = change - 8 end
        if genetics:Has("pretend_stable") and self.sanity < 50 then change = change - 8 end
    end
    if self.hunger <= 0 and self.sleep_progress == nil then
        local hunger_damage = math.max(5, self.inst.components.health.maxhealth * 0.2)
        self.inst.components.health:DoDelta(-calendar.ToDays(dt) * hunger_damage, true, "pal_starvation")
        change = change - 24
    end
    if change < 0 then change = change * genetics:Multiplier("corruption") end
    local career = self.inst.components.pal_career
    if working and career ~= nil and not genetics:Has("shadowworker") then
        change = change + (career.satisfaction - 60) / 100 * 8
    end
    if self.sanity < 20 and not self.warned then
        self.warned = true
        local owner = self.inst.components.pal_companion:GetOwnerPlayer()
        if owner ~= nil and owner.components.talker ~= nil then owner.components.talker:Say("伙伴理智过低，需要休息或安抚！") end
    elseif self.sanity >= 30 then self.warned = nil end
    if self.sleep_progress == nil and self.mode == 1 and self.sanity < 20 and self.stage == "normal" and math.random() < 0.01 then
        self.strike_until = GetTime() + calendar.ToSeconds(0.0625)
        self.inst:PushEvent("gotosleep")
        self.inst:DoTaskInTime(calendar.ToSeconds(0.0625), function() self.inst:PushEvent("onwakeup") end)
    end
    if self.stage == "normal" then
        self.sanity = math.max(0, math.min(100, self.sanity + change * calendar.ToDays(dt)))
        if self.sanity <= 0 then self:Breakdown() end
    else
        if self.hunger > 0 then self:Calm(tuning.BREAKDOWN_RECOVERY_PER_DAY * calendar.ToDays(dt)) end
        if self.stage == "broken" and self.shadow_risk and self.deadline ~= nil and GetTime() >= self.deadline then self:BecomeShadow() end
    end
    require("palcraft/activity_log").Needs(self.inst)
    self:Sync()
end

function PalSanity:OnSave()
    return { hunger = self.hunger, sanity = self.sanity, mode = self.mode, stage = self.stage,
        overwork = self.overwork, shadow_risk = self.shadow_risk,
        breakdown = self.deadline ~= nil and math.max(0, self.deadline - GetTime()) or nil,
        strike = self.strike_until ~= nil and math.max(0, self.strike_until - GetTime()) or nil }
end

function PalSanity:Apply(data)
    self.overwork = math.max(0, math.min(1000, tonumber(data.overwork) or 0))
    self.shadow_risk = data.shadow_risk == true
    self.hunger = math.max(0, math.min(100, tonumber(data.hunger) or 100))
    self.sanity = math.max(0, math.min(100, tonumber(data.sanity) or 100))
    self.mode = tuning.MODES[data.mode] ~= nil and data.mode or 2
    self.stage = "normal"
    if data.stage == "shadow" then
        self:BecomeShadow()
    elseif data.breakdown ~= nil or self.sanity <= 0 then
        self.stage = "broken"
        self.deadline = GetTime() + math.max(0, math.min(tuning.BREAKDOWN_TIME, tonumber(data.breakdown) or tuning.BREAKDOWN_TIME))
    end
    self.strike_until = data.strike ~= nil and GetTime() + math.min(calendar.ToSeconds(0.125), data.strike) or nil
    self:Sync()
end

function PalSanity:OnLoad(data)
    if data ~= nil then self.inst:DoTaskInTime(0, function() self:Apply(data) end) end
end
function PalSanity:OnRemoveFromEntity()
    if self._task ~= nil then self._task:Cancel() end
end
return PalSanity
