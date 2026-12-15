local balance = require("palcraft/balance")
local PalUpkeep = Class(function(self, inst)
    self.inst, self.data = inst, { version = 4 }
end)
function PalUpkeep:IsOnStrike() return false end
function PalUpkeep:Needs()
    local needs = self.inst.components.pal_sanity
    return { hunger = needs and needs.hunger or 100, mood = needs and needs.mood or 100, sleeping = needs and needs.sleeping == true }
end
function PalUpkeep:Efficiency()
    local needs = self:Needs()
    return balance.Efficiency(nil, needs.hunger, needs.mood)
end
function PalUpkeep:Sync() if self.inst._pal_labor then self.inst._pal_labor:set(0) end end
function PalUpkeep:Apply(saved)
    if saved ~= nil and not balance.Clean(saved) then return false end
    self.data = { version = 4 }
    self:Sync()
    return true
end
function PalUpkeep:Tick() self:Sync() end
function PalUpkeep:OnSave() return { version = 4 } end
function PalUpkeep:OnLoad(saved) self:Apply(saved) end
return PalUpkeep
