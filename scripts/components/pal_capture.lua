local tuning = require("palcraft/tuning")
local record = require("palcraft/record")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local strings = require("palcraft/strings")
local species = require("palcraft/species")
local economy = require("palcraft/economy")
local network = require("palcraft/network")

local recall = require("palcraft/recall")
local cooldown = require("palcraft/cooldown")
local careers = require("palcraft/career_data")

local PalCapture = Class(function(self, inst)
    self.inst = inst
    self.record = nil
end)

local function validBinding(binding)
    return type(binding) == "table" and careers.ValidID(binding.id) and careers.ValidID(binding.shell_id)
        and species.Get(binding.species) ~= nil and type(binding.owner) == "string" and #binding.owner > 0 and #binding.owner <= 128
        and type(binding.nickname) == "string" and #binding.nickname > 0 and #binding.nickname <= 64
end

function PalCapture:Matches(profile, owner)
    local link = self.binding
    return link and profile and link.owner == owner and profile.id == link.id and profile.shell_id == link.shell_id
end

local function awaitingRevival(link)
    local society = TheWorld.components and TheWorld.components.pal_society
    local entry = society and society.revivals and society.revivals[link.id]
    return entry and entry.record.owner == link.owner
end

function PalCapture:RefreshBinding()
    local link = self.binding
    if not link then return end
    local pet = registry.Pal(link.id)
    local state = "已放出"
    if pet then
        local c = pet.components
        if self:Matches(c.pal_career.profile, c.pal_companion.owner) then
            link.nickname = c.pal_career:Name()
            state = careers.Status[c.pal_career.status] or state
        else
            state = "已失效"
        end
    elseif awaitingRevival(link) then state = "待复活" end
    self.inst._pal_label:set(link.nickname .. " · " .. state)
end

-- A deployed ball keeps only an identity and a revocable key, never a second spawnable record.
function PalCapture:SetRecord(data, binding)
    if self._sync then self._sync:Cancel() self._sync = nil end
    self.binding = data == nil and validBinding(binding) and binding or nil
    self.record = data
    self.inst._pal_filled:set(data ~= nil)
    if self.inst._pal_bound then self.inst._pal_bound:set(self.binding and self.binding.id or "") end
    if self.inst._pal_species ~= nil then
        self.inst._pal_species:set(self.binding and self.binding.species or (type(data) == "table" and type(data.species) == "string" and data.species or ""))
    end
    if self.inst.UpdatePalShell ~= nil then self.inst:UpdatePalShell(data) end
    if self.binding and self.inst._pal_label then
        self:RefreshBinding()
        self._sync = self.inst:DoPeriodicTask(3, function() self:RefreshBinding() end)
    end
end

function PalCapture:Fail(doer, reason)
    strings.Say(doer, reason)
    return false
end

function PalCapture:IsHeldBy(doer)
    return rules.AlivePlayer(doer) and doer.components.inventory ~= nil
        and self.inst.components.inventoryitem:GetGrandOwner() == doer
end

function PalCapture:Throw(doer, target, approved)
    if self.record ~= nil or self._flight ~= nil or not self:IsHeldBy(doer) then
        return self:Fail(doer, "INVALID")
    end
    local ok, reason = rules.Target(doer, target)
    if not ok then
        return self:Fail(doer, reason)
    end
    if doer:GetDistanceSqToInst(target) > tuning.THROW_RANGE ^ 2 then
        return self:Fail(doer, "TOO_FAR")
    end
    local x, y, z = doer.Transform:GetWorldPosition()
    if not rules.SafeGround(x, y, z) then
        return self:Fail(doer, "UNSAFE")
    end
    local deserter = target.components.pal_upkeep ~= nil and target.components.pal_upkeep.data.deserted
    local wild = target.components.pal_companion == nil or deserter
    local profile = target.components.pal_career and target.components.pal_career.profile
    if self.binding and (wild or not self:Matches(profile, doer.userid)) then
        return self:Fail(doer, "WRONG_SPHERE")
    end
    local replace = not wild and not self.binding and profile and profile.shell_id ~= nil
    local loads, manifest = 0, ""
    if not wild then
        local blocked = cooldown.RecallReason(target.components.pal_companion)
        if blocked then return cooldown.Notify(doer, blocked) end
        if replace and require("palcraft/sphere_bag").Find(doer, function(item)
            local capture = item.components.pal_capture
            return capture and capture:Matches(profile, doer.userid)
        end) then return self:Fail(doer, "HAS_SPHERE") end
        loads, manifest = recall.Manifest(target)
    end
    if (loads > 0 or replace) and approved ~= manifest then
        recall.Ask(doer, target, self, loads, manifest, replace)
        return true
    end
    local kind = deserter and target.pal_species or (wild and species.FromWild(target.prefab) or nil)
    if kind ~= nil and math.min(kind.tier, 2) > (self.inst.pal_ball_tier or 1) then
        return self:Fail(doer, "BALL_TIER")
    end
    local sanity = doer.components.sanity
    if wild and (sanity == nil or sanity.current < tuning.CAPTURE_SANITY_COST) then
        return self:Fail(doer, "LOW_SANITY")
    end
    local owner = self.inst.components.inventoryitem.owner
    local bag = owner and owner.prefab == "pc_sphere_bag" and owner.components.container or nil
    local slot = bag and bag:GetItemSlot(self.inst)
    local source = bag or doer.components.inventory
    if source:RemoveItem(self.inst, true) ~= self.inst then
        return self:Fail(doer, "INVALID")
    end
    self._flight = { doer = doer, target = target, origin = { x = x, z = z }, manifest = manifest,
        shell_id = profile and profile.shell_id, wild = wild, bag = bag and owner, slot = slot }
    self.inst._pal_inflight:set(true)
    self.inst.components.inventoryitem.canbepickedup = false
    self.inst.Transform:SetPosition(x, 0, z)
    if wild then
        sanity:DoDelta(-tuning.CAPTURE_SANITY_COST)
    end
    self._timeout = self.inst:DoTaskInTime(tuning.FLIGHT_TIMEOUT, function()
        self:Land(true)
    end)
    self.inst.components.complexprojectile:Launch(target:GetPosition(), doer)
    return true
