local data = require("palcraft/bond_data")
local gear = require("palcraft/pal_gear")
local growth = require("palcraft/pal_growth")
local calendar = require("palcraft/calendar")
local rules = require("palcraft/rules")
local logistics = require("palcraft/logistics")
local access = require("palcraft/access")
local items = require("palcraft/items")
local PalBond = Class(function(self, inst)
    self.inst, self.value = inst, 25
    self.task = inst:DoPeriodicTask(5, function() self:Tick(5) end)
end)
function PalBond:Set(value)
    local clean = data.Clean(value)
    if not clean then return false, "BOND" end
    local previous = data.Tier(self.value)
    self.value = clean
    local g = self.inst.components.pal_genetics
    if g then g.bond = clean end
    if self.inst._pal_bond then self.inst._pal_bond:set(math.floor(clean)) end
    if data.Tier(clean) > previous then self.inst:PushEvent("pal_bond_milestone", { tier = data.Tier(clean) }) end
    return true
end
function PalBond:Add(amount) return self:Set(math.max(0, math.min(100, self.value + amount))) end
function PalBond:RemembersPreferences() return self.value >= 40 end
function PalBond:CanBondEvolve() return self.value >= 75 end
function PalBond:CanCommemorate() return self.value >= 90 end
function PalBond:Sync()
    self:Set(self.value)
    local g = self.inst.components.pal_genetics
    if g then g:RefreshStats() end
end
function PalBond:Tick(dt)
    local c = self.inst.components
    if self.invalid or not c.health or c.health:IsDead() or self.inst:IsAsleep() then return end
    local owner = c.pal_companion and c.pal_companion:GetOwnerPlayer()
    local needs = c.pal_sanity
    if owner and rules.AlivePlayer(owner) and self.inst:GetDistanceSqToInst(owner) <= 12 ^ 2
        and needs and needs.hunger >= 50 and needs.mood >= 50 then self:Add(5 * calendar.ToDays(dt)) end
    local worker = c.pal_worker
    if worker and (worker.working or (c.combat and c.combat.target)) then growth.AddXp(self.inst, 45 * calendar.ToDays(dt), "time") end
end
function PalBond:OnMeal(favorite)
    self:Add(favorite and 3 or 1)
    if favorite then
        local g = self.inst.components.pal_genetics
        if g then g.career.meal_day = TheWorld.state.cycles or 0 end
    end
end
function PalBond:WorkMultiplier() return growth.GetStats(self.inst).work end
function PalBond:StrainMultiplier() return gear.GetModifiers(self.inst).mood_drain end
function PalBond:CanManage(player, base)
    local c = self.inst.components
    return not self.invalid and rules.AlivePlayer(player) and player.components.inventory ~= nil
        and c.pal_companion and c.pal_companion.owner == player.userid and not c.health:IsDead()
        and (self.inst:GetDistanceSqToInst(player) <= 8 ^ 2 or base and c.pal_worker
            and c.pal_worker.base == base.inst and not c.pal_worker.followonly
            and require("palcraft/logistics").CanManage(base, player)
            and self.inst:GetDistanceSqToInst(base.inst) <= base.radius ^ 2)
end
function PalBond.AllowsGearBox(player, base, box)
    return logistics.CanManage(base, player) and logistics.IsWarehouse(box)
        and not box:HasTag("burnt") and logistics.ID(box) ~= nil
        and access.Owner(box) == player.userid and logistics.AllowsWithdrawal(base, box)
end
local function findItem(player, id)
    local inv = player.components.inventory
    local active = inv:GetActiveItem()
    if active and active.prefab == id then return active end
    for _, item in pairs(inv.itemslots) do if item.prefab == id then return item end end
    local bag = inv:GetOverflowContainer()
    for _, item in pairs(bag and bag.slots or {}) do if item.prefab == id then return item end end
end
local function give(item, player, pet)
    item.Transform:SetPosition((player or pet).Transform:GetWorldPosition())
    if player and player.components.inventory then player.components.inventory:GiveItem(item) end
