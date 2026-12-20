local tuning = require("palcraft/tuning")
local record = require("palcraft/record")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local species = require("palcraft/species")
local gear = require("palcraft/pal_gear")
local recall = require("palcraft/recall")
local cooldown = require("palcraft/cooldown")
local PalCapture = Class(function(self, inst) self.inst = inst end)
PalCapture.Spheres = tuning.SPHERES
local function tell(doer, reason)
    if doer and doer.components and doer.components.talker then doer.components.talker:Say(reason) end
    return false, reason
end
local function master() return not TheWorld or TheWorld.ismastersim ~= false end
local function profile(pet)
    local c = pet.components
    local g = c.pal_genetics
    return g and { id = g.id, shell_id = g.career.shell_id }
end
local function validBinding(link)
    return type(link) == "table" and record.ValidID(link.id) and record.ValidID(link.shell_id)
        and species.Get(link.species) ~= nil and type(link.owner) == "string" and #link.owner > 0 and #link.owner <= 128
        and type(link.nickname) == "string" and #link.nickname <= 64
end
local function awaitingRevival(link)
    local society = TheWorld.components and TheWorld.components.pal_society
    local entry = society and society.revivals and society.revivals[link.id]
    return entry and entry.record.owner == link.owner
end
function PalCapture:Matches(saved, owner)
    local link = self.binding
    return link and saved and link.owner == owner and saved.id == link.id and saved.shell_id == link.shell_id
end
function PalCapture:RefreshBinding()
    local link = self.binding
    if not link then return end
    local pet = registry.Pal(link.id)
    local label = "已放出"
    if pet and not self:Matches(profile(pet), pet.components.pal_companion.owner) then label = "已失效"
    elseif not pet and awaitingRevival(link) then label = "待复活" end
    if self.inst._pal_label then self.inst._pal_label:set(link.nickname .. " · " .. label) end
end
function PalCapture:SetRecord(data, binding)
    if data ~= nil then
        data = record.Validate(data)
        if not data then return false, "RECORD" end
    elseif binding ~= nil and not validBinding(binding) then return false, "BINDING" end
    if binding then binding = { id = binding.id, shell_id = binding.shell_id, species = binding.species, owner = binding.owner, nickname = binding.nickname } end
    if self._sync then self._sync:Cancel() self._sync = nil end
    self.record, self.binding = data, data == nil and binding or nil
    if self.inst._pal_filled then self.inst._pal_filled:set(data ~= nil) end
    if self.inst._pal_bound then self.inst._pal_bound:set(self.binding and self.binding.id or "") end
    if self.inst._pal_species then self.inst._pal_species:set(data and data.species or (binding and binding.species or "")) end
    if self.inst.UpdatePalShell then self.inst:UpdatePalShell(data) end
    if self.binding then
        self:RefreshBinding()
        self._sync = self.inst:DoPeriodicTask(3, function() self:RefreshBinding() end)
    end
    return true
end
function PalCapture:Fail(doer, reason) return tell(doer, reason) end
function PalCapture:IsHeldBy(doer)
    return rules.AlivePlayer(doer) and doer.components.inventory and self.inst.components.inventoryitem
        and self.inst.components.inventoryitem:GetGrandOwner() == doer
end
function PalCapture:CanCaptureKind(kind, doer)
    local d = tuning.SPHERES[self.inst.prefab]
    if not d or not kind then return false, "无法使用此球。" end
    local progress = gear.ProgressFor(doer)
    local ok = gear.Meets(progress, d.bosses_all)
    if not ok then return false, "需先击败对应终局首领。" end
    if kind.sphere and self.inst.prefab ~= kind.sphere then return false, "该物种需要对应阵营球。" end
    return true
