local data = require("palcraft/bond_data")
local calendar = require("palcraft/calendar")
local rules = require("palcraft/rules")
local field = require("palcraft/field_skills")
local PalBond = Class(function(self, inst)
    self.inst = inst
    self.data = data.Clean()
    self.task = inst:DoPeriodicTask(5, function() self:Tick(5) end)
end)

function PalBond:Sync()
    local inst, saved = self.inst, self.data
    require("palcraft/imprints").Armor(inst)
    inst._pal_tool:set(saved.tool or "")
    inst._pal_charm:set(saved.charm or "")
    inst._pal_level:set(data.Level(saved.xp))
    local movement = inst.components.locomotor
    if movement ~= nil then
        local speed = data.Speed(inst.pal_species, data.Level(saved.xp), saved.specialty)
        if saved.tool == "pc_travel_gear" then speed = speed * 1.1 end
        if speed > 1 then movement:SetExternalSpeedMultiplier(inst, "pc_travel", speed)
        else movement:RemoveExternalSpeedMultiplier(inst, "pc_travel") end
    end
    if inst.RefreshPalGear ~= nil then inst:RefreshPalGear() end
end

function PalBond:Tick(dt)
    local c = self.inst.components
    require("palcraft/imprints").Armor(self.inst)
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
        if self.inst.pal_species.id == "mole" then field.Tick(self.inst, near, player) end
        local worker = c.pal_worker
        local fighting = c.combat ~= nil and c.combat.target ~= nil and self.inst.pal_species.skills.guard ~= nil
        local patrol = worker.job ~= nil and worker.job.kind == "guard"
        local rate = (worker.working or fighting) and 100 or (patrol and 50 or (near and worker.followonly and 25 or 0))
        if fighting and d.specialty == "composure" then c.pal_sanity:Calm(8 * days) end
        d.xp = math.min(data.MAX_XP, d.xp + rate * days)
    end
    if data.Level(d.xp) > level then
        self:Sync()
        local new = data.Level(d.xp)
        local hint = new == 10 and "，可在手册选专长" or new == 7 and (self.inst.pal_species.skills.haul and "，搬得更多了" or "，吃喜欢的食物恢复更多")
            or new == 5 and "，跑得更快了" or new == 3 and "，喜爱餐能回血了" or ""
        c.pal_career:Emote("成长至 Lv." .. new .. hint, true)
    end
end

function PalBond:OnMeal(favorite)
    local gain = (favorite and 3 or 1) + (self.data.charm == "pc_copper_bell" and 2 or 0)
    self.data.trust = math.min(100, self.data.trust + gain)
    local health = self.inst.components.health
    local heal = data.MealHealth(self.inst.pal_species, data.Level(self.data.xp), self.data.specialty)
    if favorite and heal > 0 and not health:IsDead() and health.currenthealth < health.maxhealth then
        health:DoDelta(heal, false, "pal_favorite")
    end
end

function PalBond:WorkMultiplier()
    return 1 + (data.Level(self.data.xp) - 1) * .02 + (self.data.tool == "pc_work_gear" and .08 or 0)
end

function PalBond:StrainMultiplier()
    return (1 - self.data.trust * .001) * (self.data.charm == "pc_shadow_medal" and .85 or 1)
        * (self.data.specialty == "steady" and .8 or 1)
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

function PalBond:Specialize(player, id)
    if not self:CanManage(player) then return false, "仅伙伴主人可以选择专长。" end
    if data.Level(self.data.xp) < 10 then return false, "工作或随行可积累经验，10 级开放专长。" end
    for _, option in ipairs(data.Choices(self.inst.pal_species)) do
        if option == id then
            self.data.specialty = id
            self:Sync()
            local spec = data.Specialties[id]
            return true, self.inst.components.pal_career:Name() .. " · " .. spec.name .. "：" .. spec.detail
        end
    end
    return false, "这个专长不适合该伙伴。"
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
    local health = self.inst.components.health
    if health and health.externalabsorbmodifiers then health.externalabsorbmodifiers:RemoveModifier(self.inst, "pc_ward") end
    if self.task ~= nil then self.task:Cancel() end
end
return PalBond
