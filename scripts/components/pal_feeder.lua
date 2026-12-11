local registry = require("palcraft/registry")

local PalFeeder = Class(function(self, inst)
    self.inst = inst
    self.task = inst:DoPeriodicTask(5, function() self:FeedNearby() end)
end)

function PalFeeder:FeedNearby()
    local container = self.inst.components.container
    for pet in registry.Members() do
        local sanity = pet.components.pal_sanity
        local career = pet.components.pal_career
        if pet:IsValid() and not pet.components.health:IsDead() and sanity ~= nil
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted)
            and not sanity:IsShadow() and pet:GetDistanceSqToInst(self.inst) <= 8 ^ 2
            and (sanity.hunger < 80 or sanity.sanity < 20 or (TheWorld.state.isdusk and sanity.hunger < 95)) then
            local choices = {}
            for _, item in pairs(container.slots) do choices[#choices + 1] = item end
            table.sort(choices, function(a, b)
                local function score(item)
                    local values = sanity:FoodValues(item)
                    if values == nil then return -1000 end
                    if sanity.stage == "broken" then return values.sanity end
                    local quality = career ~= nil and career:FoodQuality(item) or 1
                    return quality * 10 + (career ~= nil and item.prefab == career.profile.favorite and 20 or 0)
                end
                return score(a) > score(b)
            end)
            local base = career ~= nil and career:GetBase() or nil
            local requested = base ~= nil and base.rations or 1
            local fed = false
            for _, item in ipairs(choices) do
                local values = sanity:FoodValues(item)
                local quality = career ~= nil and career:FoodQuality(item) or 1
                if values ~= nil and (sanity.stage ~= "broken" or values.sanity >= 15)
                    and (quality >= requested or sanity.hunger < 30 or sanity.stage == "broken")
                    and sanity:Feed(item, nil, false) then fed = true break end
            end
            if not fed and career ~= nil then career:SetStatus("no_food", "缺少合适口粮") end
        end
    end
end

function PalFeeder:OnRemoveFromEntity()
    if self.task ~= nil then self.task:Cancel() end
end
return PalFeeder
