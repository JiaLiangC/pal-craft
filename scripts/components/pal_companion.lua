local tuning = require("palcraft/tuning")
local record = require("palcraft/record")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")

local PalCompanion = Class(function(self, inst)
    self.inst = inst
    self.owner = nil
    self.tail = true
    self._assist = function(_, data)
        self:Assist(data ~= nil and (data.attacker or data.target) or nil)
    end
    self._attacked = function(_, data)
        self:Assist(data ~= nil and data.attacker or nil)
    end
    self._removed = function()
        self:OnRemoveFromEntity()
    end
    inst:ListenForEvent("attacked", self._attacked)
    inst:ListenForEvent("onremove", self._removed)
    registry.Add(inst)
    self._poll = inst:DoPeriodicTask(tuning.OWNER_POLL_PERIOD, function()
        self:RefreshOwner()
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
    if leader ~= player then
        if leader ~= nil and leader:IsValid() and leader.components.leader ~= nil then
            leader.components.leader:RemoveFollower(self.inst)
        else
            follower:SetLeader(nil)
        end
        if player ~= nil and player.components.leader ~= nil then
            player.components.leader:AddFollower(self.inst)
        end
    end
end

function PalCompanion:RefreshOwner()
    if self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep.data.deserted then self:Bind(nil) return end
    if self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity:IsShadow() then
        if self.inst.components.pal_worker ~= nil then self.inst.components.pal_worker:UpdateAura() end
        self:Bind(nil)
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

function PalCompanion:ApplyRecord(data)
    local clean = assert(record.Validate(data), "invalid companion record")
    self.owner = clean.owner
    registry.IndexOwner(self.inst, self.owner)
    if self.inst._pal_owner ~= nil then self.inst._pal_owner:set(self.owner) end
    self.tail = clean.tail
    if not self.tail then
        self.inst.AnimState:Hide("tail")
    end
    self.inst.components.health:SetPercent(clean.health)
    if self.inst.components.pal_genetics ~= nil then self.inst.components.pal_genetics:SetTraits(clean.traits) end
    if self.inst.components.pal_career ~= nil then self.inst.components.pal_career:Apply(clean.career) end
    if self.inst.components.pal_upkeep ~= nil then self.inst.components.pal_upkeep:Apply(clean.upkeep) end
    if self.inst.components.pal_sanity ~= nil then self.inst.components.pal_sanity:Apply(clean) end
    self:RefreshOwner()
end

function PalCompanion:GetRecord()
    return record.Validate({
        version = 3,
        species = self.inst.pal_species ~= nil and self.inst.pal_species.id or "grassgekko",
        owner = self.owner,
        tail = self.tail,
        health = self.inst.components.health:GetPercent(),
        traits = self.inst.components.pal_genetics ~= nil and self.inst.components.pal_genetics.traits or {},
        hunger = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.hunger or 100,
        sanity = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.sanity or 100,
        breakdown = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.deadline ~= nil
            and math.max(0, self.inst.components.pal_sanity.deadline - GetTime()) or nil,
        strike = self.inst.components.pal_sanity ~= nil and self.inst.components.pal_sanity.strike_until ~= nil
            and math.max(0, self.inst.components.pal_sanity.strike_until - GetTime()) or nil,
        career = self.inst.components.pal_career ~= nil and self.inst.components.pal_career:GetData() or nil,
        upkeep = self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep:OnSave() or nil,
    })
end

function PalCompanion:OnSave()
    return { version = 1, owner = self.owner, tail = self.tail }
end

function PalCompanion:OnLoad(data)
    if data ~= nil and data.version == 1 then
        self.owner = type(data.owner) == "string" and data.owner or nil
        registry.IndexOwner(self.inst, self.owner)
        if self.inst._pal_owner ~= nil then self.inst._pal_owner:set(self.owner or "") end
        self.tail = data.tail ~= false
        if not self.tail then
            self.inst.AnimState:Hide("tail")
        end
        self.inst:DoTaskInTime(0, function()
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
