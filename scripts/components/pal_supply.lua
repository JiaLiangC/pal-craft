local registry = require("palcraft/registry")
local PalSupply = Class(function(self, inst)
    self.inst = inst
    registry.AddSupply(inst)
    inst:ListenForEvent("onbuilt", function(_, event)
        self.owner = event ~= nil and event.builder ~= nil and event.builder.userid or nil
    end)
    inst:ListenForEvent("onremove", function() registry.RemoveSupply(inst) end)
end)
function PalSupply:GetOwner()
    if self.owner ~= nil then return self.owner end
    for base in registry.Bases() do
        local terminal = base.components.pal_base_terminal
        if base:IsValid() and base:GetDistanceSqToInst(self.inst) <= terminal.radius ^ 2 then
            self.owner = terminal.owner
            return self.owner
        end
    end
end
function PalSupply:OnSave() return { owner = self.owner } end
function PalSupply:OnLoad(saved) if type(saved) == "table" then self.owner = saved.owner end end
function PalSupply:OnRemoveFromEntity() registry.RemoveSupply(self.inst) end
return PalSupply
