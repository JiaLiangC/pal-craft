local tuning = require("palcraft/tuning")
local record = require("palcraft/record")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local cooldown = require("palcraft/cooldown")

local PalCompanion = Class(function(self, inst)
    self.inst = inst
    self.owner = nil
    self.tail = true
    self._assist = function(_, data)
        self:Assist(data ~= nil and (data.attacker or data.target) or nil)
    end
    self._attacked = function(_, data)
        require("palcraft/activity_log").Attacked(self.inst, data)
        self._retaliation = data ~= nil and data.attacker or nil
        self._retaliation_until = GetTime() + 10
        self:Assist(data ~= nil and data.attacker or nil)
    end
    self._removed = function()
        self:OnRemoveFromEntity()
    end
    inst:ListenForEvent("attacked", self._attacked)
    local function engaged() cooldown.Combat(self) end
    for _, event in ipairs({ "attacked", "doattack", "onattackother", "onmissother", "onareaattackother",
        "newcombattarget", "droppedtarget" }) do
        inst:ListenForEvent(event, engaged)
    end
    inst:ListenForEvent("onremove", self._removed)
    registry.Add(inst)
    self._poll = inst:DoPeriodicTask(tuning.OWNER_POLL_PERIOD, function()
        self:RefreshOwner()
        if self.owner and not inst.components.health:IsDead() then cooldown.Track(self) end
    end)
end)

function PalCompanion:GetOwnerPlayer()
    return self._player ~= nil and self._player:IsValid() and self._player or nil
end

function PalCompanion:Bind(player)
    local old = self._player
    if old ~= player then
        if old ~= nil then
            self.inst:RemoveEventCallback("attacked", self._assist, old)
            self.inst:RemoveEventCallback("onattackother", self._assist, old)
        end
        self._player = player
        if player ~= nil then
            self.inst:ListenForEvent("attacked", self._assist, player)
            self.inst:ListenForEvent("onattackother", self._assist, player)
        end
    end
    local follower = self.inst.components.follower
    local leader = follower.leader
    local worker = self.inst.components.pal_worker
    local followplayer = player
    if worker ~= nil and worker.standby then followplayer = nil end
    if leader ~= followplayer then
        if leader ~= nil and leader:IsValid() and leader.components.leader ~= nil then
            leader.components.leader:RemoveFollower(self.inst)
        else
            follower:SetLeader(nil)
        end
        if followplayer ~= nil and followplayer.components.leader ~= nil then
            followplayer.components.leader:AddFollower(self.inst)
        end
    end
end

function PalCompanion:RefreshOwner()
    if self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep.data.deserted then
        self:Bind(nil)
        self:UpdateAdventureAbilities()
        return
    end
    if self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity:IsShadow() then
        if self.inst.components.pal_worker ~= nil then self.inst.components.pal_worker:UpdateAura() end
        self:Bind(nil)
        self:UpdateAdventureAbilities()
        return
    end
    local player
    if not self.inst.components.health:IsDead() then
        for _, candidate in ipairs(AllPlayers) do
            if candidate.userid == self.owner and rules.AlivePlayer(candidate) then
                player = candidate
                break
            end
        end
    end
    self:Bind(player)
    if self.inst.components.pal_worker ~= nil then
        self.inst.components.pal_worker:FindBase()
        self.inst.components.pal_worker:FindThreat()
        self.inst.components.pal_worker:UpdateAura()
    end
    local combat = self.inst.components.combat
    if combat.target ~= nil and not rules.CanFight(self.inst, combat.target) then
        combat:SetTarget(nil)
    end
    self:UpdateAdventureAbilities()
end

function PalCompanion:UpdateAdventureAbilities()
    local ability = self.inst.pal_species ~= nil and self.inst.pal_species.ability or nil
    if ability == nil then return end
    local worker = self.inst.components.pal_worker
    local following = worker ~= nil and not worker.standby
        and (worker.followonly or worker.base == nil or not worker.base:IsValid())
    local player = self:GetOwnerPlayer()
    local needs = self.inst.components.pal_sanity
    local active = following and rules.AlivePlayer(player) and not self.inst.components.health:IsDead()
        and needs ~= nil and needs:CanAct() and needs.hunger >= 30 and not needs:IsShadow()
        and (self.inst.components.pal_upkeep == nil or not self.inst.components.pal_upkeep.data.deserted)
    local heater = self.inst.components.heater
    if heater ~= nil and ability.thermal ~= nil and (following or ability.thermal == "cold" or player == nil
        or (worker ~= nil and worker.standby)) then
        heater.heat = nil
        if following then worker.aura_active = false end
        if active and self.inst:GetDistanceSqToInst(player) <= 4 ^ 2 then
            local ambient = TheWorld.state.temperature or 20
            local temperature = player.components.temperature ~= nil and player.components.temperature:GetCurrent() or ambient
            local mode = ability.thermal
            if mode == "adaptive" then mode = temperature > 50 and "cold" or (temperature < 20 and "warm" or nil) end
            local upkeep = self.inst.components.pal_upkeep
            local efficiency = upkeep ~= nil and upkeep:Efficiency() or 1
            if mode ~= nil and efficiency > 0 then
                heater:SetThermics(mode == "warm", mode == "cold")
                heater.heat = mode == "warm" and ambient + math.max(0, 45 - ambient) * efficiency
                    or ambient - math.max(0, ambient - 15) * efficiency
                worker.aura_active = true
            end
        end
    end
    if active and ability.guard and require("palcraft/readiness").CanPatrol(self.inst)
        and self.inst:GetDistanceSqToInst(player) <= tuning.COMBAT_LEASH ^ 2 then
        local x, y, z = player.Transform:GetWorldPosition()
        local threats = TheSim:FindEntities(x, y, z, 12, { "_combat" }, { "INLIMBO", "player", "pal_companion" })
        for _, target in ipairs(threats) do
            if (target:HasTag("hostile") or (target.components.combat ~= nil and target.components.combat.target == player))
                and rules.CanFight(self.inst, target) then
                self:Assist(target)
                if (self.next_warning or 0) <= GetTime() then
                    self.next_warning = GetTime() + 20
                    if player.components.talker ~= nil then player.components.talker:Say("伙伴发现了附近的危险！") end
                end
                break
            end
        end
    end