end
function PalCapture:CaptureMultiplier(target, kind)
    local d = tuning.SPHERES[self.inst.prefab]
    local ctx = require("palcraft/ecology").Context(target)
    local hunger = target.components.hunger
    local bait = target.pal_fed == true or target.pal_tame == true or target:HasTag("eating") or target:HasTag("domesticated")
        or target.sg and target.sg:HasStateTag("eating") or hunger and hunger:GetPercent() >= 0.95
    local heavy = ({ beefalo = true, rocky = true, rook = true, tallbird = true, leif = true })[kind.id]
    local condition = d.condition
    local active = condition == "bait" and bait or condition == "night" and (ctx.night or ctx.dusk or ctx.cave)
        or condition == "heavy" and heavy or condition == "shadow" and (kind.faction == "shadow" or ctx.cave and kind.element == "dark")
        or condition == "lunar" and (kind.faction == "lunar" or ctx.moonisland)
    local multiplier = active and d.multiplier or 1
    if require("palcraft/pal_combat").IsWet(target) then multiplier = multiplier * 1.2 end
    if target.pal_fed then multiplier = multiplier * 1.2 end
    return multiplier
end
local function manifestApproved(self, doer, target, approved, replace)
    local loads, manifest = recall.Manifest(target)
    if (loads > 0 or replace) and approved ~= manifest then
        if recall.Ask then recall.Ask(doer, target, self, loads, manifest, replace) end
        return false, "先确认卸货或空球补绑。"
    end
    return true, manifest
end
function PalCapture:Recall(doer, target, approved)
    if not master() or self._busy or self._flight or self.record or not self:IsHeldBy(doer) then return false, "INVALID" end
    local ok, reason = rules.Target(doer, target)
    if not ok then return self:Fail(doer, reason) end
    local c = target.components
    if not c.pal_companion or c.pal_companion.owner ~= doer.userid or doer:GetDistanceSqToInst(target) > tuning.THROW_RANGE ^ 2 then return false, "OWNER_OR_RANGE" end
    local p = profile(target)
    if self.binding and not self:Matches(p, doer.userid) then return false, "WRONG_SPHERE" end
    local blocked = cooldown.RecallReason(c.pal_companion)
    if blocked then return tell(doer, blocked) end
    local replacing = self.binding == nil and p and p.shell_id ~= nil
    if replacing and require("palcraft/sphere_bag").Find(doer, function(item)
        return item.components.pal_capture:Matches(p, doer.userid)
    end) then return false, "HAS_SPHERE" end
    local accepted, manifest = manifestApproved(self, doer, target, approved, replacing)
    if not accepted then return false, manifest end
    local data = record.FromInst(target)
    if not data then return false, "RECORD" end
    data.release_at = GetTime() + cooldown.AFTER_RECALL
    self._busy = true
    if not self:SetRecord(data) then self._busy = nil return false, "RECORD" end
    if c.inventory then c.inventory:DropEverything() end
    if c.container then c.container:DropEverything() end
    target:Remove()
    self._busy = nil
    return true
end
function PalCapture:Throw(doer, target, approved)
    if not master() or self._busy or self.record or self._flight or not self:IsHeldBy(doer) then return false, "INVALID" end
    local ok, reason = rules.Target(doer, target)
    if not ok then return self:Fail(doer, reason) end
    if target.components.pal_companion then return self:Recall(doer, target, approved) end
    if self.binding then return false, "BOUND" end
    if doer:GetDistanceSqToInst(target) > tuning.THROW_RANGE ^ 2 or target._pal_capture_lock then return false, "RANGE_OR_BUSY" end
    local kind = species.FromWild(target.prefab, target)
    local eligible, why = self:CanCaptureKind(kind, doer)
    if not eligible then return tell(doer, why) end
    local sanity = doer.components.sanity
    if not sanity or sanity.current < tuning.CAPTURE_SANITY_COST then return false, "LOW_SANITY" end
    local x, y, z = doer.Transform:GetWorldPosition()
    if not rules.SafeGround(x, y, z) then return false, "UNSAFE" end
    local source_owner = self.inst.components.inventoryitem.owner
    local bag = source_owner and source_owner.prefab == "pc_sphere_bag" and source_owner.components.container
    local slot = bag and bag:GetItemSlot(self.inst)
    local source = bag or doer.components.inventory
    if source:RemoveItem(self.inst, true) ~= self.inst then return false, "ITEM" end
    target._pal_capture_lock = self.inst
    target._pal_wild_roll = target._pal_wild_roll or require("palcraft/pal_traits").RollWild(kind.id, require("palcraft/ecology").Context(target))
    self._flight = { doer = doer, target = target, kind = kind.id, origin = { x = x, z = z }, bag = bag and source_owner, slot = slot }
    sanity:DoDelta(-tuning.CAPTURE_SANITY_COST)
    if self.inst._pal_inflight then self.inst._pal_inflight:set(true) end
    self.inst.components.inventoryitem.canbepickedup = false
    self.inst.Transform:SetPosition(x, 0, z)
    self._timeout = self.inst:DoTaskInTime(tuning.FLIGHT_TIMEOUT, function() self:Land(true) end)
    self.inst.components.complexprojectile:Launch(target:GetPosition(), doer)
    return true
