local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local cooldown = require("palcraft/cooldown")
local PalCompanion = Class(function(self, inst)
    self.inst = inst
    registry.Add(inst)
    self._assist = function(_, event)
        local target = event and (event.attacker or event.target)
        if target then target._pal_last_player = self.owner self:Assist(target) end
    end
    inst:ListenForEvent("attacked", function(_, event)
        self._retaliation = event and event.attacker
        self._retaliation_until = GetTime() + 10
        self:Assist(self._retaliation)
        cooldown.Combat(self)
    end)
    inst:ListenForEvent("onattackother", function(_, event)
        local target = event and event.target
        if target then self.inst._pal_boss_target = target end
        cooldown.Combat(self)
    end)
    inst:ListenForEvent("killed", function(_, event)
        require("palcraft/pal_world_loop").ObserveBossDeath(event and event.victim, inst)
    end)
    inst:ListenForEvent("pal_skill_used", function(_, event)
        if event then require("palcraft/field_skills").OnSkillExecuted(inst, event.skill_id, event.target) end
    end)
    inst:ListenForEvent("death", function()
        local society = TheWorld.components.pal_society
        if society then require("palcraft/revival").Remember(society, inst) end
        local gear = logistics.Optional("pal_gear")
        if gear and gear.Unequip then
            local dropped = gear.Unequip(inst)
            if type(dropped) == "table" and dropped.components then require("palcraft/items").Drop(dropped, inst) end
        end
        if inst.components.pal_worker then inst.components.pal_worker:CancelJob("fallen") end
        self:Bind(nil)
    end)
    inst:ListenForEvent("onremove", function() self:OnRemoveFromEntity() end)
    self._poll = inst:DoPeriodicTask(2, function()
        if not (inst.IsAsleep and inst:IsAsleep()) then self:RefreshOwner() self:UpdateAdventureAbilities() end
    end)
end)
function PalCompanion:GetOwnerPlayer()
    return self._player and self._player:IsValid() and self._player or nil
end
function PalCompanion:Bind(player)
    if self._player ~= player then
        if self._player then
            self.inst:RemoveEventCallback("attacked", self._assist, self._player)
            self.inst:RemoveEventCallback("onattackother", self._assist, self._player)
        end
        self._player = player
        if player then
            self.inst:ListenForEvent("attacked", self._assist, player)
            self.inst:ListenForEvent("onattackother", self._assist, player)
        end
    end
    local worker, follower = self.inst.components.pal_worker, self.inst.components.follower
    local leader = player
    if worker and (worker.standby or worker.base and not worker.followonly) then leader = nil end
    if follower and follower.leader ~= leader then
        if follower.leader and follower.leader:IsValid() and follower.leader.components.leader then follower.leader.components.leader:RemoveFollower(self.inst)
        else follower:SetLeader(nil) end
        if leader and leader.components.leader then leader.components.leader:AddFollower(self.inst) end
    end
end
function PalCompanion:RefreshOwner()
    local player
    if self.owner and self.inst.components.health and not self.inst.components.health:IsDead() then
        for _, candidate in ipairs(AllPlayers or {}) do
            if candidate.userid == self.owner and candidate:IsValid() and not candidate:HasTag("playerghost") then player = candidate break end
        end
    end
    self:Bind(player)
    local worker = self.inst.components.pal_worker
    if worker then worker:FindBase() worker:FindThreat() end
end
function PalCompanion:Assist(target)
    local worker, combat = self.inst.components.pal_worker, self.inst.components.combat
    if not worker or not combat or not target or not target:IsValid() then return false end
    if worker.scavenge then worker:Retreat(target) return false end
    if self.inst.pal_species and self.inst.pal_species.role == "life" then return false end
    if not require("palcraft/rules").CanFight(self.inst, target) then return false end
    if worker.base and not worker.rift_guard and not worker.followonly then return false end
    worker:CancelJob("combat") worker:ExitRoutine()
    self.inst._pal_boss_target = target
    combat:SetTarget(target)
    return true
end
function PalCompanion:UpdateAdventureAbilities()
    local worker, player = self.inst.components.pal_worker, self:GetOwnerPlayer()
    local active = player and worker and not worker.standby and (worker.followonly or not worker.base)
        and not self.inst.components.health:IsDead() and self.inst:GetDistanceSqToInst(player) <= 16 ^ 2
    local id = self._record and self._record.species or self.inst.pal_species and self.inst.pal_species.id
    if id == "moonmoth" or id == "lunar_moth" then
        if self.inst.Light then self.inst.Light:Enable(active == true) end
        self.inst._pal_dispels_shadow_fog = active == true
        if active then self.inst:PushEvent("pal_disperse_shadow_fog", { radius = 12 }) end
    end
    local ability = self.inst.pal_species and self.inst.pal_species.ability
    local heater = self.inst.components.heater
    if heater and ability and ability.thermal then
        heater.heat = nil
        if active and self.inst:GetDistanceSqToInst(player) <= 4 ^ 2 then
            local ambient = TheWorld.state.temperature or 20
            local mode = ability.thermal
            if mode == "adaptive" then mode = ambient > 35 and "cold" or "warm" end
            heater:SetThermics(mode == "warm", mode == "cold")
            heater.heat = mode == "warm" and math.max(ambient, 45) or math.min(ambient, 15)
        end
    end
