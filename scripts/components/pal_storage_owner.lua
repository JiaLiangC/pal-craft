local PalStorageOwner = Class(function(self, inst)
    self.inst = inst
    self.id = require("palcraft/career_data").ID("store")
    self.filter, self.reserve, self.limit = "all", 0, 0
    local logistics = require("palcraft/logistics")
    self.auto = logistics.DefaultAuto(inst)
    logistics.Register(inst)
    inst:ListenForEvent("onremove", function() logistics.Unregister(inst) end)
    inst:ListenForEvent("onbuilt", function(_, event)
        self.owner = event ~= nil and event.builder ~= nil and event.builder.userid or nil
    end)
end)

function PalStorageOwner:OnSave()
    return { version = 4, owner = self.owner, id = self.id, box_name = self.box_name, filter = self.filter,
        reserve = self.reserve, limit = self.limit, auto = self.auto, battle = require("palcraft/battle_supply").Save(self) }
end
function PalStorageOwner:OnLoad(data)
    if type(data) ~= "table" or data.version ~= 4 then return end
    if type(data.owner) == "string" and #data.owner > 0 and #data.owner <= 128 then self.owner = data.owner end
    require("palcraft/logistics").Restore(self, data)
    require("palcraft/battle_supply").Load(self, data.battle)
    local places = require("palcraft/place_names")
    self.box_name = places.Clean(data.box_name)
    places.Sync(self)
end

return PalStorageOwner