end
function PalCapture:Land(timedout)
    local flight = self._flight
    if not flight then return end
    self._flight = nil
    if self._timeout then self._timeout:Cancel() self._timeout = nil end
    self.inst.components.complexprojectile:Cancel()
    if self.inst._pal_inflight then self.inst._pal_inflight:set(false) end
    self.inst.components.inventoryitem.canbepickedup = true
    local doer, target = flight.doer, flight.target
    local valid = not timedout and rules.Target(doer, target)
    if valid and self.inst:GetDistanceSqToInst(target) <= tuning.HIT_RADIUS ^ 2 and target._pal_capture_lock == self.inst then
        local kind = species.FromWild(target.prefab, target)
        local eligible = self:CanCaptureKind(kind, doer)
        if eligible and kind.id == flight.kind and not target.components.pal_companion then
            local chance = record.Chance(target.components.health:GetPercent(), rules.StatusMultiplier(target),
                tuning.CAPTURE_BASE * self:CaptureMultiplier(target, kind), tuning.CAPTURE_CAP)
            if math.random() < chance then
                local data = record.Snapshot(target, doer.userid)
                if data and self:SetRecord(data) then
                    if target.components.inventory then target.components.inventory:DropEverything() end
                    if target.components.container then target.components.container:DropEverything() end
                    if target.Transform and SpawnPrefab and TheWorld and TheWorld.ismastersim then
                        pcall(require("palcraft/motion_effects").PlayRitual, target, "capture")
                    end
                    target:Remove()
                    require("palcraft/pal_world_loop").RememberCompanion(data)
                    local network = require("palcraft/network")
                    if network.Reply then network.Reply(doer, { version = 4, request_id = 0, ok = true, captured = data }) end
                    self.inst:PushEvent("pal_captured", { owner = doer, record = data, duration = 1.5 })
                end
            else tell(doer, "这次挣脱了。") end
        end
    end
    if target and target:IsValid() and target._pal_capture_lock == self.inst then target._pal_capture_lock = nil end
    local x, _, z = self.inst.Transform:GetWorldPosition()
    if not rules.SafeGround(x, 0, z) then x, z = flight.origin.x, flight.origin.z end
    self.inst.Transform:SetPosition(x, 0, z)
    if rules.AlivePlayer(doer) and self.inst:GetDistanceSqToInst(doer) <= (tuning.THROW_RANGE + 4) ^ 2 then
        local bag = flight.bag
        if bag and bag:IsValid() and bag.components.container and bag.components.inventoryitem:GetGrandOwner() == doer
            and bag.components.container:GiveItem(self.inst, flight.slot, nil, false) then return end
        doer.components.inventory:GiveItem(self.inst, nil, Vector3(x, 0, z))
    end
