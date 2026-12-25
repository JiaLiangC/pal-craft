local logistics = require("palcraft/logistics")
local access = require("palcraft/access")
local items = require("palcraft/items")
local camp = require("palcraft/camp_state")
local function getSociety() return TheWorld.components.pal_society end
local function choices(parent)
    local result = {}
    for k, v in pairs(parent.abilities or {}) do
        local id = type(k) == "number" and (type(v) == "table" and v.id or v) or v and k
        if type(id) == "string" then result[#result + 1] = id end
    end
    table.sort(result)
    return result
end
local function frostpair(a, b)
    return a.species == "firehound" and b.species == "icehound" or a.species == "icehound" and b.species == "firehound"
end
local function inheritedAbility(species, parent, selected, previous)
    local allows = require("palcraft/pal_traits").AllowsAbility
    if selected and selected ~= previous and allows(species, selected) then return selected end
    for _, id in ipairs(choices(parent)) do
        if id ~= previous and allows(species, id) then return id end
    end
end
local PalNursery = Class(function(self, inst)
    self.inst, self.selection, self.authorizations = inst, {}, {}
    self.id = require("palcraft/career_data").ID("nursery")
    inst:ListenForEvent("onbuilt", function(_, event) self.owner = event and event.builder and event.builder.userid end)
    local function changed() if not self.busy then self:Refresh() end end
    inst:ListenForEvent("itemget", changed)
    inst:ListenForEvent("itemlose", changed)
end)
function PalNursery:Misses(owner)
    local s = getSociety()
    return s and s:MutationMisses(owner) or 0
end
local function readPair(self)
    if self.offspring then return nil, "孵化中，双亲和结果已经锁定" end
    local container = self.inst.components.container
    if container:GetItemInSlot(5) then return nil, "先领取幼崽球" end
    local first, second = container:GetItemInSlot(1), container:GetItemInSlot(2)
    local validation = logistics.Optional("record")
    local a = first and first.components.pal_capture and validation and validation.Validate(first.components.pal_capture.record)
    local b = second and second.components.pal_capture and validation and validation.Validate(second.components.pal_capture.record)
    if not a or not b or a.version ~= 4 or b.version ~= 4 or a.id == b.id then return nil, "放入两只不同的v4伙伴球" end
    local species = require("palcraft/species")
    local sa, sb = species.Get(a.species), species.Get(b.species)
    if not sa or not sb or sa.family ~= sb.family then return nil, "双亲需要同科" end
    local base = access.BaseFor(self.inst, self.owner)
    if not base or not access.CanUse(base, a.owner) or not access.CanUse(base, b.owner) then return nil, "双亲主人都需要本营地成员授权" end
    return a, b, sa.family, base.components.pal_base_terminal.id
end
local function readParents(self)
    local function blocked(text) return nil, nil, nil, nil, nil, text end
    local a, b, family, base = readPair(self)
    if not a then return blocked(b) end
    local container = self.inst.components.container
    local ingredient, catalyst = container:GetItemInSlot(3), container:GetItemInSlot(4)
    local advanced = ingredient and ingredient.prefab == "royal_jelly"
    if not ingredient or not advanced and ingredient.prefab ~= "honey" or logistics.Quantity(ingredient) < (advanced and 1 or 3) then return blocked("第3格放蜂蜜3份或蜂王浆1份") end
    local guaranteed = catalyst and catalyst.prefab == "opalpreciousgem" or false
    if guaranteed and (not advanced or not frostpair(a, b)) then return blocked("彩虹宝石只用于火冰犬高级孵化") end
    if family == "bird" and (not catalyst or catalyst.prefab ~= "tallbirdegg") then return blocked("鸟类需要高脚鸟蛋") end
    if family == "lavae" and (not catalyst or catalyst.prefab ~= "lavae_egg") then return blocked("火龙蝇需要龙蝇蛋") end
    if catalyst and not guaranteed and family ~= "bird" and family ~= "lavae" then return blocked("请取回不需要的催化物") end
    return a, b, family, advanced == true, guaranteed, nil, base
end

-- Compare business fields, not container events, inventory counts or UI request IDs.
local function planFor(self, a, b, advanced, base, catalyst)
    return { nest = self.id, base = base, parent1 = a.id, parent2 = b.id, owner1 = a.owner, owner2 = b.owner,
        recipient = self.recipient or a.owner, advanced = advanced, catalyst = catalyst,
        trait1 = self:Selected(a, 1), trait2 = advanced and self:Selected(b, 2) or nil }
end
local function samePlan(old, plan)
    if not old or not plan then return old == plan end
    for key, value in pairs(old) do if plan[key] ~= value then return false end end
    for key, value in pairs(plan) do if old[key] ~= value then return false end end
    return true
end
function PalNursery:SyncPlan(a, b, advanced, base)
    local old, plan = self.plan
    if a then
        local catalyst = self.inst.components.container:GetItemInSlot(4)
        if self.recipient ~= a.owner and self.recipient ~= b.owner then self.recipient = nil end
        plan = planFor(self, a, b, advanced, base, catalyst and catalyst.prefab)
    end
    if samePlan(old, plan) then return end
    self.plan, self.revision, self.authorizations = plan, (self.revision or 0) + 1, {}
end
function PalNursery:Parents()
    local a, b, family, advanced, guaranteed, reason, base = readParents(self)
    if not self.busy then self:SyncPlan(a, b, advanced, base) end
    return a, b, family, advanced, guaranteed, reason
end
function PalNursery:AuthorizeParent(player, slot, recipient)
    if self.offspring or self.busy or slot ~= 1 and slot ~= 2 or not player or player:GetDistanceSqToInst(self.inst) > 6 ^ 2 then return false end
    local a, b = self:Parents()
    if not a then return false end
    local parent = slot == 1 and a or b
    if player.userid ~= parent.owner or recipient ~= a.owner and recipient ~= b.owner then return false end
    if self.plan.recipient ~= recipient then
        self.recipient = recipient
        self:SyncPlan(a, b, self.plan.advanced, self.plan.base)
    end
    self.authorizations[slot] = self.revision
    return true
end
function PalNursery:Confirm(player, base, args)
    if self.busy or not player or player:GetDistanceSqToInst(self.inst) > 6 ^ 2 then return false, "BUSY_OR_TOO_FAR" end
    local a, b, _, advanced, rainbow = self:Parents()
    if not a or self.plan.base ~= base or args.plan ~= self.revision or a.id ~= args.parent1 or b.id ~= args.parent2
        or advanced ~= args.advanced or rainbow ~= args.rainbow or args.shared ~= (a.owner ~= b.owner) then
        return false, "孵化方案已变化，请刷新后重新确认。"
    end
    if player.userid ~= a.owner and player.userid ~= b.owner then return false, "PARENT_OWNER_REQUIRED" end
    local changes = {}
    for slot, parent in ipairs({ a, b }) do
        local trait = args["trait" .. slot]
        if trait then
            if slot == 2 and not advanced or parent.owner ~= player.userid then return false, "PARENT_OWNER_REQUIRED" end
            for _, id in ipairs(choices(parent)) do
                if trait == id then changes[slot] = { id = parent.id, ability = trait } break end
            end
            if not changes[slot] then return false, "特性已变化，请重新选择。" end
        end
    end
    for slot, choice in pairs(changes) do self.selection[slot] = choice end
    self.recipient = a.owner
    self:SyncPlan(a, b, advanced, base)
    for slot, parent in ipairs({ a, b }) do
        if parent.owner == player.userid then self.authorizations[slot] = self.revision end
    end
    if not self.authorizations[1] or not self.authorizations[2] then
        self:Refresh()
        return true, "已确认当前方案，等待另一位主人确认。"
    end
    return self:Begin(player)
end
function PalNursery:CycleParent(player, slot)
    if self.busy then return false end
    local a, b, _, advanced = self:Parents()
    if not a or slot ~= 1 and slot ~= 2 or slot == 2 and not advanced or not player or player:GetDistanceSqToInst(self.inst) > 6 ^ 2 then return false end
    local parent = slot == 1 and a or b
    if parent.owner ~= player.userid then return false end
    local all, index = choices(parent), 1
    local current = self:Selected(parent, slot)
    for i, id in ipairs(all) do if current == id then index = i % #all + 1 break end end
    if not all[index] then return false end
    self.selection[slot] = { id = parent.id, ability = all[index] }
    self:Refresh()
    return true
end
function PalNursery:Selected(parent, slot)
    local all = choices(parent)
    local selection = self.selection[slot]
    for _, id in ipairs(all) do if selection and selection.id == parent.id and selection.ability == id then return id end end
    return all[1]
end
function PalNursery:Refresh()
    local a, b, _, advanced, _, reason = self:Parents()
    local inst = self.inst
    if inst._pal_ready then inst._pal_ready:set(a ~= nil and not self.offspring) end
    if inst._pal_nursery_hint then inst._pal_nursery_hint:set(reason or "双人联姻需双方确认幼崽归属") end
    if inst._pal_parent_owner then inst._pal_parent_owner:set(a and a.owner or "") end
    if inst._pal_trait_mask then inst._pal_trait_mask:set(a and (advanced and 3 or 1) or 0) end
    if inst._pal_inheritance then
        local first, second = a and self.plan and self.plan.trait1, a and self.plan and self.plan.trait2
        inst._pal_inheritance:set((first or "") .. (second and " / " .. second or ""))
    end
    if inst._pal_misses then inst._pal_misses:set(a and self:Misses(self.recipient or a.owner) or 0) end
    camp.Refresh(inst)
end
local function approved(self, plan)
    return plan.owner1 == plan.owner2 or self.authorizations[1] == self.revision and self.authorizations[2] == self.revision
end
local function stillAuthorized(self, player, plan, container, left, right)
    if not self.inst:IsValid() or self.inst.components.pal_nursery ~= self or self.inst.components.container ~= container
        or not player:IsValid() or player:GetDistanceSqToInst(self.inst) > 6 ^ 2
        or player.userid ~= plan.owner1 and player.userid ~= plan.owner2
        or container:GetItemInSlot(1) ~= left or container:GetItemInSlot(2) ~= right
        or self.plan ~= plan or not approved(self, plan) then return false end
    -- Item loss callbacks have run; slots 3/4 may now be empty because we hold the payment.
    local a, b, _, base = readPair(self)
    local ingredient, catalyst = container:GetItemInSlot(3), container:GetItemInSlot(4)
    return a and (not ingredient or ingredient.prefab == (plan.advanced and "royal_jelly" or "honey"))
        and (not catalyst or catalyst.prefab == plan.catalyst)
        and samePlan(plan, planFor(self, a, b, plan.advanced, base, plan.catalyst))
end
local function detached(item)
    return item and item:IsValid() and item.components.inventoryitem and not item.components.inventoryitem.owner
end

-- The second slot can move during the first itemlose. Never follow an item
-- into its new owner's inventory, even when undoing an earlier withdrawal.
local function takePayment(inst, container, plan, escrow)
    local source = { inst = inst, component = container }
    local function quote(slot, prefab, amount)
        local item = container:GetItemInSlot(slot)
        return { slot = slot, original = item, prefab = prefab, amount = amount, count = logistics.Quantity(item) }
    end
    local payment = { quote(3, plan.advanced and "royal_jelly" or "honey", plan.advanced and 1 or 3) }
    if plan.catalyst then payment[2] = quote(4, plan.catalyst, 1) end
    for _, row in ipairs(payment) do
        local item = row.original
        if not inst:IsValid() or inst.components.container ~= container or not item or not item:IsValid()
            or container:GetItemInSlot(row.slot) ~= item or item.prefab ~= row.prefab
            or not item.components.inventoryitem or item.components.inventoryitem.owner ~= inst or logistics.Quantity(item) ~= row.count
            or row.count < row.amount then return false end
        local ok, part = pcall(items.DetachFrom, container, item, row.amount)
        if not ok or not detached(part) then return false end
        escrow[#escrow + 1] = { source = source, item = part }
    end
    for i, row in ipairs(payment) do
        local part = escrow[i].item
        if not detached(part) or part.prefab ~= row.prefab or logistics.Quantity(part) ~= row.amount then return false end
        if part ~= row.original and (container:GetItemInSlot(row.slot) ~= row.original
            or logistics.Quantity(row.original) ~= row.count - row.amount) then return false end
    end
    return true
end

function PalNursery:Begin(player)
    if self.busy or self.offspring or not player or player:GetDistanceSqToInst(self.inst) > 6 ^ 2 then return false, "BUSY_OR_TOO_FAR" end
    local a, b, _, advanced, guaranteed, reason = self:Parents()
    if not a then return false, reason end
    if player.userid ~= a.owner and player.userid ~= b.owner then return false, "NO_PERMISSION" end
    local plan, recipient = self.plan, self.plan.recipient
    if not approved(self, plan) then return false, "BOTH_OWNERS_MUST_CONFIRM" end
    local society = getSociety()
    if not society then return false, "WORLD_NOT_READY" end
    self.busy = true
    local container = self.inst.components.container
    local left, right = container:GetItemInSlot(1), container:GetItemInSlot(2)
    local escrow = {}
    local function abort(reason)
        local ok, err = pcall(function()
            for _, row in ipairs(escrow) do
                if detached(row.item) then logistics.Rollback({ row }) end
            end
        end)
        self.busy, self.plan, self.authorizations = nil, nil, {}
        if not ok then error(err, 0) end
        if self.inst:IsValid() and self.inst.components.pal_nursery == self
            and self.inst.components.container == container then self:Refresh() end
        return false, reason
    end
    if not takePayment(self.inst, container, plan, escrow)
        or not stillAuthorized(self, player, plan, container, left, right) then return abort("MATERIALS_CHANGED") end
    local species_id = math.random() < 0.5 and a.species or b.species
    local mutation = advanced and frostpair(a, b)
    if mutation and (guaranteed or self:Misses(recipient) >= 9 or math.random() < 0.1) then species_id = "frostfirehound" end
    local abilities = {}
    -- The species roll can make a selected parent's combat trait unusable.
    -- Filter only new offspring; locked eggs and old records retain their traits.
    local first = inheritedAbility(species_id, a, plan.trait1)
        or inheritedAbility(species_id, b, plan.trait2) or "swift_foot"
    local second = advanced and inheritedAbility(species_id, b, plan.trait2, first)
    if first then abilities[#abilities + 1] = first end
    if second and second ~= first then abilities[#abilities + 1] = second end
    local inherited, skillpool = nil, {}
    for _, parent in ipairs({ a, b }) do
        for k, v in pairs(parent.learned_skills or {}) do
            local id = type(k) == "number" and v or v and k
            if type(id) == "string" then skillpool[id] = true end
        end
        for _, id in ipairs(parent.skills or {}) do skillpool[id] = true end
    end
    local skillids = {}
    for id in pairs(skillpool) do skillids[#skillids + 1] = id end
    table.sort(skillids)
    local offspring = require("palcraft/record").New(species_id, recipient, { origin = "born", roll = {
        shiny = math.random() < (a.shiny and b.shiny and 0.10 or (a.shiny or b.shiny) and 0.05 or 1 / 200),
        nature = math.random() < 0.5 and a.nature or b.nature, abilities = abilities } })
    if offspring then require("palcraft/flowers").Inherit(offspring, a, b) end
    local skills = require("palcraft/pal_skills")
    if offspring and #skillids > 0 then
        for _, id in ipairs(skillids) do
            if skills.Learn(offspring, id) then
                inherited = id
                break
            end
        end
    end
    offspring = require("palcraft/record").Validate(offspring)
    if not offspring then return abort("INVALID_OFFSPRING") end
    self.offspring, self.parents_locked, self.inherited_skill = offspring, { a.id, b.id }, inherited
    society.breeding_locks[self.id] = { offspring = logistics.Copy(offspring), parents = self.parents_locked }
    container:Close() container.canbeopened = false
    logistics.ConsumeEscrow(escrow)
    if mutation then society:RecordMutation(recipient, species_id == "frostfirehound") end
    self.busy = nil
    local duration = advanced and require("palcraft/tuning").INCUBATION_ADVANCED_TIME or require("palcraft/tuning").INCUBATION_BASIC_TIME
    self._camp_finish_silent = nil
    self:Schedule(duration, duration)
    self:Refresh()
    return true
end
function PalNursery:Schedule(remaining, duration, silent)
    if self.task then self.task:Cancel() end
    if silent ~= nil then self._camp_finish_silent = silent end
    self.duration, self.endtime = duration or self.duration or 480, GetTime() + remaining
    self.task = self.inst:DoTaskInTime(remaining, function() self:Finish() end)
    if not self.progress_task then self.progress_task = self.inst:DoPeriodicTask(5, function()
        if self.endtime and self.inst._pal_progress then self.inst._pal_progress:set(math.max(1, math.min(99, math.floor(100 * (1 - (self.endtime - GetTime()) / self.duration))))) end
    end) end
end
function PalNursery:Finish()
    if not self.offspring or self.busy then return false end
    self.busy = true
    local sphere = SpawnPrefab("pc_pal_sphere")
    if not sphere or not sphere.components.pal_capture then
        if sphere then sphere:Remove() end
        self.busy = nil self:Schedule(10) return false
    end
    sphere.components.pal_capture:SetRecord(logistics.Copy(self.offspring))
    if not sphere.components.pal_capture.record then sphere:Remove() self.busy = nil self:Schedule(10) return false end
    local container = self.inst.components.container
    self.inst._pal_insertoutput = true
    local stored = container:GiveItem(sphere, 5)
    self.inst._pal_insertoutput = nil
    if not stored and sphere:IsValid() then items.Drop(sphere, self.inst) end
    require("palcraft/pal_world_loop").RememberCompanion(self.offspring)
    local society = getSociety()
    if society then society.breeding_locks[self.id] = nil end
    self.offspring, self.parents_locked, self.endtime, self.busy = nil, nil, nil, nil
    self.authorizations, self.selection, self.recipient = {}, {}, nil
    container.canbeopened = true
    if self.inst._pal_progress then self.inst._pal_progress:set(100) end
    self:Refresh()
    if not self._camp_finish_silent then camp.Pulse(self.inst, "hatch") end
    self._camp_finish_silent = nil
    if self.task then self.task:Cancel() self.task = nil end
    if self.progress_task then self.progress_task:Cancel() self.progress_task = nil end
    return true
end
function PalNursery:OnSave()
    return { version = 4, id = self.id, owner = self.owner, offspring = logistics.Copy(self.offspring), parents_locked = self.parents_locked,
        selection = self.selection, revision = self.revision, recipient = self.recipient, inherited_skill = self.inherited_skill,
        remaining = self.endtime and math.max(0, self.endtime - GetTime()), duration = self.duration }
end
function PalNursery:OnLoad(saved)
    if not saved or saved.version ~= 4 then return end
    self.id, self.owner, self.offspring = saved.id or self.id, saved.owner, saved.offspring
    -- Approvals belong to the live plan. Never upgrade legacy slot-only consent.
    self.selection, self.recipient = saved.selection or {}, saved.recipient
    self.plan, self.revision, self.authorizations = nil, tonumber(saved.revision) or 0, {}
    self.parents_locked, self.inherited_skill = saved.parents_locked, saved.inherited_skill
    self.inst:DoTaskInTime(0, function()
        if self.offspring then
            local remaining = math.max(0, tonumber(saved.remaining) or 480)
            self.inst.components.container.canbeopened = false self:Schedule(remaining, saved.duration, remaining <= 0)
        end
        self:Refresh()
    end)
end
function PalNursery:OnRemoveFromEntity()
    if self.task then self.task:Cancel() end
    if self.progress_task then self.progress_task:Cancel() end
    if self.offspring then
        local s = getSociety()
        if s then s.breeding_locks[self.id] = { offspring = logistics.Copy(self.offspring), parents = self.parents_locked,
            orphaned = true, remaining = self.endtime and math.max(0, self.endtime - GetTime()) or 480, duration = self.duration or 480 } end
        self.offspring = nil
    end
end
function PalNursery:RecoverLocked(player, lockid)
    local society = getSociety()
    local lock = society and society.breeding_locks[lockid]
    if self.offspring or self.busy or not lock or not lock.orphaned or lock.offspring.owner ~= (player and player.userid)
        or player:GetDistanceSqToInst(self.inst) > 6 ^ 2 then return false end
    local base = access.BaseFor(self.inst, player.userid)
    if not base or not access.CanUse(base, self.owner) then return false end
    self.offspring, self.parents_locked = logistics.Copy(lock.offspring), logistics.Copy(lock.parents)
    society.breeding_locks[lockid] = nil
    lock.orphaned = false society.breeding_locks[self.id] = lock
    self.inst.components.container.canbeopened = false
    self:Schedule(lock.remaining or 480, lock.duration or 480, (lock.remaining or 480) <= 0)
    self:Refresh()
    return true
end
return PalNursery