end
-- Learn and replace as a single transaction. Both physical book types use
-- the same owner, progression and inventory checks as their preview.
function PalBond:Study(player, item, base, slot, preset)
    local skills = require("palcraft/pal_skills")
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if self.busy or not self:CanManage(player, base) or not item or not item:IsValid()
        or not item.components.inventoryitem or item.components.inventoryitem:GetGrandOwner() ~= player then
        return false, "OWNER_OR_ITEM"
    end
    local pet, book = self.inst, skills.ItemBook(item)
    if not book then return false, "BOOK" end
    local g, current = pet.components.pal_genetics, skills.ActivePreset(pet)
    if preset and preset ~= current then return false, "BUSY" end
    local slots, previous = g.skills, slot and g.skills[slot]
    local inv = player.components.inventory
    local source = item.components.inventoryitem.owner == player and inv or inv:GetOverflowContainer()
    local origin = source and source.GetItemSlot and source:GetItemSlot(item)
    local active = inv:GetActiveItem() == item
    local one
    local function unchanged()
        return pet:IsValid() and self:CanManage(player, base) and pet.components.pal_genetics == g
            and (not slot or g.skills == slots and skills.ActivePreset(pet) == current)
    end
    local function consume()
        if not unchanged() or slot and slots[slot] ~= book.skill or not one:IsValid()
            or one.components.inventoryitem.owner or skills.ItemBook(one) ~= book then return false end
        -- An onremove listener may throw before or after the actual removal.
        pcall(one.Remove, one)
        return not one:IsValid()
    end
    self.busy = true
    local ran, ok, why = pcall(function()
        local allowed, reason = skills.CanRead(pet, item)
        if not allowed then return false, reason end
        if slot ~= nil then
            allowed, reason = skills.CanPlaceSkill(pet, slot, book.skill)
            if not allowed then return false, reason end
        end
        one = require("palcraft/items").TakeOne(item)
        if not one or not one:IsValid() or one.components.inventoryitem.owner or skills.ItemBook(one) ~= book then
            return false, "ITEM"
        end
        if not unchanged() or slot and slots[slot] ~= previous then return false, "BUSY" end
        allowed, reason = skills.CanRead(pet, one)
        if not allowed then return false, reason end
        return skills.Learn(pet, book.skill, slot, consume)
    end)
    -- Both shipped books are single entities. An itemlose callback can throw
    -- after detaching the original but before TakeOne returns it.
    if not ran or not ok then
        local refund = type(one) == "table" and one.components and one or item
        local function detached()
            return refund:IsValid() and refund.components.inventoryitem and not refund.components.inventoryitem.owner
        end
        local function restoreOrigin()
            if origin and (source == inv or source == inv:GetOverflowContainer()) and not source:GetItemInSlot(origin) then
                source:GiveItem(refund, origin)
            elseif active and inv.GiveActiveItem and not inv:GetActiveItem() then
                inv:GiveActiveItem(refund)
            end
        end
        if detached() then
            pcall(restoreOrigin)
            if detached() then pcall(give, refund, player, pet) end
        end
    end
    self.busy = nil
    if not ran then return false, "ITEM" end
    return ok, why
end
local function afterWithdrawal(player, base, box, box_id, container, id)
    if not PalBond.AllowsGearBox(player, base, box) or logistics.ID(box) ~= box_id
        or box.components.container ~= container then return false end
    -- Available() is clamped at zero. Recheck the actual obligations after
    -- itemlose listeners have had a chance to reserve stock or revoke access.
    local pending = base.withdrawals and base.withdrawals[box_id]
    local floor = (box.components.pal_storage_owner.reserve or 0) + (pending and pending[id] or 0)
    return items.Count(container, id, false) >= floor
end
local function roomFor(inv, item)
    if not inv.CanAcceptCount or inv:CanAcceptCount(item, 1) > 0 then return true end
    local bag = inv:GetOverflowContainer()
    return bag and (not bag.CanAcceptCount or bag:CanAcceptCount(item, 1) > 0)
end
local function deliverGear(player, item)
    local inv = player.components.inventory
    inv:GiveItem(item)
    if item:IsValid() and not item.components.inventoryitem.owner then
        local bag = inv:GetOverflowContainer()
        if bag then bag:GiveItem(item) end
    end
    return item:IsValid() and item.components.inventoryitem:GetGrandOwner() == player
end
local function restoreGear(pet, g, previous, returned)
    if g.gear ~= previous then
        g.gear = previous
        if pet:IsValid() then pcall(g.RefreshStats, g) end
    end
    if returned and returned:IsValid() then pcall(returned.Remove, returned) end