end
function PalCapture:Adopt(doer, target, food)
    if not master() or self._busy or self.record or self.binding or self._flight or not self:IsHeldBy(doer) then return false, "INVALID" end
    local valid = rules.Target(doer, target)
    if not valid or target.components.pal_companion or not target:HasTag("pal_wanderer") or target._pal_capture_lock
        or doer:GetDistanceSqToInst(target) > tuning.THROW_RANGE ^ 2
        or target.pal_adoption_owner and target.pal_adoption_owner ~= doer.userid then return false, "WANDERER" end
    local kind = species.FromWild(target.prefab, target)
    local allowed, reason = self:CanCaptureKind(kind, doer)
    if not allowed then return false, reason end
    if food then
        if not food:IsValid() or not food.components.inventoryitem or food.components.inventoryitem:GetGrandOwner() ~= doer
            or not (food:HasTag("preparedfood") or food.prefab:find("cooked", 1, true)) then return false, "HOT_MEAL" end
    elseif target.pal_camp_visit ~= true then return false, "HOT_MEAL_OR_VISIT" end
    local data = record.Snapshot(target, doer.userid)
    if not data then return false, "RECORD" end
    data.career.origin = "adopted"
    self._busy = true
    local meal = food and require("palcraft/items").TakeOne(food)
    if food and not meal then self._busy = nil return false, "ITEM" end
    if not self:SetRecord(data) then
        if meal then doer.components.inventory:GiveItem(meal) end
        self._busy = nil
        return false, "RECORD"
    end
    if meal then meal:Remove() end
    if target.components.inventory then target.components.inventory:DropEverything() end
    if target.components.container then target.components.container:DropEverything() end
    if target.Transform and SpawnPrefab and TheWorld and TheWorld.ismastersim then
        pcall(require("palcraft/motion_effects").PlayRitual, target, "capture")
    end
    target:Remove()
    require("palcraft/pal_world_loop").RememberCompanion(data)
    self._busy = nil
    self.inst:PushEvent("pal_adopted", { owner = doer, record = data })
    return true
end
PalCapture.CapturePeacefully = PalCapture.Adopt
function PalCapture:Release(doer)
    if not master() or self._busy or self._flight or not self:IsHeldBy(doer) then return false, "INVALID" end
    if self.binding then
        if self.binding.owner ~= doer.userid then return false, "OWNER" end
        local pet = registry.Pal(self.binding.id)
        if not pet then return false, awaitingRevival(self.binding) and "REVIVAL" or "AWAY" end
        return self:Recall(doer, pet)
    end
    local data = record.Validate(self.record)
    if not data or data.owner ~= doer.userid then return false, "RECORD_OR_OWNER" end
    if registry.Pal(data.id) then return false, "PAL_ACTIVE" end
    if cooldown.ReleaseReason(data) then return tell(doer, cooldown.ReleaseReason(data)) end
    if registry.Count(data.owner) >= tuning.COMPANION_LIMIT then return false, "LIMIT" end
    local base = require("palcraft/access").BaseFor(doer, data.owner)
    if not base and registry.CountFollowing(data.owner) >= registry.FollowerLimit(data.owner) then return false, "FOLLOWER_LIMIT" end
    local x, y, z = doer.Transform:GetWorldPosition()
    if not rules.SafeGround(x, y, z) then return false, "UNSAFE" end
    local pos
    for i = 0, 7 do
        local px, pz = x + 2 * math.cos(i * math.pi / 4), z + 2 * math.sin(i * math.pi / 4)
        if rules.SafeGround(px, y, pz) then pos = { x = px, z = pz } break end
    end
    if not pos then return false, "UNSAFE" end
    self._busy = true
    local pet, failure
    local ok = pcall(function()
        pet = SpawnPrefab(species.Get(data.species).prefab)
        if not pet or not pet.components.pal_companion then error("companion unavailable") end
        pet.Transform:SetPosition(pos.x, 0, pos.z)
        local worker = pet.components.pal_worker
        worker.standby = true
        if not pet.components.pal_companion:ApplyRecord(data) then error("invalid record") end
        local placed
        if base then placed, failure = worker:SetFollowOnly(false, base) end
        if not placed then placed, failure = worker:SetFollowOnly(true) end
        if not placed then error("placement unavailable") end
        pet.components.pal_companion:RefreshOwner()
        pet.components.pal_companion.recall_after = GetTime() + cooldown.AFTER_RELEASE
        local p = { shell_id = require("palcraft/career_data").ID("sphere") }
        pet.components.pal_genetics.career.shell_id = p.shell_id
        if not self:SetRecord(nil, { id = data.id, shell_id = p.shell_id, nickname = data.nickname, owner = data.owner, species = data.species }) then error("binding unavailable") end
    end)
    if not ok then
        if pet and pet:IsValid() then pet:Remove() end
        self:SetRecord(data)
        self._busy = nil
        return false, failure or "SPAWN"
    end
    self._busy = nil
    if pet.Transform and SpawnPrefab and TheWorld and TheWorld.ismastersim then
        pcall(require("palcraft/motion_effects").PlayRitual, pet, "release")
    end
    return true
