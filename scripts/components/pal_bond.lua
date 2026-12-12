local data = require("palcraft/bond_data")
local calendar = require("palcraft/calendar")
local rules = require("palcraft/rules")
local PalBond = Class(function(self, inst)
    self.inst = inst
    self.data = data.Clean()
    self.task = inst:DoPeriodicTask(5, function() self:Tick(5) end)
end)

function PalBond:Sync()
    local inst, saved = self.inst, self.data
    inst._pal_tool:set(saved.tool or "")
    inst._pal_charm:set(saved.charm or "")
    inst._pal_level:set(data.Level(saved.xp))
    local movement = inst.components.locomotor
    if movement ~= nil then
        if saved.tool == "pc_travel_gear" then movement:SetExternalSpeedMultiplier(inst, "pc_travel", 1.1)
        else movement:RemoveExternalSpeedMultiplier(inst, "pc_travel") end
    end
    if inst.RefreshPalGear ~= nil then inst:RefreshPalGear() end
end

function PalBond:Tick(dt)
    local c = self.inst.components
    if self.invalid or c.health:IsDead() or c.pal_sanity:IsShadow() or c.pal_companion.owner == nil
        or c.pal_upkeep.data.deserted or c.pal_worker.standby then return end
    local d, days = self.data, calendar.ToDays(dt)
    local player = c.pal_companion:GetOwnerPlayer()
    local near = player ~= nil and rules.AlivePlayer(player) and self.inst:GetDistanceSqToInst(player) <= 12 ^ 2
    if c.pal_sanity.hunger < 30 or c.pal_sanity.sanity < 15 or c.pal_upkeep:IsOnStrike() then
        d.trust = math.max(0, d.trust - 10 * days)
    elseif near and c.pal_sanity.hunger >= 60 and c.pal_sanity.sanity >= 40 then
        d.trust = math.min(100, d.trust + 5 * days)
    end
    local level = data.Level(d.xp)
    if c.pal_sanity:CanAct() then
        local rate = c.pal_worker.working and 100 or (near and c.pal_worker.followonly and 25 or 0)
        d.xp = math.min(data.MAX_XP, d.xp + rate * days)
    end
    if data.Level(d.xp) > level then
        self.inst._pal_level:set(data.Level(d.xp))
        c.pal_career:Emote("成长至 Lv." .. data.Level(d.xp), true)
    end
end

function PalBond:OnMeal(favorite)
    local gain = (favorite and 3 or 1) + (self.data.charm == "pc_copper_bell" and 2 or 0)
    self.data.trust = math.min(100, self.data.trust + gain)
end

function PalBond:WorkMultiplier()
    return 1 + (data.Level(self.data.xp) - 1) * .02 + (self.data.tool == "pc_work_gear" and .08 or 0)
end

function PalBond:StrainMultiplier()
    return (1 - self.data.trust * .001) * (self.data.charm == "pc_shadow_medal" and .85 or 1)
end

local function take(player, id)
    local inv = player.components.inventory
    local function remove(source, slots)
        for _, item in pairs(slots) do
            if item.prefab == id and item:IsValid() and item.components.stackable == nil
                and item.components.inventoryitem ~= nil and item.components.inventoryitem:GetGrandOwner() == player then
                return source:RemoveItem(item, true)
            end
        end
    end
    local item = remove(inv, inv.itemslots)
    if item ~= nil then return item end
    local bag = inv:GetOverflowContainer()
    if bag ~= nil then return remove(bag, bag.slots) end
end

function PalBond:CanManage(player)
    local c = self.inst.components
    return not self.invalid and rules.AlivePlayer(player) and player.components.inventory ~= nil
        and c.pal_companion.owner == player.userid and not c.health:IsDead() and not c.pal_sanity:IsShadow()
        and not c.pal_upkeep.data.deserted
end

function PalBond:Equip(player, id)
    local spec = data.Gear[id]
    if self.busy or not self:CanManage(player) or spec == nil then return false, "仅主人可管理伙伴装备。" end
    if self.data[spec.slot] ~= nil then return false, "此槽位已有装备，请先卸下。" end
    self.busy = true
    local item = take(player, id)
    if item ~= nil then
        self.data[spec.slot] = id
        item:Remove()
        self:Sync()
    end
    self.busy = nil
    if item == nil then return false, "随身物品中缺少" .. spec.name .. "。" end
    return true, "已装备" .. spec.name .. "。"
end

-- These four non-stackable items are stateless. Only a whitelisted ID, never
-- a second inventory entity, lives in the companion or its sealed record.
function PalBond:Return(slot, player)
    local id = self.data[slot]
    if self.busy or data.Gear[id] == nil or data.Gear[id].slot ~= slot then return false end
    self.busy = true
    local item = SpawnPrefab(id)
    if item ~= nil then
        self.data[slot] = nil
        item.Transform:SetPosition((player or self.inst).Transform:GetWorldPosition())
        self:Sync()
        if player ~= nil then player.components.inventory:GiveItem(item) end
    end
    self.busy = nil
    return item ~= nil
end

function PalBond:Unequip(player, id)
    local spec = data.Gear[id]
    if not self:CanManage(player) or spec == nil or self.data[spec.slot] ~= id then
        return false, "当前伙伴或装备已变更。"
    end
    if self:Return(spec.slot, player) then return true, "已卸下" .. spec.name .. "，背包满时会落在脚边。" end
    return false, "暂时无法卸下，装备已保留。"
end

function PalBond:DropAll()
    self:Return("tool")
    self:Return("charm")
end

function PalBond:OnSave() return self.invalid or data.Clean(self.data) end
function PalBond:OnLoad(saved)
    local clean = data.Clean(saved)
    if clean == nil then self.invalid = saved return end
    self.data, self.invalid = clean, nil
    self:Sync()
end
function PalBond:OnRemoveFromEntity()
    if self.task ~= nil then self.task:Cancel() end
end
return PalBond
