local balance = require("palcraft/balance")
local economy = require("palcraft/economy")
local registry = require("palcraft/registry")
local tuning = require("palcraft/tuning")
local calendar = require("palcraft/calendar")
local readiness = require("palcraft/readiness")
local PalUpkeep = Class(function(self, inst)
    self.inst, self.data, self.state = inst, balance.Clean(), 0
    self.task = inst:DoPeriodicTask(5, function() self:Tick(5) end)
end)
function PalUpkeep:IsOnStrike() return self.incompatible ~= nil or self.state >= 2 or self.data.deserted end
function PalUpkeep:Efficiency()
    local needs = self.inst.components.pal_sanity
    return balance.Efficiency(self.data, needs.hunger, needs.sanity)
end
function PalUpkeep:Sync()
    self.state = balance.State(self.data.low, self.data.deserted)
    self.inst._pal_labor:set(self.state)
end
function PalUpkeep:Apply(saved)
    self.data = assert(balance.Clean(saved), "invalid Pal-Craft upkeep")
    self:Sync()
end
function PalUpkeep:Desert()
    if self.data.deserted or self.inst.components.pal_sanity:IsShadow() then return end
    local career, companion, worker = self.inst.components.pal_career, self.inst.components.pal_companion, self.inst.components.pal_worker
    local owner = companion:GetOwnerPlayer()
    career:Log("deserted")
    career:RecordLoss("deserted")
    career.profile.buddy, career.profile.bonds = nil, {}
    for _, id in ipairs({ career.profile.station or "", career.profile.home or "" }) do
        local station = registry.Station(id)
        if station ~= nil then station.components.pal_workplace:Unassign(career.profile.id) end
    end
    career.profile.station, career.profile.home = nil, nil
    worker:CancelJob("deserted")
    worker:ExitRoutine()
    if self.inst.components.inventory ~= nil then self.inst.components.inventory:DropEverything() end
    worker.base, companion.owner = nil, nil
    companion:Bind(nil)
    registry.IndexOwner(self.inst, nil)
    self.inst._pal_owner:set("")
    self.inst:RemoveTag("companion")
    self.inst:AddTag("pal_deserter")
    self.data.deserted, self.data.away = true, 0
    career:SetStatus("deserted")
    career:Emote("*这次是真的要离开了*", true)
    if owner ~= nil and owner.components.talker ~= nil then owner.components.talker:Say("伙伴因长期缺供叛逃了，还有一小段时间可以追回！") end
    self:Sync()
end
function PalUpkeep:CaptureRecord(userid)
    local companion = self.inst.components.pal_companion
    local old = companion.owner
    local deserted = self.data.deserted
    companion.owner = userid
    self.data.deserted = false
    local record = companion:GetRecord()
    companion.owner = old
    self.data.deserted = deserted
    if record ~= nil then
        record.upkeep = balance.Clean()
        if record.career ~= nil then
            record.career.station, record.career.home, record.career.buddy, record.career.bonds = nil, nil, nil, {}
            record.career.journal[#record.career.journal + 1] = { day = TheWorld.state.cycles or 0, event = "recaptured" }
            while #record.career.journal > 8 do table.remove(record.career.journal, 1) end
        end
        if record.career ~= nil and TheWorld.components.pal_society ~= nil then TheWorld.components.pal_society:ClearLoss(record.career.id) end
    end
    return record
end
function PalUpkeep:Tick(dt)
    if self.incompatible ~= nil then return end
    if self.inst.components.health:IsDead() or self.inst.components.pal_sanity:IsShadow() then return end
    local days = calendar.ToDays(dt)
    if self.data.deserted then
        self.data.away = self.data.away + days
        if self.data.away >= balance.RETURN_WINDOW then
            local effect = SpawnPrefab("shadow_despawn")
            if effect ~= nil then effect.Transform:SetPosition(self.inst.Transform:GetWorldPosition()) end
            self.inst:Remove()
        end
        return
    end
    local companion = self.inst.components.pal_companion
    if companion.owner == nil then return end
    local career, sanity, worker = self.inst.components.pal_career, self.inst.components.pal_sanity, self.inst.components.pal_worker
    local kind = balance.Species(self.inst.pal_species.id)
    readiness.Tick(self.inst, days)
    local budget = economy.Budget(companion.owner, self.inst)
    local maintenance_enabled = kind.maintenance ~= nil and worker.base ~= nil and worker.base:IsValid()
        and worker.base.components.pal_base_terminal.level >= 2
    if maintenance_enabled and (worker.working or worker.aura_active or self.inst.components.combat.target ~= nil) then
        local mode = tuning.MODES[worker:EffectiveMode()]
        self.data.work = math.min(1000, self.data.work + days * (worker.working and mode.speed or 1)
            * self.inst.components.pal_genetics:Multiplier("wear"))
    end
    local proficiency = career ~= nil and career:SkillMultiplier(self.inst.pal_species.primary) or 1
    local interval = kind.interval ~= nil and kind.interval * proficiency or nil
    local due = maintenance_enabled and kind.maintenance ~= nil and self.data.work >= interval
    if due and economy.Spend(companion.owner, kind.maintenance, self.inst) then
        self.data.work = self.data.work - interval
        due = self.data.work >= interval
        local consumed = 0
        for _, count in pairs(kind.maintenance) do consumed = consumed + count end
        if career ~= nil then career:AddMetric("materials_consumed", consumed) end
    end
    local bad = (not worker.standby and budget.allowed[self.inst] ~= true) or due or sanity.hunger < balance.LOW_HUNGER or sanity.sanity < 15
    local healthy = not bad and sanity.hunger >= balance.RECOVER_HUNGER and sanity.sanity >= 25
    balance.Exposure(self.data, days, bad, healthy, worker.rest_target ~= nil or worker.recovering)
    local previous = self.state
    self:Sync()
    if self.state >= 2 then
        worker:CancelJob("strike")
        self.inst.components.combat:SetTarget(nil)
    elseif self.state == 1 then career:SetStatus(due and "maintenance" or "shortage") end
    if previous < 1 and self.state >= 1 then career:Emote("*口粮和维护物资不够了……*", true) end
    if previous < 2 and self.state >= 2 then career:Log("strike") career:Emote("*先把补给问题解决再说*", true) end
    if previous >= 2 and self.state < 2 then career:Log("restored") end
    if self.data.low >= balance.DESERT_TIME and (sanity.shadow_risk or sanity.overwork >= tuning.OVERWORK_SHADOW_DAYS) then self:Desert() end
end
function PalUpkeep:OnSave() return self.incompatible or balance.Clean(self.data) end
function PalUpkeep:OnLoad(saved)
    if balance.Clean(saved) == nil then self.incompatible = saved self.inst._pal_labor:set(2) return end
    self:Apply(saved)
    if self.data.deserted then
        self.inst:RemoveTag("companion")
        self.inst:AddTag("pal_deserter")
        self.inst:DoTaskInTime(0, function()
            self.inst.components.pal_companion.owner = nil
            self.inst.components.pal_companion:Bind(nil)
            registry.IndexOwner(self.inst, nil)
            self.inst._pal_owner:set("")
        end)
    end
end
function PalUpkeep:OnRemoveFromEntity() if self.task ~= nil then self.task:Cancel() end end
return PalUpkeep