end

function PalCapture:Land(timedout)
    local flight = self._flight
    if flight == nil then
        return
    end
    -- Consume the flight before touching either entity: duplicate callbacks are harmless.
    self._flight = nil
    if self._timeout ~= nil then
        self._timeout:Cancel()
        self._timeout = nil
    end
    self.inst.components.complexprojectile:Cancel()
    self.inst._pal_inflight:set(false)
    self.inst.components.inventoryitem.canbepickedup = true

    local doer, target = flight.doer, flight.target
    local valid = not timedout and rules.Target(doer, target)
    if valid and self.inst:GetDistanceSqToInst(target) <= tuning.HIT_RADIUS ^ 2 then
        local companion = target.components.pal_companion
        local deserter = target.components.pal_upkeep ~= nil and target.components.pal_upkeep.data.deserted
        local chance = companion ~= nil and not deserter and 1 or record.Chance(
            target.components.health:GetPercent(), rules.StatusMultiplier(target),
            tuning.CAPTURE_BASE * (self.inst.pal_ball_multiplier or 1), tuning.CAPTURE_CAP)
        local blocked = companion and not deserter and cooldown.RecallReason(companion)
        local profile = target.components.pal_career and target.components.pal_career.profile
        if flight.wild ~= (companion == nil or deserter)
            or flight.shell_id ~= (profile and profile.shell_id)
            or (self.binding and not self:Matches(profile, doer.userid)) then
            strings.Say(doer, "WRONG_SPHERE")
        elseif blocked then
            cooldown.Notify(doer, blocked)
        elseif companion ~= nil and not deserter and select(2, recall.Manifest(target)) ~= flight.manifest then
            strings.Say(doer, "CARGO_CHANGED")
        elseif math.random() < chance then
            local data
            if deserter then data = target.components.pal_upkeep:CaptureRecord(doer.userid)
            elseif companion ~= nil then data = companion:GetRecord()
            else data = record.Snapshot(target, doer.userid) end
            if data ~= nil then
                if data.career then data.career.shell_id = nil end
                if companion and not deserter then data.release_at = GetTime() + cooldown.AFTER_RECALL end
                self:SetRecord(data)
                if target.components.inventory ~= nil then target.components.inventory:DropEverything() end
                if target.components.container ~= nil then target.components.container:DropEverything() end
                target:Remove()
                strings.Say(doer, companion ~= nil and not deserter and "RECALLED" or "CAPTURED")
                if (companion == nil or deserter) and network.NotifyCapture ~= nil then
                    require("palcraft/guidance").Show(doer, "capture")
                    network.NotifyCapture(doer, data.species, data.career and data.career.nickname or "", data.traits or {})
                end
            else
                strings.Say(doer, "BAD_RECORD")
            end
        else
            strings.Say(doer, "ESCAPED")
        end
    else
        strings.Say(doer, "MISSED")
    end

    local x, _, z = self.inst.Transform:GetWorldPosition()
    if not rules.SafeGround(x, 0, z) then
        x, z = flight.origin.x, flight.origin.z
    end
    self.inst.Transform:SetPosition(x, 0, z)
    if rules.AlivePlayer(doer) and doer.components.inventory ~= nil
        and self.inst:GetDistanceSqToInst(doer) <= (tuning.THROW_RANGE + 4) ^ 2 then
        local bag = flight.bag
        if bag and bag:IsValid() and bag.components.container and bag.components.inventoryitem:GetGrandOwner() == doer
            and bag.components.container:GiveItem(self.inst, flight.slot, nil, false) then return end
        doer.components.inventory:GiveItem(self.inst, nil, Vector3(x, 0, z))
    end
end