end
function PalCapture.PreviewEvolution(doer, target, item)
    if not master() or not rules.AlivePlayer(doer) or not target or not target:IsValid() or not target.components.pal_bond
        or not target.components.pal_bond:CanManage(doer) or not item or not item:IsValid()
        or not item.components.inventoryitem or item.components.inventoryitem:GetGrandOwner() ~= doer then return nil, "OWNER_OR_ITEM" end
    local growth = require("palcraft/pal_growth")
    local ctx = growth.Context(target, item)
    ctx.inventory = doer.components.inventory
    local forms = {}
    for _, f in ipairs(target.pal_species.forms) do
        ctx.form_id = f.id
        if growth.CanEvolve(target, ctx) then forms[#forms + 1] = { id = f.id, name = f.name, faction = f.faction, role = f.role } end
    end
    local ascensions = {}
    for _, affinity in ipairs({ "shadow", "lunar" }) do
        if growth.CanAscend(target, affinity, ctx) then ascensions[#ascensions + 1] = affinity end
    end
    return { forms = forms, ascensions = ascensions, catalyst = item.prefab, scale = 1.12, duration = 1.5 }
end
function PalCapture.UseItemOn(doer, target, item, form_id)
    if not master() or not rules.AlivePlayer(doer) or not target or not target:IsValid() or not target.components.pal_bond
        or not target.components.pal_bond:CanManage(doer) or not item or not item:IsValid()
        or not item.components.inventoryitem or item.components.inventoryitem:GetGrandOwner() ~= doer then return false, "OWNER_OR_ITEM" end
    local skills = require("palcraft/pal_skills")
    if gear.Gear[item.prefab] then return target.components.pal_bond:Equip(doer, item.prefab, item) end
    if skills.ItemBook(item) then return target.components.pal_bond:Study(doer, item) end
    local growth = require("palcraft/pal_growth")
    if not ({ redgem = true, bluegem = true, purplegem = true, royal_jelly = true, gears = true, marble = true,
        moonrocknugget = true, horrorfuel = true, purebrilliance = true, dreadstone = true, voidcloth = true, moonglass_charged = true })[item.prefab] then return false, "CATALYST" end
    if not form_id then return false, "PREVIEW_REQUIRED" end
    local ctx = growth.Context(target, item)
    ctx.inventory = doer.components.inventory
    local s = target.components.pal_genetics.growth
    if s.stage == "evolved" or s.stage == "ascended" then
        local affinity = form_id == "shadow" and "shadow" or form_id == "lunar" and "lunar"
        if not affinity then return false, "AFFINITY" end
        target.pal_evolution_context = ctx
        local ok, why = growth.Ascend(target, affinity)
        target.pal_evolution_context = nil
        return ok, why
    end
    return growth.Evolve(target, form_id, ctx)
end
function PalCapture:OnSave()
    return { version = 4, record = cooldown.SaveRecord(self.record), binding = self.binding,
        landing = self._flight and self._flight.origin or nil }
end
function PalCapture:OnLoad(saved)
    if type(saved) ~= "table" or saved.version ~= 4 then return end
    self:SetRecord(cooldown.LoadRecord(saved.record), saved.binding)
    if self.record then require("palcraft/pal_world_loop").RememberCompanion(self.record) end
    local p = saved.landing
    if type(p) == "table" and type(p.x) == "number" and type(p.z) == "number" and p.x == p.x and p.z == p.z
        and rules.SafeGround(p.x, 0, p.z) then self.inst:DoTaskInTime(0, function() self.inst.Transform:SetPosition(p.x, 0, p.z) end) end
end
function PalCapture:OnRemoveFromEntity()
    if self._sync then self._sync:Cancel() end
    if self._timeout then self._timeout:Cancel() end
    local target = self._flight and self._flight.target
    if target and target:IsValid() and target._pal_capture_lock == self.inst then target._pal_capture_lock = nil end
end
return PalCapture
