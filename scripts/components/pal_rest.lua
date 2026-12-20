local access = require("palcraft/access")
local camp = require("palcraft/camp_state")
local PalRest = Class(function(self, inst)
    self.inst, self.spa, self.improved, self.sleepers = inst, false, false, {}
    inst:ListenForEvent("onbuilt", function(_, event) self.owner = event and event.builder and event.builder.userid end)
    self.task = inst:DoPeriodicTask(2, function()
        if not (inst.IsAsleep and inst:IsAsleep()) then self:Tick(2) end
    end)
    self._night = function() self:Tick(0) end
    inst:WatchWorldState("isnight", self._night)
end)
function PalRest:Quality()
    local workplace = self.inst.components.pal_workplace
    return self.spa and 75 or (self.improved or workplace and workplace.quality == 2) and 65 or 55
end
function PalRest:CanRest(pet)
    if not pet or not pet:IsValid() or not access.CanShare(self.inst, pet) then return false end
    if self.sleepers[pet] then return true end
    local count = 0
    for other in pairs(self.sleepers) do if other:IsValid() then count = count + 1 end end
    return count < (self.spa and 3 or 1)
end
function PalRest:Claim(pet)
    if not self:CanRest(pet) then return false end
    local entered = not self.sleepers[pet]
    if not self.sleepers[pet] then self.sleepers[pet] = { night = TheWorld.state.cycles or 0, progress = 0,
        phase = TheWorld.state.isnight and (TheWorld.state.timeinphase or 0) or 0, was_night = TheWorld.state.isnight == true } end
    local needs = pet.components.pal_sanity
    if needs then needs.sleeping = true end
    local worker = pet.components.pal_worker
    pet._pal_sleeping = not (worker and worker.virtual)
    local data = pet.components.pal_companion:GetRecord()
    self.resident_species = data and data.species
    camp.Refresh(self.inst)
    if entered and self.spa and not (worker and worker.virtual) then camp.Pulse(self.inst, "splash", pet, self.inst) end
    return true
end
function PalRest:Release(pet)
    self.sleepers[pet] = nil
    local w = pet.components.pal_worker
    if w and w.rest_target == self.inst then w.rest_target = nil end
    pet._pal_sleeping = nil
    if pet.components.pal_sanity then pet.components.pal_sanity.sleeping = false end
    camp.Refresh(self.inst)
end
function PalRest:Recover(pet,fraction)
    local sleep = self.sleepers[pet]
    if not sleep or fraction <= 0 then return end
    local baseinst = access.BaseFor(self.inst, self.owner)
    local bonus = baseinst and require("palcraft/pal_district").GetBonus(baseinst, "rest_recovery") or 0
    sleep.progress = sleep.progress + fraction
    pet.components.pal_companion:AddMood(self:Quality() * fraction * (1 + bonus))
    local health = pet.components.health
    health:DoDelta(health.maxhealth * 0.5 * fraction * (1 + bonus), true, "pal_rest")
    if bonus > 0 then pet._pal_storm_fright = nil end
end
function PalRest:Tick(dt)
    local state = TheWorld.state
    local night = state.isnight == true
    for pet, sleep in pairs(self.sleepers) do
        local virtual = pet.components.pal_worker and pet.components.pal_worker.virtual
        if not pet:IsValid() or pet.components.health:IsDead() or not virtual and pet:GetDistanceSqToInst(self.inst) > 5 ^ 2
            or pet.components.combat.target or not access.CanShare(self.inst, pet) then self:Release(pet)
        elseif not virtual then
            local phase = math.max(0, math.min(1, state.timeinphase or 0))
            local fraction
            if night then fraction = math.max(0, phase - (sleep.phase or 0)) sleep.phase = phase
            elseif sleep.was_night then fraction = math.max(0, 1 - (sleep.phase or 0))
            else fraction = self.spa and dt / 480 or 0 end
            self:Recover(pet,fraction)
            if not night and sleep.was_night then sleep.progress, sleep.phase = 0, 0 end
            sleep.was_night = night
        end
    end
end
function PalRest:OnSave() return { version = 4, owner = self.owner, improved = self.improved, resident_species = self.resident_species } end
function PalRest:OnLoad(saved)
    if saved and saved.version == 4 then self.owner, self.improved, self.resident_species = saved.owner, saved.improved == true, saved.resident_species end
end
function PalRest:OnRemoveFromEntity()
    self.inst:StopWatchingWorldState("isnight", self._night)
    if self.task then self.task:Cancel() self.task = nil end
    for pet in pairs(self.sleepers) do self:Release(pet) end
end
return PalRest
