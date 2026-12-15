local data = require("palcraft/bond_data")
local gear = require("palcraft/pal_gear")
local growth = require("palcraft/pal_growth")
local calendar = require("palcraft/calendar")
local rules = require("palcraft/rules")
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
function PalBond:CanManage(player)
    local c = self.inst.components
    return not self.invalid and rules.AlivePlayer(player) and player.components.inventory ~= nil
        and c.pal_companion and c.pal_companion.owner == player.userid and not c.health:IsDead()
        and self.inst:GetDistanceSqToInst(player) <= 8 ^ 2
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
function PalBond:Equip(player, id, held_item)
    if self.busy or not self:CanManage(player) or not gear.Gear[id] then return false, "OWNER_OR_GEAR" end
    local unlocked, reason = gear.IsUnlocked(id, gear.ProgressFor(player))
    if not unlocked then return false, reason end
    local g, item = self.inst.components.pal_genetics, held_item or findItem(player, id)
    if not item or item.prefab ~= id or not item:IsValid() or not item.components.inventoryitem
        or item.components.inventoryitem:GetGrandOwner() ~= player then return false, "ITEM" end
    local old_id, returned = g.gear
    if old_id then returned = SpawnPrefab(old_id) if not returned then return false, "SPAWN" end end
    self.busy = true
    local removed = require("palcraft/items").TakeOne(item)
    if not removed then if returned then returned:Remove() end self.busy = nil return false, "ITEM" end
    local ok, swapped, failure = pcall(gear.Equip, self.inst, id, gear.ProgressFor(player))
    if not ok or not swapped then
        g.gear = old_id
        give(removed, player, self.inst)
        if returned then returned:Remove() end
        self.busy = nil
        return false, ok and failure or "EQUIP"
    end
    removed:Remove()
    if returned then give(returned, player, self.inst) end
    self.busy = nil
    return true
end
function PalBond:Unequip(player, id)
    local g = self.inst.components.pal_genetics
    if self.busy or not self:CanManage(player) or not g.gear or id and g.gear ~= id then return false, "GEAR" end
    local item = SpawnPrefab(g.gear)
    if not item then return false, "SPAWN" end
    self.busy = true
    gear.Unequip(self.inst)
    give(item, player, self.inst)
    self.busy = nil
    return true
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
