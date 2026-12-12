local PalStorageOwner = Class(function(self, inst)
    self.inst = inst
    inst:ListenForEvent("onbuilt", function(_, event)
        self.owner = event ~= nil and event.builder ~= nil and event.builder.userid or nil
    end)
end)

function PalStorageOwner:OnSave() return { owner = self.owner } end
function PalStorageOwner:OnLoad(data)
    if type(data) == "table" and type(data.owner) == "string" and #data.owner <= 128 then self.owner = data.owner end
end

return PalStorageOwner
