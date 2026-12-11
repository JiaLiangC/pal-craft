local traits = require("palcraft/traits")

local PalGenetics = Class(function(self, inst)
    self.inst = inst
    self.traits = {}
end)

function PalGenetics:SetTraits(list)
    self.traits = assert(traits.Clean(list), "invalid Pal-Craft traits")
    local move = self:Multiplier("move")
    self.inst.components.locomotor:SetExternalSpeedMultiplier(self.inst, "pal_genetics", move)
    local planar = self.inst.components.planardamage
    if planar ~= nil then
        planar:SetBaseDamage(self:Has("planar") and 5 or 0)
    end
end

function PalGenetics:Has(id)
    for _, value in ipairs(self.traits) do if value == id then return true end end
    return false
end

function PalGenetics:Multiplier(field)
    local result = 1
    for _, id in ipairs(self.traits) do
        result = result * (traits.Pool[id][field] or 1)
    end
    return result
end

function PalGenetics:OnSave() return { traits = self.traits } end
function PalGenetics:Bonus(field)
    local result = 0
    for _, id in ipairs(self.traits) do result = result + (traits.Pool[id][field] or 0) end
    return result
end
function PalGenetics:OnLoad(data)
    if data ~= nil and traits.Clean(data.traits) ~= nil then self:SetTraits(data.traits) end
end
return PalGenetics