function PalCapture:Release(doer)
    if self._busy or self._flight ~= nil or not self:IsHeldBy(doer) then
        return self:Fail(doer, "INVALID")
    end
    local link = self.binding
    if link then
        if link.owner ~= doer.userid then return self:Fail(doer, "NOT_OWNER") end
        local target = registry.Pal(link.id)
        if not target then return self:Fail(doer, awaitingRevival(link) and "PAL_LOST" or "PAL_AWAY") end
        if not self:Matches(target.components.pal_career.profile, target.components.pal_companion.owner) then
            return self:Fail(doer, "WRONG_SPHERE")
        end
        return self:Throw(doer, target)
    end
    local data = record.Validate(self.record)
    if data == nil then
        return self:Fail(doer, "BAD_RECORD")
    end
    if data.owner ~= doer.userid then
        return self:Fail(doer, "NOT_OWNER")
    end
    if data.career and registry.Pal(data.career.id) then return self:Fail(doer, "PAL_ACTIVE") end
    local blocked = cooldown.ReleaseReason(data)
    if blocked then return cooldown.Notify(doer, blocked) end
    if registry.Count(data.owner) >= tuning.COMPANION_LIMIT then
        return self:Fail(doer, "LIMIT")
    end
    local x, y, z = doer.Transform:GetWorldPosition()
    if not rules.SafeGround(x, y, z) then
        return self:Fail(doer, "UNSAFE")
    end
    local position
    for i = 0, 7 do
        local angle = i * math.pi / 4
        local px, pz = x + 2 * math.cos(angle), z + 2 * math.sin(angle)
        if rules.SafeGround(px, 0, pz) then
            position = { x = px, z = pz }
            break
        end
    end
    if position == nil then
        return self:Fail(doer, "UNSAFE")
    end

    local base = require("palcraft/access").BaseFor(doer, data.owner)
    if base == nil and registry.CountFollowing(data.owner) >= registry.FollowerLimit(data.owner) then
        return self:Fail(doer, "FOLLOWER_LIMIT")
    end
    local cost, reason = economy.PrepareRelease(doer, data, base or doer)
    if cost == nil then
        if reason == "LICENSE_COST" and doer.components.talker then
            local balance = require("palcraft/balance")
            doer.components.talker:Say("首次放出" .. species.Get(data.species).name .. "需要" ..
                balance.CostText(balance.Species(data.species).license) .. "。材料备齐后右键球。")
            return false
        end
        return self:Fail(doer, reason)
    end

    self._busy = true
    local pet, failure
    local ok, err = pcall(function()
        pet = SpawnPrefab(species.Get(data.species).prefab)
        if pet == nil or pet.components.pal_companion == nil then
            error("companion prefab unavailable")
        end
        pet.Transform:SetPosition(position.x, 0, position.z)
        pet.components.pal_worker.standby = true
        pet.components.pal_companion:ApplyRecord(data)
        local worker = pet.components.pal_worker
        local assigned, placement_reason
        if base ~= nil then assigned, placement_reason = worker:SetFollowOnly(false, base) end
        if not assigned then assigned, placement_reason = worker:SetFollowOnly(true) end
        if not assigned then failure = placement_reason error("companion deployment unavailable") end
        pet.components.pal_companion:RefreshOwner()
        if not economy.SpendExplicit(data.owner, cost, base or doer) then error("release supplies changed") end
        if pet.components.pal_upkeep ~= nil then pet.components.pal_upkeep.data.licensed = data.owner end
    end)
    if not ok then
        print("[Pal-Craft] Could not release companion: " .. tostring(err))
        if pet ~= nil and pet:IsValid() then
            pet:Remove()
        end
        self._busy = nil
        return self:Fail(doer, failure or "SPAWN_FAILED")
    end
    pet.components.pal_companion.recall_after = GetTime() + cooldown.AFTER_RELEASE
    local profile = pet.components.pal_career and pet.components.pal_career.profile
    if profile then
        profile.shell_id = careers.ID("sphere")
        self:SetRecord(nil, { id = profile.id, shell_id = profile.shell_id, nickname = profile.nickname,
            owner = data.owner, species = data.species })
    else
        self:SetRecord(nil)
    end
    self._busy = nil
    strings.Say(doer, pet.components.pal_worker.followonly and "RELEASED" or "STATIONED")
    require("palcraft/guidance").Show(doer, "release")
    return true
end

function PalCapture:OnSave()
    return {
        record = cooldown.SaveRecord(self.record),
        binding = self.binding,
        landing = self._flight ~= nil and self._flight.origin or nil,
    }
end

function PalCapture:OnLoad(data)
    if data == nil then
        return
    end
    -- Keep incompatible records intact for a future migration; never spawn arbitrary prefabs.
    self:SetRecord(cooldown.LoadRecord(data.record), data.binding)
    local landing = data.landing
    if type(landing) == "table" and type(landing.x) == "number" and type(landing.z) == "number"
        and rules.SafeGround(landing.x, 0, landing.z) then
        self.inst:DoTaskInTime(0, function()
            self.inst.Transform:SetPosition(landing.x, 0, landing.z)
        end)
    end
end

function PalCapture:OnRemoveFromEntity()
    if self._sync then self._sync:Cancel() end
    if self._timeout ~= nil then
        self._timeout:Cancel()
    end
end

return PalCapture
