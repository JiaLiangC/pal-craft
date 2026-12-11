local data = require("palcraft/career_data")
local PalSociety = Class(function(self, inst)
    self.inst, self.losses, self.order, self.archive = inst, {}, {}, {}
end)
function PalSociety:RecordLoss(id)
    if not data.ValidID(id) or self.losses[id] ~= nil then return end
    self.losses[id] = TheWorld.state.cycles
    self.order[#self.order + 1] = id
    if #self.order > 256 then self.losses[table.remove(self.order, 1)] = nil end
end
function PalSociety:RecordDeparture(career, owner, species, reason)
    if type(owner) ~= "string" then return end
    self.archive[#self.archive + 1] = { id = career.profile.id, name = career:Name(), owner = owner,
        species = species, reason = reason, day = TheWorld.state.cycles or 0 }
    while #self.archive > 32 do table.remove(self.archive, 1) end
end
function PalSociety:OnSave() return { losses = self.losses, order = self.order, archive = self.archive } end
function PalSociety:ClearLoss(id)
    self.losses[id] = nil
    for i = #self.order, 1, -1 do if self.order[i] == id then table.remove(self.order, i) end end
    for _, entry in ipairs(self.archive) do if entry.id == id and entry.reason == "deserted" then entry.returned = true end end
end
function PalSociety:OnLoad(saved)
    if type(saved) ~= "table" or type(saved.losses) ~= "table" or type(saved.order) ~= "table" then return end
    for _, id in ipairs(saved.order) do
        if data.ValidID(id) and type(saved.losses[id]) == "number" and #self.order < 256 then
            self.losses[id] = saved.losses[id]
            self.order[#self.order + 1] = id
        end
    end
    if type(saved.archive) == "table" then
        for _, entry in ipairs(saved.archive) do
            if type(entry) == "table" and data.ValidID(entry.id) and type(entry.name) == "string" and #entry.name <= 64
                and type(entry.owner) == "string" and #entry.owner <= 128 and type(entry.day) == "number"
                and data.Events[entry.reason] ~= nil and #self.archive < 32 then
                self.archive[#self.archive + 1] = { id = entry.id, name = entry.name, owner = entry.owner,
                    species = type(entry.species) == "string" and entry.species:sub(1, 64) or "伙伴",
                    day = entry.day, reason = entry.reason, returned = entry.returned == true }
            end
        end
    end
end
return PalSociety