end
function PalBond:Equip(player, id, held_item, base, box_id)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    if self.busy or not self:CanManage(player, base) or not gear.Gear[id] then return false, "OWNER_OR_GEAR" end
    local unlocked, reason = gear.IsUnlocked(id, gear.ProgressFor(player))
    if not unlocked then return false, reason end
    local pet, inv = self.inst, player.components.inventory
    local g, item = pet.components.pal_genetics, held_item or not box_id and findItem(player, id)
    if not item or item.prefab ~= id or not item:IsValid() or not item.components.inventoryitem then return false, "ITEM" end
    local box, source
    if box_id then
        box = base and logistics.Find(base, box_id)
        if not PalBond.AllowsGearBox(player, base, box) or item.components.inventoryitem.owner ~= box
            or logistics.Available(base, box, id) < 1 then return false, "WAREHOUSE_CHANGED" end
        source = box.components.container
    else
        if item.components.inventoryitem:GetGrandOwner() ~= player then return false, "ITEM" end
        source = item.components.inventoryitem.owner == player and inv or inv:GetOverflowContainer()
    end
    local slot = source and source.GetItemSlot and source:GetItemSlot(item)
    if box and not slot then
        for index, stored in pairs(source.slots) do if stored == item then slot = index break end end
    end
    if box and (not slot or source:GetItemInSlot(slot) ~= item) then return false, "WAREHOUSE_CHANGED" end
    local previous, removed, returned = g.gear
    local function valid()
        return pet:IsValid() and pet.components.pal_genetics == g and self:CanManage(player, base)
            and removed:IsValid() and removed.prefab == id and logistics.Quantity(removed) == 1
            and not removed.components.inventoryitem.owner
            and (not box or afterWithdrawal(player, base, box, box_id, source, id))
    end
    self.busy = true
    local ran, ok, why = pcall(function()
        if previous then
            returned = SpawnPrefab(previous)
            if not returned then return false, "SPAWN" end
            if box and not roomFor(inv, returned) then return false, "INVENTORY_FULL" end
        end
        removed = items.TakeOne(item)
        if not removed or not valid() or g.gear ~= previous then return false, box and "WAREHOUSE_CHANGED" or "ITEM" end
        local equipped, failure = gear.Equip(pet, id, gear.ProgressFor(player))
        if not equipped then return false, failure end
        if returned and not deliverGear(player, returned) then return false, "INVENTORY_FULL" end
        if not valid() or g.gear ~= id then return false, box and "WAREHOUSE_CHANGED" or "ITEM" end
        pcall(removed.Remove, removed)
        if removed:IsValid() then return false, "ITEM" end
        return true
    end)
    if not ran or not ok then
        restoreGear(pet, g, previous, returned)
        local refund = removed or item
        if refund:IsValid() and not refund.components.inventoryitem.owner then
            pcall(function()
                local original = box and box:IsValid() and access.Owner(box) == player.userid and box.components.container == source
                    or not box and (source == inv or source == inv:GetOverflowContainer())
                if not original or not slot then return end
                local occupant = source:GetItemInSlot(slot)
                if not occupant then source:GiveItem(refund, slot)
                elseif occupant == item and item ~= refund and item.components.stackable then
                    item.components.stackable:Put(refund)
                end
            end)
            if refund:IsValid() and not refund.components.inventoryitem.owner then pcall(give, refund, player, pet) end
        end
    end
    self.busy = nil
    if not ran then return false, "EQUIP" end
    return ok, why
end
function PalBond:Unequip(player, id, base)
    if TheWorld and TheWorld.ismastersim == false then return false, "SERVER_ONLY" end
    local g = self.inst.components.pal_genetics
    if self.busy or not self:CanManage(player, base) or not g.gear or id and g.gear ~= id then return false, "GEAR" end
    local previous, item = g.gear
    self.busy = true
    local ran, ok, why = pcall(function()
        item = SpawnPrefab(previous)
        if not item then return false, "SPAWN" end
        if not roomFor(player.components.inventory, item) then return false, "INVENTORY_FULL" end
        if not self:CanManage(player, base) or g.gear ~= previous or gear.Unequip(self.inst) ~= previous then
            return false, "GEAR"
        end
        if not deliverGear(player, item) then return false, "INVENTORY_FULL" end
        return true
    end)
    if not ran or not ok then restoreGear(self.inst, g, previous, item) end
    self.busy = nil
    if not ran then return false, "GEAR" end
    return ok, why
end
function PalBond:DropAll()
    local g = self.inst.components.pal_genetics
    if not g or not g.gear then return true end
    local item = SpawnPrefab(g.gear)
    if not item then return false end
    gear.Unequip(self.inst)
    give(item, nil, self.inst)
    return true
end
function PalBond:OnSave() return self.value end
function PalBond:OnLoad(saved)
    if data.Clean(saved) == nil then self.invalid = true return end
    self.invalid = nil
    self:Set(saved or 25)
end
function PalBond:OnRemoveFromEntity() if self.task then self.task:Cancel() end end
return PalBond