end

function PalCompanion:Assist(target)
    if rules.CanFight(self.inst, target) then
        if self.inst.components.pal_worker ~= nil then
            self.inst.components.pal_worker:CancelJob("combat")
            self.inst.components.pal_worker:ExitRoutine()
        end
        self.inst.components.combat:SetTarget(target)
    end
end

local function applyTail(inst, tail)
    if inst.pal_species.short_build and inst.AnimState.SetBuild then
        inst.AnimState:SetBuild(tail and inst.pal_species.build or inst.pal_species.short_build)
    elseif not tail then
        inst.AnimState:Hide("tail")
    end
end

function PalCompanion:ApplyRecord(data)
    local clean = assert(record.Validate(data), "invalid companion record")
    self.owner = clean.owner
    registry.IndexOwner(self.inst, self.owner)
    if self.inst._pal_owner ~= nil then self.inst._pal_owner:set(self.owner) end
    self.tail = clean.tail
    applyTail(self.inst, self.tail)
    self.inst.components.health:SetPercent(clean.health)
    if self.inst.components.pal_genetics ~= nil then self.inst.components.pal_genetics:SetTraits(clean.traits) end
    if self.inst.components.pal_career ~= nil then self.inst.components.pal_career:Apply(clean.career) end
    if self.inst.components.pal_upkeep ~= nil then self.inst.components.pal_upkeep:Apply(clean.upkeep) end
    if self.inst.components.pal_sanity ~= nil then self.inst.components.pal_sanity:Apply(clean) end
    if self.inst.components.pal_bond ~= nil then self.inst.components.pal_bond:OnLoad(clean.bond) end
    self:RefreshOwner()
end

function PalCompanion:GetRecord(healthOverride)
    return record.Validate({
        version = 3,
        species = self.inst.pal_species ~= nil and self.inst.pal_species.id or "grassgekko",
        owner = self.owner,
        tail = self.tail,
        health = healthOverride or self.inst.components.health:GetPercent(),
        traits = self.inst.components.pal_genetics ~= nil and self.inst.components.pal_genetics.traits or {},
        hunger = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.hunger or 100,
        sanity = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.sanity or 100,
        breakdown = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.deadline ~= nil
            and math.max(0, self.inst.components.pal_sanity.deadline - GetTime()) or nil,
        strike = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.strike_until ~= nil
            and math.max(0, self.inst.components.pal_sanity.strike_until - GetTime()) or nil,
        overwork = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.overwork or 0,
        shadow_risk = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.shadow_risk or false,
        career = self.inst.components.pal_career ~= nil and self.inst.components.pal_career:GetData() or nil,
        upkeep = self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep:OnSave() or nil,
        bond = self.inst.components.pal_bond ~= nil and self.inst.components.pal_bond:OnSave() or nil,
    })
end

function PalCompanion:OnSave()
    local recall, combat = cooldown.SavePet(self)
    return { version = 1, owner = self.owner, tail = self.tail, recall_left = recall, combat_left = combat }
end

function PalCompanion:OnLoad(data)
    if data ~= nil and data.version == 1 then
        cooldown.LoadPet(self, data)
        self.owner = type(data.owner) == "string" and data.owner or nil
        registry.IndexOwner(self.inst, self.owner)
        if self.inst._pal_owner ~= nil then self.inst._pal_owner:set(self.owner or "") end
        self.tail = data.tail ~= false
        applyTail(self.inst, self.tail)
        self.inst:DoTaskInTime(0, function()
            registry.ReconcileFollowers(self.owner)
            self:RefreshOwner()
        end)
    end
end

function PalCompanion:OnRemoveFromEntity()
    if self.inst.components.pal_worker ~= nil then self.inst.components.pal_worker:CancelJob() end
    self:Bind(nil)
    registry.Remove(self.inst)
    if self._poll ~= nil then
        self._poll:Cancel()
        self._poll = nil
    end
end

return PalCompanion
