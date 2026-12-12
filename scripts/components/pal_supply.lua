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
    local stored = self.inst.components.pal_storage_owner
    return stored ~= nil and stored.owner or nil
end
function PalSupply:OnSave() return { owner = self.owner } end
function PalSupply:OnLoad(saved) if type(saved) == "table" then self.owner = saved.owner end end
function PalSupply:OnRemoveFromEntity() registry.RemoveSupply(self.inst) end
return PalSupply
