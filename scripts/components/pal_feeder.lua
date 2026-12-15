local registry = require("palcraft/registry")
local logistics = require("palcraft/logistics")
local access = require("palcraft/access")
local PalFeeder = Class(function(self, inst)
    self.inst, self.food_state = inst, "empty"
    self.task = inst:DoPeriodicTask(5, function()
        if not (inst.IsAsleep and inst:IsAsleep()) then self:FeedNearby() end
        self:RefreshState()
    end)
    inst:ListenForEvent("itemget", function() self:RefreshState() end)
    inst:ListenForEvent("itemlose", function() self:RefreshState() end)
end)
function PalFeeder.FoodValues(pet, item)
    if not item or not item:IsValid() then return nil end
    local edible, needs = item.components.edible, pet.components.pal_sanity
    if item.prefab == "pc_pal_ration" then return { hunger = 12.5, mood = 0, health = 0 } end
    if not edible then return nil end
    if item.components.perishable and item.components.perishable:GetPercent() <= 0 then return nil end
    if needs and needs.FoodValues then
        local values = needs:FoodValues(item)
        if not values then return nil end
        return { hunger = values.hunger or edible.hungervalue or 0, mood = values.mood or 0, health = values.health or 0 }
    end
    if (edible.hungervalue or 0) <= 0 then return nil end
    return { hunger = edible.hungervalue, mood = math.max(0, edible.sanityvalue or 0), health = math.max(0, edible.healthvalue or 0) }
end
function PalFeeder.Feed(pet, item, player)
    local values = PalFeeder.FoodValues(pet, item)
    local companion, needs = pet.components.pal_companion, pet.components.pal_sanity
    if not values or not companion or not needs or needs.hunger >= 100 or pet.components.health:IsDead() then return false end
    local aroma = item._pal_camp_aroma or item:HasTag("pal_camp_aroma")
    local piece = require("palcraft/items").TakeOne(item)
    if not piece then return false end
    needs.hunger = math.min(100, needs.hunger + values.hunger)
    companion:AddMood(values.mood + (aroma and 5 or 0))
    if values.health > 0 then pet.components.health:DoDelta(values.health, true, "pal_food") end
    if player then companion:AddBond("feed", 2) end
    if needs.Sync then needs:Sync() end
    piece:Remove()
    return true
end
function PalFeeder:HasFoodFor(pet)
    local container = self.inst.components.container
    if container then for _, item in pairs(container.slots) do if PalFeeder.FoodValues(pet, item) then return true end end end
    return false
end
function PalFeeder:RefreshState()
    local count = 0
    for _, item in pairs(self.inst.components.container and self.inst.components.container.slots or {}) do
        if item.prefab == "pc_pal_ration" or item.components.edible and (item.components.edible.hungervalue or 0) > 0 then count = count + logistics.Quantity(item) end
    end
    self.food_count, self.food_state = count, count == 0 and "empty" or count <= 4 and "low" or "stocked"
    if self.inst._pal_food_state then self.inst._pal_food_state:set(count == 0 and 0 or count <= 4 and 1 or 2) end
end
function PalFeeder:FeedNearby()
    local container = self.inst.components.container
    if not container then return end
    for pet in registry.Members() do
        local needs = pet:IsValid() and pet.components.pal_sanity
        if needs and not pet.components.health:IsDead() and needs.hunger < 80
            and pet:GetDistanceSqToInst(self.inst) <= 8 ^ 2 and access.CanShare(self.inst, pet) then
            local choices = {}
            for _, item in pairs(container.slots) do
                if PalFeeder.FoodValues(pet, item) then choices[#choices + 1] = item end
            end
            table.sort(choices, function(a, b)
                local ap, bp = a.components.perishable, b.components.perishable
                return (ap and ap:GetPercent() or 2) < (bp and bp:GetPercent() or 2)
            end)
            local item = choices[1]
            if item then
                local prefab = item.prefab
                if PalFeeder.Feed(pet, item) then
                    local baseinst = access.BaseFor(self.inst, pet.components.pal_companion.owner)
                    logistics.Record(baseinst and baseinst.components.pal_base_terminal, "used", prefab, 1)
                end
            elseif pet.components.pal_worker then pet.components.pal_worker:SetStatus("blocked", "食槽缺少适口口粮", "feeder") end
        end
    end
end
function PalFeeder:OnRemoveFromEntity() if self.task then self.task:Cancel() self.task = nil end end
return PalFeeder