end

function PalCompanion:ApplyRecord(data)
    if type(data) ~= "table" or data.version ~= 4 then return false, "RECORD_V4_REQUIRED" end
    local validator = logistics.Optional("record")
    local clean = validator and validator.Validate and validator.Validate(logistics.Copy(data))
    if not clean or clean.version ~= 4 then return false, "INVALID_RECORD" end
    self._record, self.owner = logistics.Copy(clean), clean.owner
    registry.IndexOwner(self.inst, self.owner)
    registry.IndexCareer(self.inst, clean.id)
    local c = self.inst.components
    if self.inst._pal_owner then self.inst._pal_owner:set(self.owner) end
    if self.inst._pal_level then self.inst._pal_level:set(clean.level) end
    if self.inst._pal_shiny then self.inst._pal_shiny:set(clean.shiny == true) end
    if c.health then c.health:SetPercent(clean.health) end
    if c.pal_sanity then
        c.pal_sanity.hunger, c.pal_sanity.mood = clean.hunger, clean.mood
        if c.pal_sanity.Sync then c.pal_sanity:Sync() end
    end
    if c.pal_bond and c.pal_bond.OnLoad and type(clean.bond) == "table" then c.pal_bond:OnLoad(logistics.Copy(clean.bond)) end
    if c.pal_career and c.pal_career.Apply and type(clean.career) == "table" then c.pal_career:Apply(logistics.Copy(clean.career)) end
    local stats = logistics.Optional("pal_growth")
    if stats and stats.GetStats then
        local values = stats.GetStats(self.inst)
        if values then
            if c.health and values.health and values.health > 0 then c.health:SetMaxHealth(values.health) c.health:SetPercent(clean.health) end
            if c.combat and values.damage then c.combat:SetDefaultDamage(values.damage) end
        end
    end
    require("palcraft/field_skills").Tick(self.inst, true, self:GetOwnerPlayer())
    self.inst:PushEvent("pal_record_applied", { record = logistics.Copy(clean) })
    require("palcraft/pal_world_loop").MarkSpeciesSeen(self.owner, clean.species)
    return true
end
function PalCompanion:GetRecord(health_override)
    if not self._record then return nil end
    local saved, c = logistics.Copy(self._record), self.inst.components
    saved.version, saved.owner = 4, self.owner
    saved.health = health_override or (c.health and math.max(0.001, c.health:GetPercent()) or saved.health)
    if c.pal_sanity then saved.hunger, saved.mood = c.pal_sanity.hunger or saved.hunger, c.pal_sanity.mood or saved.mood end
    if c.pal_bond and c.pal_bond.OnSave then saved.bond = logistics.Copy(c.pal_bond:OnSave()) end
    if c.pal_career and c.pal_career.GetData then saved.career = logistics.Copy(c.pal_career:GetData()) end
    return saved
end
function PalCompanion:AddMood(amount)
    if not self._record then return end
    local needs = self.inst.components.pal_sanity
    local mood = needs and needs.mood or self._record.mood
    mood = math.max(0, math.min(100, (mood or 100) + amount))
    self._record.mood = mood
    if needs then needs.mood = mood if needs.Sync then needs:Sync() end end
end
function PalCompanion:AddBond(kind, amount)
    if not self._record then return false end
    local today = TheWorld.state.cycles or 0
    self._record.bond = self._record.bond or { trust = 25 }
    local b = self._record.bond
    local daily = self._bond_daily
    if not daily or daily.day ~= today then daily = { day = today, fed = 0, petted = 0 } self._bond_daily = daily end
    local key, cap = kind == "feed" and "fed" or "petted", kind == "feed" and 6 or 3
    if kind == "feed" or kind == "pet" then amount = math.min(amount, math.max(0, cap - (daily[key] or 0))) daily[key] = (daily[key] or 0) + amount end
    b.trust = math.max(0, math.min(100, (b.trust or 25) + amount))
    local bond = self.inst.components.pal_bond
    if bond and bond.OnLoad then bond:OnLoad(logistics.Copy(b)) end
    return amount > 0
end
function PalCompanion:OnSave()
    local recall, combat = cooldown.SavePet(self)
    return { version = 4, record = self:GetRecord(), recall_left = recall, combat_left = combat, bond_daily = self._bond_daily }
end
function PalCompanion:OnLoad(saved)
    if not saved or saved.version ~= 4 or not saved.record then return end
    self._bond_daily = type(saved.bond_daily) == "table" and saved.bond_daily or nil
    self.inst:DoTaskInTime(0, function()
        if self:ApplyRecord(saved.record) then cooldown.LoadPet(self, saved) self:RefreshOwner() end
    end)
end
function PalCompanion:OnRemoveFromEntity()
    if self.removed then return end
    self.removed = true
    if self.inst.components.pal_worker then self.inst.components.pal_worker:CancelJob() end
    self:Bind(nil) registry.Remove(self.inst)
    if self._poll then self._poll:Cancel() self._poll = nil end
end
return PalCompanion
